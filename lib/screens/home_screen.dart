// What is this file for?
// The main Pocket Jinn screen. It connects the assistant and voice controllers
// to the status, command, result and recent-command cards.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/app_theme.dart';
import '../core/constants.dart';
import '../controllers/assistant_controller.dart';
import '../controllers/voice_controller.dart';
import '../controllers/wake_word_controller.dart';
import '../models/contact_candidate.dart';
import '../services/agent_loop_service.dart';
import '../services/app_capability_service.dart';
import '../services/app_inventory_service.dart';
import '../services/debug_command_service.dart';
import '../services/recipe_service.dart';
import '../services/tts_service.dart';
import '../services/wake_settings_store.dart';
import '../services/weather_service.dart';
import '../screens/agent_run_screen.dart';
import '../screens/app_capabilities_screen.dart';
import '../screens/my_apps_screen.dart';
import '../screens/onboarding_screen.dart';
import '../screens/settings_screen.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/app_text.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/app_card.dart';
import '../widgets/app_list_tile.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/brain_status_card.dart';
import '../widgets/command_input_card.dart';
import '../widgets/command_result_card.dart';
import '../widgets/how_it_works_card.dart';
import '../widgets/jinn_orb.dart';
import '../widgets/microphone_section.dart';
import '../widgets/recent_commands_card.dart';
import '../widgets/responsive_body.dart';
import '../widgets/welcome_card.dart';

/// Channel used only for the phone's coarse (network) location.
const MethodChannel weatherChannel = MethodChannel(
  'com.Sarthak.pocket_jinn/weather',
);

/// Reads coarse location from Android, or null when permission is missing.
Future<WeatherPosition?> coarseWeatherLocation() async {
  try {
    final reply = await weatherChannel.invokeMethod<Map<dynamic, dynamic>>(
      'coarseLocation',
    );
    if (reply == null) return null;
    return WeatherPosition(
      latitude: (reply['latitude'] as num).toDouble(),
      longitude: (reply['longitude'] as num).toDouble(),
    );
  } on Object {
    return null;
  }
}

/// The first screen a user sees when the app opens.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// Owns the assistant and voice controllers for the home screen lifetime.
class _HomeScreenState extends State<HomeScreen> {
  late final AssistantController _controller;
  late final VoiceController _voiceController;
  late final WakeWordController _wakeController;
  late final TtsService _ttsService;
  late final DebugCommandService _debugService;
  late final AppInventoryService _appInventory;
  late final AppCapabilityService _appCapabilities;
  late final RecipeService _recipes;
  late final AgentLoopService _agentService;
  bool _agentScreenOpen = false;

  @override
  void initState() {
    super.initState();
    _ttsService = TtsService();
    _appInventory = AppInventoryService();
    _appCapabilities = AppCapabilityService(inventory: _appInventory);
    _recipes = RecipeService();
    _agentService = AgentLoopService(
      inventory: _appInventory,
      askRaw: (prompt) => _controller.askRawForAgent(prompt),
      onConfirm: ({required title, required message, required label}) =>
          AppConfirmDialog.show(
            context: context,
            title: title,
            message: message,
            confirmLabel: label,
          ),
      onAskText: _askAgentText,
      onRunStarted: _openAgentScreen,
      recipes: _recipes,
    );
    unawaited(_prepareVoice());
    _controller = AssistantController(
      confirmRiskyAction: _confirmRiskyAction,
      stopVoice: _stopVoice,
      stopWake: () => _wakeController.stop(),
      tempDirectory: getApplicationSupportDirectory,
      weather: WeatherService(locationProvider: coarseWeatherLocation),
      appInventory: _appInventory,
      appCapabilities: _appCapabilities,
      agentService: _agentService,
      recipeService: _recipes,
      onSpokenReply: (reply) => _ttsService.speak(reply),
    );
    _wakeController = WakeWordController(onWake: _startVoiceFromWake);
    _voiceController = VoiceController(
      onTranscript: _handleTranscript,
      canRunCommands: () => _controller.status == AssistantStatus.ready,
      beforeListening: _wakeController.pause,
      afterListening: _wakeController.resume,
      onListeningChanged: _wakeController.setCommandListening,
      waitForSpokenReply: _waitForReplySpeech,
      speakPrompt: (prompt) => _ttsService.speak(prompt),
    );
    _debugService = DebugCommandService(
      onAudioFile: _voiceController.runDebugAudioFile,
      onText: _controller.ask,
      onName: _voiceController.checkName,
      onWakeFile: _wakeController.feedDebugWakeFile,
      onRecordWake: (path, seconds) => _wakeController.recordDebugWav(
        path,
        length: Duration(seconds: seconds),
      ),
      onToolCall: _controller.runDebugToolCall,
    );
    _debugService.start();
    unawaited(_appInventory.initialize());
    unawaited(_appCapabilities.initialize());
    unawaited(_agentService.initialize());
    unawaited(_controller.restoreBrain());
    unawaited(_voiceController.warmUp());
    unawaited(_wakeController.initialize());
    unawaited(_maybeShowOnboarding());
  }

