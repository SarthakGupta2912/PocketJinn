// What is this file for?
// Owns every Flutter Edge AI call so the model package can be replaced in one
// place later without spreading model details through the app.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

import '../core/personality_constants.dart';
import '../models/tool_call.dart';
import '../tools/base_tool.dart';
import 'command_shortcuts.dart';
import 'raw_tool_call.dart';

/// A completed local-model answer, including any tool calls it made.
class LlmAnswer {
  const LlmAnswer({required this.text, this.toolCall, this.toolResult});

  /// Final natural-language answer, when the model supplied one.
  final String text;

  /// The normalized app tool call, when one was requested.
  final ToolCall? toolCall;

  /// The result sent back to the model after execution.
  final Map<String, dynamic>? toolResult;
}

/// Spoken/displayed when even a fresh, context-free retry does not fit
/// the model's token window. Friendly on purpose: the user should never
/// see the raw engine exception.
const String contextLimitFallbackText =
    'Sorry, that was too long for my built-in brain. Please try a shorter command.';

/// Spoken/displayed when the model layer fails parsing a numeric value
/// ("Invalid double" from the engine/packages). Handled like a context
/// failure: one fresh retry, then this friendly line, never the raw text.
const String invalidDoubleFallbackText =
    'Sorry, I could not do that. Please try again.';

/// True when [error] is a numeric-parse failure from the model layer.
bool isInvalidDoubleError(Object error) {
  final text = error.toString().toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  return text.contains('invaliddouble');
}

/// True when [error] means the model ran out of context tokens, whatever
/// wording or type name the engine used for that failure.
bool isContextLimitError(Object error) {
  final text = error.toString().toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  return text.contains('contextlimit') ||
      text.contains('tokenlimit') ||
      text.contains('contextlength') ||
      text.contains('toomanytokens') ||
      text.contains('exceedscontext') ||
      text.contains('maxseqlen');
}

/// Downloads, loads and queries the pinned FunctionGemma model.
class LlmService {
  LlmService({required this.tools});

  /// Registers the LiteRT-LM engine before the Flutter app starts.
  static Future<void> initialize() async {
    await FlutterEdgeAi.initialize(inferenceEngines: const [LiteRtLmEngine()]);
  }

  /// Tool implementations used to create model declarations.
  final List<BaseTool> tools;
  InferenceModel? _model;
  InferenceChat? _chat;

  /// True when the next command must start from a brand-new native chat.
  ///
  /// `clearHistory()` alone leaves a pending tool call in the litertlm session
  /// on this device, so the next command is mistaken for a tool response and
  /// the turn is cancelled. A full close and reopen is the reliable reset.
  bool _needsFreshChat = false;

  /// Model folder name used by the catalog installer on this device.
  static const String _installedModelName = 'functiongemma-270m-it';

  /// Opens the pinned model only when it is already installed.
  Future<bool> openInstalledModel() async {
    if (!await _isModelInstalled()) return false;
    await _openChat(_pinnedVariant());
    return true;
  }

  /// Installs the catalog model and opens its function-calling chat.
  Future<void> prepare({required void Function(int) onProgress}) async {
    final variant = _pinnedVariant();
    if (!await _isModelInstalled()) {
      await FlutterEdgeAi.installModelFromCatalog(
        variant,
      ).withProgress(onProgress).install();
    }
    await _openChat(variant);
  }

  /// Sends one command and lets the caller execute each requested tool.
  ///
  /// A context-limit failure (the 270M model's 1024-token window filling
  /// up) is retried once from a fresh chat with the extra context dropped,
  /// and then reported as a friendly short answer instead of throwing the
  /// raw exception at the user.
  Future<LlmAnswer> ask({
    required String command,
    required Future<Map<String, dynamic>> Function(ToolCall) onToolCall,
    String extraContext = '',
  }) async {
    try {
      return await _askOnce(
        command: command,
        onToolCall: onToolCall,
        extraContext: extraContext,
      );
    } on Object catch (error) {
      final contextFailure = isContextLimitError(error);
      if (!contextFailure && !isInvalidDoubleError(error)) rethrow;
      await resetConversation();
      if (extraContext.isNotEmpty) {
        try {
          return await _askOnce(
            command: command,
            onToolCall: onToolCall,
            extraContext: '',
          );
        } on Object catch (retryError) {
          if (isContextLimitError(retryError)) {
            return const LlmAnswer(text: contextLimitFallbackText);
          }
          if (isInvalidDoubleError(retryError)) {
            return const LlmAnswer(text: invalidDoubleFallbackText);
          }
          rethrow;
        }
      }
      return LlmAnswer(
        text: contextFailure
            ? contextLimitFallbackText
            : invalidDoubleFallbackText,
      );
    }
  }

