// What is this file for?
// Holds the simple voice state for the home screen and Settings: preparing,
// listening, finishing, engine choice, language hint and name teaching.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/contact_data.dart';
import '../core/constants.dart';
import '../core/personality_constants.dart';
import '../models/contact.dart';
import '../models/contact_candidate.dart';
import '../services/endpoint_settings_store.dart';
import '../services/name_alias_store.dart';
import '../services/name_matcher.dart';
import '../services/speech_service.dart';

part 'voice_controller_teaching.dart';
part 'voice_controller_helpers.dart';

/// The voice states shown by the microphone section.
enum VoiceStatus { idle, preparing, listening, finishing }

/// Downloads, runs and stops the selected offline speech engine.
class VoiceController extends ChangeNotifier {
  VoiceController({
    required this.onTranscript,
    required this.canRunCommands,
    this.beforeListening,
    this.afterListening,
    this.onListeningChanged,
    this.waitForSpokenReply,
    this.speakPrompt,
  }) : _matcher = NameMatcher(
         contacts: knownContacts,
         aliasStore: _aliasStore,
       ) {
    _engines = {
      sherpaEngineName: SherpaSpeechEngine(),
      androidEngineName: AndroidSpeechEngine(languageCode: ''),
    };
    _speech = SpeechService(initialEngine: _engines[sherpaEngineName]!);
  }

  static final NameAliasStore _aliasStore = NameAliasStore();
  static final EndpointSettingsStore _endpointStore = EndpointSettingsStore();
  DateTime? _lastLevelNotifyAt;
  double _lastNotifiedSilenceProgress = 0;

  /// Sends a finished transcript and its contact guesses to the assistant.
  final Future<void> Function(String command, List<ContactCandidate> candidates)
  onTranscript;

  /// Tells whether the offline brain is ready to understand a command.
  final bool Function() canRunCommands;

  /// Runs before the voice microphone opens, so the wake word can stop first.
  final Future<void> Function()? beforeListening;

  /// Runs after a voice command finishes, so the wake word can start again.
  final Future<void> Function()? afterListening;

  /// Tells the app and its notification that the microphone is recording.
  final Future<void> Function(bool listening)? onListeningChanged;

  /// Waits until the current spoken reply has finished playing. Used inside
  /// a conversation so the next listen never starts over the reply itself.
  final Future<void> Function()? waitForSpokenReply;

  /// Speaks a short conversation prompt (such as "Are you still there?").
  final Future<void> Function(String prompt)? speakPrompt;

  late final Map<String, SpeechEngine> _engines;
  late final SpeechService _speech;
  late final NameMatcher _matcher;
  VoiceStatus status = VoiceStatus.idle;
  String message = homeMicrophoneHint;
  String transcript = '';
  int downloadPercent = 0;
  bool isDownloading = false;
  String selectedEngine = sherpaEngineName;
  String selectedLanguage = 'Auto';

  /// Live microphone level, 0 to 1, while recording.
  double level = 0;

  /// How much of the automatic-send pause has passed, 0 to 1.
  double silenceProgress = 0;

  /// Quiet after speech that sends a command without another tap.
  Duration endpointSilence = voiceEndpointSilenceDefault;
  List<ContactCandidate> candidates = <ContactCandidate>[];
  Contact? teachingContact;
  int teachingSample = 0;
  final List<String> _taughtNames = <String>[];
  Timer? _maximumListenTimer;
  Timer? _noSpeechTimer;
  Future<void>? _enginePreparing;
  DateTime? _wakeStartedAt;
  bool _heardSpeech = false;
  bool _isDisposed = false;

  /// Conversation state for a wake-started session: listen, answer, listen
  /// again, until a goodbye/stop word, too much silence, or the time cap.
  bool _conversationActive = false;
  int _conversationGeneration = 0;
  DateTime? _conversationStartedAt;
  int _emptyConversationTurns = 0;

  /// True while a wake-started conversation is open between turns too.
  bool get isConversationActive => _conversationActive;

  /// True while the microphone is recording speech.
  bool get isListening => status == VoiceStatus.listening;

  /// True while the user must wait before tapping again.
  bool get isBusy =>
      status == VoiceStatus.preparing || status == VoiceStatus.finishing;

