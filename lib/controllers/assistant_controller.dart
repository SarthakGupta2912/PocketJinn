// What is this file for?
// Holds the simple assistant state and connects the screen to the local model
// and the local tools, including the call and SMS actions.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/personality_constants.dart';
import '../models/contact_candidate.dart';
import '../models/installed_app.dart';
import '../models/recipe.dart';
import '../models/tool_call.dart';
import '../services/agent_loop_service.dart';
import '../services/android_tool_service.dart';
import '../services/app_capability_service.dart';
import '../services/app_inventory_service.dart';
import '../services/app_question_router.dart';
import '../services/llm_service.dart';
import '../services/recipe_service.dart';
import '../services/weather_service.dart';
import '../tools/app_skills/app_skill.dart';
import '../tools/app_tool_helpers.dart';
import '../tools/tool_registry.dart';

/// The preparation and command states shown by the home screen.
enum AssistantStatus { notReady, preparing, ready, thinking, error }

/// One command shown in the in-memory recent command list.
class AssistantHistoryItem {
  const AssistantHistoryItem({required this.command, required this.result});

  /// The user's typed command.
  final String command;

  /// The assistant's displayed result.
  final String result;
}

/// A category choice the user was asked to pick between apps for.
class _PendingAppChoice {
  const _PendingAppChoice({
    required this.category,
    required this.query,
    required this.packages,
    this.action = 'play_search',
  });

  /// Category key (music, video, browser, …).
  final String category;

  /// Original search words to run once the app is chosen.
  final String query;

  /// Package names that were offered.
  final List<String> packages;

  /// The action originally requested in that category.
  final String action;
}

/// Coordinates model preparation, safe tool execution and screen updates.
class AssistantController extends ChangeNotifier {
  AssistantController({
    required this.confirmRiskyAction,
    Future<void> Function()? stopVoice,
    Future<void> Function()? stopWake,
    Future<Directory> Function()? tempDirectory,
    WeatherService? weather,
    AppInventoryService? appInventory,
    AppCapabilityService? appCapabilities,
    AgentLoopService? agentService,
    RecipeService? recipeService,
    this.onSpokenReply,
  }) : _appInventory = appInventory,
       _appCapabilities = appCapabilities {
    _recipeService = recipeService;
    _registry = ToolRegistry(
      clearCommands: _clearCommands,
      androidTools: const AndroidToolService(),
      stopVoice: stopVoice,
      stopWake: stopWake,
      tempDirectory: tempDirectory,
      weather: weather,
      inventory: appInventory,
      capabilities: appCapabilities,
      agent: agentService,
    );
    // Only the compact model set is declared: the code-routed Stage 10
    // tools overflow the 270M model's 1024-token window if declared.
    _llmService = LlmService(tools: _registry.modelTools);
  }

  /// Asks the screen to approve a risky action and its button label.
  final Future<bool> Function(String message, String confirmLabel)
  confirmRiskyAction;

  /// Reads the final reply aloud when voice output is wired.
  final Future<void> Function(String)? onSpokenReply;
  late final ToolRegistry _registry;
  late final LlmService _llmService;
  AssistantStatus status = AssistantStatus.notReady;
  int downloadPercent = 0;
  String? errorMessage;
  String latestResult = '';
  final List<AssistantHistoryItem> history = [];

  /// Full app list from the latest list/recent tool, shown on screen while
  /// only the short summary is spoken.
  List<InstalledApp> latestApps = <InstalledApp>[];
  final AppInventoryService? _appInventory;
  final AppCapabilityService? _appCapabilities;
  late final RecipeService? _recipeService;
  Recipe? _pendingRecipeDraft;
  String? _pendingPlayStoreQuery;
  _PendingAppChoice? _pendingChoice;
  bool _isDisposed = false;

  /// Rotates multi-reply small talk (how-are-you lines, jokes) per answer.
  int _conversationalVariant = 0;

  /// Loads the local model automatically when it is already installed.
  Future<void> restoreBrain() async {
    if (status != AssistantStatus.notReady) return;
    status = AssistantStatus.preparing;
    _notify();
    try {
      final loaded = await _llmService.openInstalledModel();
      status = loaded ? AssistantStatus.ready : AssistantStatus.notReady;
    } on Object catch (error) {
      status = AssistantStatus.error;
      errorMessage = error.toString();
    }
    _notify();
  }

  /// Downloads and loads the pinned local model.
  Future<void> prepareBrain() async {
    if (status == AssistantStatus.preparing) return;
    status = AssistantStatus.preparing;
    errorMessage = null;
    _notify();
    try {
      await _llmService.prepare(onProgress: _updateProgress);
      status = AssistantStatus.ready;
    } on Object catch (error) {
      status = AssistantStatus.error;
      errorMessage = error.toString();
    }
    _notify();
  }