  Future<LlmAnswer> _askOnce({
    required String command,
    required Future<Map<String, dynamic>> Function(ToolCall) onToolCall,
    String extraContext = '',
  }) async {
    final fullCommand = extraContext.isEmpty
        ? command
        : '$command\n$extraContext';
    // Small local rules do not need the model, so answer them before paying
    // for a chat reopen. Match them on the command alone: the appended
    // context (app/contact hints) must not change what a shortcut reads.
    final shortcut = commandShortcut(command);
    if (shortcut != null) {
      final result = await onToolCall(shortcut);
      return LlmAnswer(text: '', toolCall: shortcut, toolResult: result);
    }
    // The 270M model has a 1024 token window and its native session keeps the
    // whole transcript. Start over before it fills up so a long conversation
    // cannot fail with a context-limit error on the next command.
    if (_needsFreshChat) {
      _needsFreshChat = false;
      await resetConversation();
    } else if ((_chat?.currentTokens ?? 0) > 600) {
      await resetConversation();
    }
    final chat = _chat;
    if (chat == null) throw StateError('The local model is not ready.');
    await chat.addQueryChunk(Message.text(text: fullCommand, isUser: true));
    final text = StringBuffer();
    ToolCall? call;
    Map<String, dynamic>? result;
    try {
      await for (final response in chat.generateChatResponseWithTools(
        onToolCall: (functionCall) async {
          call = ToolCall(
            tool: functionCall.name,
            arguments: Map<String, dynamic>.from(functionCall.args),
          );
          result = await onToolCall(call!);
          return result!;
        },
        // One turn is enough: a tool result already contains the spoken
        // answer. Asking the 270M model for a follow-up needs another prefill
        // and overflows its 1024 token window once the tool result is added.
        maxToolTurns: 1,
      )) {
        if (response case TextResponse(:final token)) text.write(token);
      }
    } on Object {
      // A failed turn can leave a tool call without its answer in the reused
      // chat. Start a fresh conversation so the next command still works.
      await resetConversation();
      rethrow;
    }

    final raw = text.toString();
    final leaked = parseRawToolCall(raw, knownTools: _knownToolNames);
    if (leaked != null) {
      // The model wrote the call as plain text. Run it here, then start a
      // fresh conversation because the half-written call is already in the
      // chat history and would break the next turn.
      call = leaked;
      try {
        result = await onToolCall(leaked);
      } finally {
        // The half-written call is already in the chat history, so the next
        // command must start from a fresh chat.
        _needsFreshChat = true;
      }
      return LlmAnswer(text: '', toolCall: call, toolResult: result);
    }

    if (call != null) {
      // The native session keeps the call and its result, and the small model
      // has no room for another command on top of them. Reopen before the
      // next command so the pending call cannot swallow it.
      _needsFreshChat = true;
    }
    return LlmAnswer(text: _cleanText(raw), toolCall: call, toolResult: result);
  }

  /// One stateless raw generation for the accessibility agent (Stage 11):
  /// fresh chat every call, so screen prompts never accumulate in the
  /// session history and overflow the 1024-token window. The agent builds
  /// its context (goal, recent actions, compact screen) into [prompt]
  /// itself and expects one JSON action back.
  Future<String> askRaw(String prompt) async {
    await resetConversation();
    final chat = _chat;
    if (chat == null) throw StateError('The local model is not ready.');
    await chat.addQueryChunk(Message.text(text: prompt, isUser: true));
    final text = StringBuffer();
    await for (final response in chat.generateChatResponseAsync()) {
      if (response case TextResponse(:final token)) text.write(token);
    }
    // The agent prompt now lives in this session; force the next normal
    // ask() to start clean as well.
    _needsFreshChat = true;
    return text.toString();
  }

  /// Recreates the chat so a failed or malformed turn cannot poison the next.
  Future<void> resetConversation() async {
    if (_chat == null) return;
    try {
      await _chat?.close();
    } on Object catch (error) {
      if (kDebugMode) debugPrint('Chat close failed: $error');
    }
    _chat = null;
    try {
      await _model?.close();
    } on Object catch (error) {
      if (kDebugMode) debugPrint('Model close failed: $error');
    }
    _model = null;
    try {
      await _openChat(_pinnedVariant());
    } on Object catch (error) {
      if (kDebugMode) debugPrint('Chat reopen failed: $error');
    }
  }

  /// Closes the native model and chat when the controller is disposed.
  Future<void> close() async {
    await _chat?.close();
    await _model?.close();
    _chat = null;
    _model = null;
  }

  /// Names the app is allowed to execute, used when reading a leaked call.
  Set<String> get _knownToolNames => {for (final tool in tools) tool.name};

  /// Matches the installed file id with or without its `.litertlm` suffix.
  Future<bool> _isModelInstalled() async {
    final installed = await FlutterEdgeAi.listInstalledModels();
    return installed.any((name) {
      final lowerName = name.toLowerCase();
      return lowerName == _installedModelName ||
          lowerName == '$_installedModelName.litertlm';
    });
  }

  /// The single catalog variant this stage supports.
  InferenceVariant _pinnedVariant() =>
      LiteRtLmModels.functiongemma270mIt.generic;

  /// Opens a model and creates its package-managed FunctionGemma tool chat.
  Future<void> _openChat(InferenceVariant variant) async {
    _model = await FlutterEdgeAi.getActiveModel(
      defaults: variant.runtimeDefaults,
    );
    _chat = await _model!.openChat(
      modelType: ModelType.functionGemma,
      supportsFunctionCalls: true,
      tools: [for (final tool in tools) _toPackageTool(tool)],
      topK: 1,
      temperature: 0,
      maxOutputTokens: 128,
      // Keep this short: every tool schema already counts toward the small
      // 1024 token window of the pinned model.
      systemInstruction: jinnSystemPrompt,
    );
  }

  /// Converts the app-neutral declaration to the package declaration.
  Tool _toPackageTool(BaseTool tool) => Tool(
    name: tool.name,
    description: tool.description,
    parameters: tool.parameters,
  );

  /// Removes empty output and leaked call markup without changing real text.
  String _cleanText(String text) {
    final cleaned = stripRawToolCall(text);
    if (cleaned.isEmpty) return '';
    final parsed = ToolCall.tryParse(cleaned);
    if (parsed != null) return jsonEncode(parsed.toJson());
    return cleaned;
  }
}