  /// Loads the saved voice and starts the speech engine before the first reply.
  Future<void> _prepareVoice() async {
    await _ttsService.loadSettings();
    await _ttsService.prepare(onProgress: (_) {});
  }

  /// Shows the always-on help once, on the first launch.
  Future<void> _maybeShowOnboarding() async {
    final store = WakeSettingsStore();
    if (await store.isOnboardingDone()) return;
    await store.setOnboardingDone();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (context) => const OnboardingScreen()),
    );
  }

  @override
  void dispose() {
    _debugService.stop();
    _agentService.dispose();
    _recipes.dispose();
    _appCapabilities.dispose();
    _appInventory.dispose();
    _wakeController.dispose();
    _voiceController.dispose();
    _ttsService.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// Builds a single centered column that scrolls on small screens.
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_controller, _voiceController]),
      builder: (context, child) => AppScaffold(
        title: _voiceController.isListening ? appListeningTitle : appName,
        actions: [
          AppIconButton(
            icon: Icons.settings_rounded,
            tooltip: settingsTitle,
            onPressed: _openSettings,
          ),
        ],
        body: ResponsiveBody(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(
              top: AppSpacing.small,
              bottom: AppSpacing.extraLarge,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const WelcomeCard(
                  wakeName: defaultWakeName,
                  statusLabel: homeStatusReady,
                ),
                const SizedBox(height: AppSpacing.large),
                AppCard(
                  child: Column(
                    children: [
                      SizedBox(
                        height: 180,
                        child: GestureDetector(
                          onTap: _stopVoice,
                          child: JinnOrb(
                            state: _ttsService.isSpeaking
                                ? JinnOrbState.speaking
                                : _voiceController.isListening
                                ? JinnOrbState.listening
                                : _controller.status == AssistantStatus.thinking
                                ? JinnOrbState.thinking
                                : JinnOrbState.idle,
                            // While listening the orb breathes with the
                            // user's own voice level; while speaking it
                            // follows the reply voice instead.
                            level: _voiceController.isListening
                                ? _voiceController.level
                                : _ttsService.currentLevel,
                          ),
                        ),
                      ),
                      if (_controller.latestResult.isNotEmpty)
                        AppText(
                          _controller.latestResult,
                          role: AppTextRole.caption,
                          textAlign: TextAlign.center,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.large),
                BrainStatusCard(controller: _controller),
                const SizedBox(height: AppSpacing.large),
                CommandInputCard(controller: _controller),
                const SizedBox(height: AppSpacing.large),
                CommandResultCard(result: _controller.latestResult),
                if (_controller.latestApps.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.large),
                  _buildLatestAppsCard(),
                ],
                const SizedBox(height: AppSpacing.large),
                MicrophoneSection(
                  onPressed: _voiceController.toggleMicrophone,
                  statusText: _voiceController.message,
                  transcript: _voiceController.transcript,
                  isListening: _voiceController.isListening,
                  isBusy: _voiceController.isBusy,
                  progress: _voiceController.isDownloading
                      ? _voiceController.downloadPercent / 100
                      : null,
                  level: _voiceController.level,
                  silenceProgress: _voiceController.silenceProgress,
                ),
                const SizedBox(height: AppSpacing.large),
                const HowItWorksCard(),
                const SizedBox(height: AppSpacing.large),
                RecentCommandsCard(items: _controller.history),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Sends a voice transcript and its name guesses to the assistant.
  Future<void> _handleTranscript(
    String text,
    List<ContactCandidate> guesses,
  ) async {
    await _controller.ask(
      text,
      candidates: guesses,
      confirmNames: _voiceController.isNameMatchUncertain(guesses),
    );
  }

  /// Stops speech, any open conversation, and microphone capture.
  Future<void> _stopVoice() async {
    _voiceController.stopConversation();
    await _ttsService.stop();
    if (_voiceController.isListening) {
      await _voiceController.toggleMicrophone();
    }
  }

  /// Waits until the reply that was just requested has finished speaking,
  /// so a conversation can reopen the microphone without hearing Jinn
  /// talk to itself. Bounded, so a stuck voice engine cannot hang a turn.
  Future<void> _waitForReplySpeech() async {
    final started = DateTime.now();
    // The reply is requested just before this wait starts; give it a
    // moment to register as speaking before watching for the end.
    while (!_ttsService.isSpeaking &&
        DateTime.now().difference(started) <
            const Duration(milliseconds: 1200)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final speakingStarted = DateTime.now();
    while (_ttsService.isSpeaking &&
        DateTime.now().difference(speakingStarted) <
            const Duration(minutes: 2)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// Starts a command when the wake word is heard, closing Settings first.
  Future<bool> _startVoiceFromWake() async {
    if (!mounted) return false;
    Navigator.of(context).popUntil((route) => route.isFirst);
    return _voiceController.startFromWake();
  }

  /// Shows the latest routed app list (short summary was spoken).
  Widget _buildLatestAppsCard() {
    final apps = _controller.latestApps;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppText(
            'Apps (${apps.length})',
            role: AppTextRole.title,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.small),
          for (final app in apps.take(8))
            AppListTile(
              app: app,
              inventory: _appInventory,
              onTap: () =>
                  unawaited(openInstalledApp(context, _appInventory, app)),
              onLongPress: () => unawaited(
                showInstalledAppInfo(
                  context,
                  app,
                  onShowCapabilities: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (context) => AppCapabilitiesScreen(
                        app: app,
                        inventory: _appInventory,
                        capabilities: _appCapabilities,
                        agent: _agentService,
                        recipes: _recipes,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (apps.length > 8)
            AppText(
              'And ${apps.length - 8} more in My apps.',
              role: AppTextRole.caption,
              useMutedColor: true,
              textAlign: TextAlign.center,
            ),
          const SizedBox(height: AppSpacing.small),
          AppButton(
            label: 'See all my apps',
            icon: Icons.apps_rounded,
            isSecondary: true,
            onPressed: _openMyApps,
          ),
        ],
      ),
    );
  }

  /// Opens the full inventory screen.
  void _openMyApps() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => MyAppsScreen(
          inventory: _appInventory,
          capabilities: _appCapabilities,
          agent: _agentService,
          recipes: _recipes,
        ),
      ),
    );
  }

  /// Opens the agent run screen once per run.
  void _openAgentScreen() {
    if (!mounted || _agentScreenOpen) return;
    _agentScreenOpen = true;
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (context) => AgentRunScreen(agent: _agentService),
          ),
        )
        .whenComplete(() => _agentScreenOpen = false);
  }

  /// Asks for free text (teach-mode parameter naming).
  Future<String?> _askAgentText(String prompt) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const AppText('Teach Jinn', role: AppTextRole.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppText(prompt, role: AppTextRole.body),
            AppTextField(
              controller: controller,
              hintText: 'Parameter name (blank keeps it fixed)',
            ),
          ],
        ),
        actions: [
          AppButton(
            label: 'Cancel',
            isSecondary: true,
            expand: false,
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
          AppButton(
            label: 'OK',
            expand: false,
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  /// Opens the Stage 3B speech settings screen.
  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => SettingsScreen(
          voiceController: _voiceController,
          wakeController: _wakeController,
          ttsService: _ttsService,
          appInventory: _appInventory,
          agentService: _agentService,
          recipes: _recipes,
        ),
      ),
    );
  }

  /// Asks the user before a tool calls, messages or removes history.
  Future<bool> _confirmRiskyAction(String message, String confirmLabel) {
    return AppConfirmDialog.show(
      context: context,
      title: 'Confirm action',
      message: message,
      confirmLabel: confirmLabel,
    );
  }
}