  /// Sends one typed command to FunctionGemma and runs its requested tool.
  Future<void> ask(
    String command, {
    List<ContactCandidate> candidates = const [],
    bool confirmNames = false,
  }) async {
    final trimmedCommand = command.trim();
    if (trimmedCommand.isEmpty || status != AssistantStatus.ready) return;
    if (confirmNames && !await _confirmContactGuesses(candidates)) return;

    // A missing-app answer offered the Play Store: a plain yes opens it.
    final pendingStore = _pendingPlayStoreQuery;
    if (pendingStore != null) {
      _pendingPlayStoreQuery = null;
      if (_isAffirmative(trimmedCommand)) {
        await _runRoutedToolCall(
          trimmedCommand,
          ToolCall(tool: 'open_play_store', arguments: {'query': pendingStore}),
        );
        return;
      }
    }

    final localReply = conversationalReply(
      trimmedCommand,
      variant: _conversationalVariant,
    );
    if (localReply != null) {
      _conversationalVariant++;
      _pendingChoice = null;
      latestApps = <InstalledApp>[];
      _showReply(trimmedCommand, localReply);
      return;
    }

    // A finished agent run the user now confirms by voice ("that was
    // right"): save its recipe. Any other command drops the draft.
    final recipeDraft = _pendingRecipeDraft;
    if (recipeDraft != null) {
      _pendingRecipeDraft = null;
      if (_isRecipeAffirmation(trimmedCommand)) {
        await _recipeService?.save(recipeDraft);
        latestApps = <InstalledApp>[];
        _showReply(trimmedCommand, 'Saved as a learned skill.');
        return;
      }
    }

    // A category choice ("Spotify or YouTube Music?") answered by name:
    // remember it as the favourite, then play the original request there.
    final pendingChoice = _pendingChoice;
    final inventory = _appInventory;
    if (pendingChoice != null && inventory != null) {
      _pendingChoice = null;
      final matches = await inventory.findAppsByName(trimmedCommand);
      String? chosenPackage;
      for (final match in matches) {
        if (pendingChoice.packages.contains(match.app.packageName)) {
          chosenPackage = match.app.packageName;
          break;
        }
      }
      if (chosenPackage != null) {
        await inventory.setCategoryPreference(
          pendingChoice.category,
          chosenPackage,
        );
        await _runRoutedToolCall(
          trimmedCommand,
          ToolCall(
            tool: 'run_app_action',
            arguments: {
              'action': pendingChoice.action,
              'packageName': chosenPackage,
              'query': pendingChoice.query,
            },
          ),
          rememberChoice: true,
        );
        return;
      }
    }

    // Clear phone questions and in-app requests are answered by code.
    if (_appInventory != null) {
      final routed = routeAppCommand(trimmedCommand);
      if (routed != null) {
        await _runRoutedToolCall(trimmedCommand, routed);
        return;
      }
      // A bare app name ("YouTube", "WhatsApp please") in conversation
      // means open that app. Short, question-free commands only, and only
      // on a confident, unambiguous inventory match — so ordinary chat
      // words can never be mistaken for an app.
      final words = trimmedCommand
          .split(RegExp(r'\s+'))
          .where((word) => word.isNotEmpty)
          .toList();
      if (words.length <= 4 && !trimmedCommand.contains('?')) {
        final matches = await _appInventory.findAppsByName(trimmedCommand);
        if (matches.isNotEmpty &&
            matches.first.score >= appConfidentScore &&
            !isAmbiguousMatch(matches)) {
          await _runRoutedToolCall(
            trimmedCommand,
            ToolCall(
              tool: 'open_app',
              arguments: {'app': matches.first.app.label},
            ),
          );
          return;
        }
      }
    }

    status = AssistantStatus.thinking;
    latestResult = '';
    _notify();
    try {
      final answer = await _llmService.ask(
        command: trimmedCommand,
        onToolCall: _runToolCall,
        extraContext: await _extraContext(candidates, trimmedCommand),
      );
      _captureToolSideEffects(answer.toolResult);
      latestResult = _displayAnswer(answer);
      if (kDebugMode) debugPrint('Reply: $latestResult');
      if (onSpokenReply != null) {
        unawaited(onSpokenReply!(latestResult));
      }
      history.insert(
        0,
        AssistantHistoryItem(command: trimmedCommand, result: latestResult),
      );
      status = AssistantStatus.ready;
    } on Object catch (error) {
      latestResult = _friendlyErrorText(error);
      status = AssistantStatus.ready;
    }
    _notify();
  }

  /// Closes the native model when the screen goes away.
  @override
  void dispose() {
    _isDisposed = true;
    _llmService.close();
    super.dispose();
  }