  /// Starts or stops listening when the big microphone is tapped. Tapping
  /// while a conversation is open (even between turns) ends the
  /// conversation instead of starting another one-shot command.
  Future<void> toggleMicrophone() async {
    if (status == VoiceStatus.listening) {
      stopConversation();
      await _finishListening();
      return;
    }
    if (isBusy) return;
    if (_conversationActive) {
      stopConversation();
      await _resumeWakeWord();
      return;
    }
    await _startListening();
  }

  /// Closes an open conversation. Any turn already finishing notices the
  /// generation change and returns to wake-word listening instead of
  /// reopening the microphone. Safe to call when no conversation is open.
  void stopConversation() {
    if (!_conversationActive) return;
    _conversationActive = false;
    _conversationGeneration++;
    _emptyConversationTurns = 0;
    _conversationStartedAt = null;
    _notify();
  }

  /// Loads the speech model at app start, so the first wake word does not have
  /// to wait several seconds for a cold model load before it can listen.
  Future<void> warmUp() async {
    final started = DateTime.now();
    try {
      endpointSilence = await _endpointStore.silenceDuration();
      await _ensureEngine(silent: true);
      if (kDebugMode) {
        debugPrint(
          'Speech warm-up ms: ${DateTime.now().difference(started).inMilliseconds}',
        );
      }
    } on Object {
      // A failed warm-up is retried by the normal listening flow.
    }
  }

  /// Starts a conversation after the wake word was heard: listen, answer,
  /// listen again, until the user says goodbye/stop. Returns true if the
  /// first listen really began.
  Future<bool> startFromWake() async {
    if (status == VoiceStatus.listening || isBusy) return false;
    _conversationActive = true;
    _conversationGeneration++;
    _emptyConversationTurns = 0;
    _conversationStartedAt = DateTime.now();
    _wakeStartedAt = DateTime.now();
    await _startListening();
    if (status != VoiceStatus.listening) {
      _conversationActive = false;
      _conversationGeneration++;
      _conversationStartedAt = null;
      return false;
    }
    return true;
  }

  /// Changes the engine and forgets the loaded model.
  Future<void> selectEngine(String engineName) async {
    if (!_engines.containsKey(engineName) || isBusy) return;
    selectedEngine = engineName;
    _speech.selectEngine(_engines[engineName]!);
    message = 'Selected $engineName';
    _notify();
  }

  /// Changes and remembers the pause that sends a command automatically.
  /// The new pause applies to the next recording.
  Future<void> selectEndpointSilence(Duration pause) async {
    if (!voiceEndpointSilenceOptions.contains(pause)) return;
    endpointSilence = pause;
    await _endpointStore.save(pause);
    final index = voiceEndpointSilenceOptions.indexOf(pause);
    message = 'Pause before sending: ${voiceEndpointSilenceLabels[index]}';
    _notify();
  }

  /// Changes the language hint shown in Settings and passed to Android.
  Future<void> selectLanguage(String language) async {
    selectedLanguage = language;
    final code = _languageCode(language);
    final engine = _engines[androidEngineName];
    if (engine is AndroidSpeechEngine) {
      _engines[androidEngineName] = AndroidSpeechEngine(languageCode: code);
      if (selectedEngine == androidEngineName) {
        _speech.selectEngine(_engines[androidEngineName]!);
      }
    }
    message = 'Language: $language. The model still auto-detects.';
    _notify();
  }

  /// Releases engines when the home screen is removed.
  @override
  void dispose() {
    _isDisposed = true;
    _conversationActive = false;
    _conversationGeneration++;
    _setListeningIndicator(false);
    _maximumListenTimer?.cancel();
    _noSpeechTimer?.cancel();
    for (final engine in _engines.values) {
      unawaited(engine.dispose());
    }
    super.dispose();
  }