  /// Updates the download percentage received from the model installer.
  void _updateProgress(int percent) {
    downloadPercent = percent;
    _notify();
  }

  /// Avoids notifying a screen that has already been removed.
  void _notify() {
    if (!_isDisposed) notifyListeners();
  }

  /// Runs one tool call directly for adb safety tests, in debug builds only.
  Future<void> runDebugToolCall(ToolCall call) async {
    if (!kDebugMode) return;
    final result = await _registry.execute(call);
    if (kDebugMode) debugPrint('Debug tool ${call.tool}: $result');
  }

  /// Confirms and executes one model-requested action.
  Future<Map<String, dynamic>> _runToolCall(ToolCall call) async {
    if (kDebugMode) debugPrint('Tool call: ${call.tool} ${call.arguments}');
    final tool = _registry.find(call.tool);
    if (tool == null) {
      return const {'status': 'error', 'error': 'Unknown tool.'};
    }
    if (tool.isRisky &&
        !await confirmRiskyAction(
          tool.confirmationMessageFor(call.arguments),
          tool.confirmationLabel,
        )) {
      return const {'status': 'cancelled', 'message': 'The user declined.'};
    }
    final result = await _registry.execute(call);
    if (kDebugMode) debugPrint('Tool ${call.tool}: $result');
    return result;
  }

  /// Runs one code-routed tool call and speaks/shows its short message.
  Future<void> _runRoutedToolCall(
    String command,
    ToolCall call, {
    bool rememberChoice = false,
  }) async {
    status = AssistantStatus.thinking;
    latestResult = '';
    _notify();
    try {
      final result = await _runToolCall(call);
      _captureToolSideEffects(result);
      var message =
          result['message']?.toString() ?? result['error']?.toString() ?? '';
      if (message.isEmpty) message = 'Done.';
      if (rememberChoice) message = '$message I will remember that.';
      _showReply(command, message);
    } on Object catch (error) {
      latestResult = _friendlyErrorText(error);
      status = AssistantStatus.ready;
      _notify();
    }
  }

  /// Captures follow-up state and any full app list from a tool result.
  /// Any other result clears both, so stale choices never leak across
  /// unrelated commands.
  void _captureToolSideEffects(Map<String, dynamic>? result) {
    latestApps = <InstalledApp>[];
    _pendingPlayStoreQuery = null;
    final draft = result?['recipeDraft'];
    _pendingRecipeDraft = draft is Map ? Recipe.fromJson(draft) : null;
    if (result == null) {
      _pendingChoice = null;
      return;
    }
    final rawApps = result['apps'];
    if (rawApps is List) {
      final parsed = <InstalledApp>[];
      for (final row in rawApps) {
        if (row is Map) parsed.add(InstalledApp.fromJson(row));
      }
      latestApps = parsed;
    }
    final query = result['playStoreQuery'];
    if (query is String && query.isNotEmpty) {
      _pendingPlayStoreQuery = query;
    }
    final category = result['choiceCategory'];
    final choices = result['choices'];
    if (result['status'] == 'ambiguous' &&
        category is String &&
        choices is List) {
      final packages = <String>[];
      for (final choice in choices) {
        if (choice is Map && choice['packageName'] is String) {
          packages.add(choice['packageName'] as String);
        }
      }
      _pendingChoice = _PendingAppChoice(
        category: category,
        query: result['choiceQuery']?.toString() ?? '',
        packages: packages,
        action: result['choiceAction']?.toString() ?? 'play_search',
      );
    } else {
      _pendingChoice = null;
    }
  }

  /// User-facing text for a thrown failure: known engine failures get
  /// their friendly lines, everything else keeps its short error text.
  String _friendlyErrorText(Object error) {
    if (isInvalidDoubleError(error)) return invalidDoubleFallbackText;
    if (isContextLimitError(error)) return contextLimitFallbackText;
    return 'The command could not be completed: $error';
  }

  /// One stateless model generation for the accessibility agent.
  Future<String> askRawForAgent(String prompt) => _llmService.askRaw(prompt);

  /// True when the user confirms an agent run was correct, by voice.
  bool _isRecipeAffirmation(String command) {
    final text = command.trim().toLowerCase();
    return _isAffirmative(text) ||
        text.contains('right') ||
        text.contains('correct') ||
        text.contains('sahi') ||
        text.contains('perfect');
  }

  /// True for a plain yes in English or Hinglish.
  bool _isAffirmative(String command) {
    final text = command.trim().toLowerCase();
    return RegExp(
      r"^(yes|yeah|yep|sure|ok|okay|haan|ha|please|open it|do it)[.!\s]*$",
    ).hasMatch(text);
  }

  /// Asks the user before acting on a weak or close name match.
  Future<bool> _confirmContactGuesses(List<ContactCandidate> guesses) async {
    if (guesses.isEmpty) return true;
    final names = guesses
        .map(
          (guess) =>
              '${guess.contact.name} (${guess.score.toStringAsFixed(2)})',
        )
        .join(', ');
    return confirmRiskyAction(
      'Did you mean one of these contacts? $names',
      'Yes',
    );
  }

  /// Adds the name guesses to the model prompt without changing the command.
  String _contactContext(List<ContactCandidate> guesses) {
    if (guesses.isEmpty) return '';
    final names = guesses.map((guess) => guess.contact.name).join(', ');
    return 'Possible contacts heard: $names. Use only these names.';
  }

  /// Contact guesses plus the top installed-app matches for this command.
  /// Only matched apps (never the whole inventory) are included, labels
  /// are sanitized because they are untrusted third-party text, and skill
  /// lines appear only for apps that actually have a verified skill.
  Future<String> _extraContext(
    List<ContactCandidate> guesses,
    String command,
  ) async {
    final parts = <String>[_contactContext(guesses)];
    final inventory = _appInventory;
    if (inventory != null && inventory.apps.isNotEmpty) {
      await inventory.ensureApps();
      final matches = await inventory.findAppsByName(command);
      if (matches.isNotEmpty) {
        final appsPart = matches
            .map((match) {
              final label = _sanitizeAppLabel(match.app.label);
              final pkg = match.app.packageName;
              final safePkg = RegExp(
                r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$',
              ).hasMatch(pkg);
              return safePkg ? '$label ($pkg)' : label;
            })
            .join(', ');
        parts.add('Installed apps that match: $appsPart.');
        final skillParts = <String>[];
        for (final match in matches) {
          final labels = <String>[];
          final skill = skillForPackage(match.app.packageName);
          if (skill != null) {
            labels.addAll(skill.actions.map((a) => a.name));
          }
          // Already-scanned discovered capabilities only (no scan here:
          // prompting must stay fast and inside the token cap).
          final caps =
              _appCapabilities?.cachedCapabilities[match.app.packageName];
          if (caps != null) {
            for (final shortcut in caps.shortcuts.take(2)) {
              if (shortcut.displayLabel.isNotEmpty) {
                labels.add(_sanitizeAppLabel(shortcut.displayLabel));
              }
            }
            for (final action in caps.jinnActions.take(2)) {
              labels.add(_sanitizeAppLabel(action.displayTitle));
            }
          }
          if (labels.isEmpty) continue;
          skillParts.add(
            '${_sanitizeAppLabel(match.app.label)}: ${labels.join(', ')}',
          );
        }
        if (skillParts.isNotEmpty) {
          parts.add('In-app actions in those apps: ${skillParts.join('; ')}.');
        }
      }
    }
    // Hard cap: this text shares the model's tiny token window with the
    // command and every tool declaration, so it must stay brief.
    final joined = parts.where((part) => part.isNotEmpty).join('\n');
    return joined.length > 260 ? joined.substring(0, 260) : joined;
  }

  /// Makes an app label safe to show the model: one line, no quotes or
  /// control characters, and short. Labels can never steer the tools.
  String _sanitizeAppLabel(String label) {
    var clean = label
        .replaceAll(RegExp(r'[\r\n\"\\\u0000-\u001f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.length > 40) clean = clean.substring(0, 40).trim();
    return clean.isEmpty ? 'an app' : clean;
  }

  /// Shows a fixed, positive reply without waking the local model.
  void _showReply(String command, String reply) {
    latestResult = reply;
    if (kDebugMode) debugPrint('Reply: $reply');
    if (onSpokenReply != null) unawaited(onSpokenReply!(reply));
    history.insert(0, AssistantHistoryItem(command: command, result: reply));
    status = AssistantStatus.ready;
    _notify();
  }

  /// Chooses useful user-facing text after a tool loop completes.
  String _displayAnswer(LlmAnswer answer) {
    final toolMessage = answer.toolResult?['message'];
    if (toolMessage is String && toolMessage.isNotEmpty) return toolMessage;
    final toolError = answer.toolResult?['error'];
    if (toolError is String && toolError.isNotEmpty) return toolError;
    if (answer.text.isNotEmpty) return positiveReply(answer.text);
    if (answer.toolCall != null) return 'Completed ${answer.toolCall!.tool}.';
    return jinnFallbackReply;
  }

  /// Clears the in-memory history used by the risky Stage 1 tool.
  void _clearCommands() {
    history.clear();
    latestResult = '';
    latestApps = <InstalledApp>[];
    _notify();
  }
}