  /// Prepares the selected engine, then starts recording.
  Future<void> _startListening() async {
    try {
      await beforeListening?.call();
    } on Object {
      // The wake word is optional; its pause must not block the microphone.
    }
    status = VoiceStatus.preparing;
    transcript = '';
    level = 0;
    silenceProgress = 0;
    _lastNotifiedSilenceProgress = 0;
    _lastLevelNotifyAt = null;
    downloadPercent = 0;
    isDownloading = false;
    _notify();
    try {
      await _ensureEngine();
      // Raise the background microphone service before the recorder opens,
      // so recording stays legal even if the app is backgrounded right now.
      _setListeningIndicator(true);
      await _speech.startListening(
        onSpeechEnd: _handleSpeechEnd,
        onPartialText: _showPartialText,
        onLevel: _showLevel,
        endpointSilence: endpointSilence,
      );
      status = VoiceStatus.listening;
      message = _conversationActive
          ? voiceConversationHint
          : voiceListeningHint;
      _setListeningIndicator(true);
      if (kDebugMode && _wakeStartedAt != null) {
        debugPrint(
          'Wake to listening: '
          '${DateTime.now().difference(_wakeStartedAt!).inMilliseconds} ms',
        );
      }
      _wakeStartedAt = null;
      _heardSpeech = false;
      _maximumListenTimer = Timer(voiceMaxListeningDuration, _handleSpeechEnd);
      // If nothing is said after a wake, stop quickly so the wake word starts
      // listening again instead of making the user wait for the full timeout.
      _noSpeechTimer?.cancel();
      _noSpeechTimer = Timer(voiceNoSpeechTimeout, () {
        if (!_heardSpeech) _handleSpeechEnd();
      });
    } on Object catch (error) {
      status = VoiceStatus.idle;
      _conversationActive = false;
      _conversationGeneration++;
      _conversationStartedAt = null;
      level = 0;
      silenceProgress = 0;
      message = error.toString().toLowerCase().contains('permission')
          ? voicePermissionDeniedMessage
          : voiceUnavailableMessage;
      _setListeningIndicator(false);
      await _resumeWakeWord();
    }
    _notify();
  }

  /// Starts the wake word again when a voice command is not running.
  Future<void> _resumeWakeWord() async {
    try {
      await afterListening?.call();
    } on Object {
      // The wake word is optional; its restart must not break the app.
    }
  }

  /// Closes the open conversation and returns to wake-word listening.
  void _endConversation() {
    _conversationActive = false;
    _conversationGeneration++;
    _emptyConversationTurns = 0;
    _conversationStartedAt = null;
    message = voiceConversationEndedMessage;
    _notify();
  }

  /// Speaks one short conversation prompt, ignoring every failure. The
  /// wait is bounded so a stuck speech engine cannot wedge the loop with
  /// the microphone closed and the wake word still paused.
  Future<void> _speakPrompt(String prompt) async {
    final speak = speakPrompt;
    if (speak == null) return;
    try {
      await speak(prompt).timeout(const Duration(seconds: 30));
    } on Object {
      // A missing or stuck voice must never break the conversation loop.
    }
  }

  /// Decides what happens after one finished turn. Outside a conversation
  /// this is the old behaviour (resume the wake word). Inside one, the
  /// reply is allowed to finish speaking, then listening reopens at once —
  /// like a phone call — unless the user said goodbye/stop, stayed silent
  /// too long, or the session hit its time cap.
  Future<void> _finishConversationTurn({
    required bool wasConversation,
    required bool replySpoken,
    required bool endAfterTurn,
    required bool heardNoSpeech,
  }) async {
    if (!wasConversation || !_conversationActive) {
      await _resumeWakeWord();
      return;
    }
    final generation = _conversationGeneration;

    bool cancelled() =>
        _isDisposed ||
        !_conversationActive ||
        generation != _conversationGeneration;

    if (replySpoken) {
      try {
        await waitForSpokenReply?.call();
      } on Object {
        // Waiting is best effort; opening the mic late beats never.
      }
    }
    if (cancelled()) {
      await _resumeWakeWord();
      return;
    }
    if (endAfterTurn) {
      _endConversation();
      await _resumeWakeWord();
      return;
    }

    if (heardNoSpeech &&
        _emptyConversationTurns >= voiceConversationMaxEmptyTurns) {
      await _speakPrompt(voiceConversationClosingPrompt);
      if (cancelled()) {
        await _resumeWakeWord();
        return;
      }
      _endConversation();
      await _resumeWakeWord();
      return;
    }
    if (heardNoSpeech && _emptyConversationTurns == 2) {
      await _speakPrompt(voiceStillTherePrompt);
      if (cancelled()) {
        await _resumeWakeWord();
        return;
      }
    }

    final startedAt = _conversationStartedAt;
    if (startedAt != null &&
        DateTime.now().difference(startedAt) >= voiceConversationMaxDuration) {
      await _speakPrompt(voiceConversationClosingPrompt);
      if (cancelled()) {
        await _resumeWakeWord();
        return;
      }
      _endConversation();
      await _resumeWakeWord();
      return;
    }

    // Still talking: reopen the microphone for the next turn right away.
    // The wake word stays paused because beforeListening is a no-op while
    // already paused, and the engine is already warm from this turn.
    await _startListening();
  }

  /// Shares one load between the startup warm-up and a wake command.
  Future<void> _ensureEngine({bool silent = false}) {
    final preparing = _enginePreparing;
    if (preparing != null) return preparing;
    late final Future<void> future;
    future = _prepareEngine(silent: silent).whenComplete(() {
      if (identical(_enginePreparing, future)) _enginePreparing = null;
    });
    _enginePreparing = future;
    return future;
  }

  /// Downloads once, then loads the engine with name hints.
  Future<void> _prepareEngine({bool silent = false}) async {
    if (!await _speech.isAvailable()) {
      throw StateError('This speech engine is not available.');
    }
    if (!silent) {
      message = voicePreparingMessage;
      _notify();
    }
    if (!await _speech.isInstalled()) {
      isDownloading = true;
      await _speech.prepare(onProgress: _showDownloadProgress);
      isDownloading = false;
    }
    await _speech.initialize(
      hotwords: await _matcher.allNames(),
      languageCode: _languageCode(selectedLanguage),
    );
  }

  /// Finishes recording, matches names and hands the text to the assistant.
  Future<void> _finishListening() async {
    if (status != VoiceStatus.listening) return;
    status = VoiceStatus.finishing;
    _setListeningIndicator(false);
    level = 0;
    silenceProgress = 0;
    _maximumListenTimer?.cancel();
    _noSpeechTimer?.cancel();
    message = voiceFinishingMessage;
    _notify();

    final wasConversation = _conversationActive;
    var replySpoken = false;
    var endAfterTurn = false;
    var turnText = '';

    try {
      String heardText;
      try {
        heardText = await _speech.stopAndTranscribe();
      } on Object {
        heardText = '';
      }
      final transcript = _removeWakeName(heardText);
      turnText = transcript;
      this.transcript = transcript;
      status = VoiceStatus.idle;
      if (wasConversation) {
        _emptyConversationTurns = transcript.isEmpty
            ? _emptyConversationTurns + 1
            : 0;
        endAfterTurn = isStopConversationCommand(transcript);
      }
      if (teachingContact != null) {
        await _saveTeachingSample(transcript);
        return;
      }
      if (transcript.isEmpty) {
        message = voiceNoSpeechMessage;
        _notify();
        return;
      }
      candidates = await _matcher.match(transcript);
      message = candidates.isEmpty
          ? homeMicrophoneHint
          : 'Heard: ${candidates.first.matchedName}';
      _notify();
      if (!canRunCommands()) {
        // Reopening the microphone would only collect commands nobody can
        // run yet, so this turn closes any open conversation.
        endAfterTurn = true;
        message = voiceBrainNotReadyMessage;
        _notify();
        return;
      }
      replySpoken = true;
      await onTranscript(transcript, candidates);
    } finally {
      await _finishConversationTurn(
        wasConversation: wasConversation,
        replySpoken: replySpoken,
        endAfterTurn: endAfterTurn,
        heardNoSpeech: turnText.isEmpty,
      );
    }
  }

  /// Updates the visible listening indicator in the app and notification.
  void _setListeningIndicator(bool listening) {
    final changed = onListeningChanged;
    if (changed == null) return;
    unawaited(changed(listening));
  }

  /// Avoids notifying a home screen that has already been removed.
  void _notify() {
    if (!_isDisposed) notifyListeners();
  }
}
