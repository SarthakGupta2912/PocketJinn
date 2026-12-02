// What is this file for?
// Holds the simple voice state for the home screen and Settings: preparing,
// listening, finishing, engine choice, language hint and name teaching.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/contact_data.dart';
import '../core/constants.dart';
import '../models/contact.dart';
import '../models/contact_candidate.dart';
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

  /// True while the microphone is recording speech.
  bool get isListening => status == VoiceStatus.listening;

  /// True while the user must wait before tapping again.
  bool get isBusy =>
      status == VoiceStatus.preparing || status == VoiceStatus.finishing;

  /// Starts or stops listening when the big microphone is tapped.
  Future<void> toggleMicrophone() async {
    if (status == VoiceStatus.listening) {
      await _finishListening();
      return;
    }
    if (isBusy) return;
    await _startListening();
  }

  /// Loads the speech model at app start, so the first wake word does not have
  /// to wait several seconds for a cold model load before it can listen.
  Future<void> warmUp() async {
    final started = DateTime.now();
    try {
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

  /// Starts listening after the wake word was heard. Returns true if it began.
  Future<bool> startFromWake() async {
    if (status == VoiceStatus.listening || isBusy) return false;
    _wakeStartedAt = DateTime.now();
    await _startListening();
    return status == VoiceStatus.listening;
  }

  /// Changes the engine and forgets the loaded model.
  Future<void> selectEngine(String engineName) async {
    if (!_engines.containsKey(engineName) || isBusy) return;
    selectedEngine = engineName;
    _speech.selectEngine(_engines[engineName]!);
    message = 'Selected $engineName';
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
    downloadPercent = 0;
    isDownloading = false;
    _notify();
    try {
      await _ensureEngine();
      await _speech.startListening(
        onSpeechEnd: _handleSpeechEnd,
        onPartialText: _showPartialText,
      );
      status = VoiceStatus.listening;
      message = voiceListeningHint;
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
    } on Object {
      status = VoiceStatus.idle;
      message = voiceUnavailableMessage;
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
    _maximumListenTimer?.cancel();
    _noSpeechTimer?.cancel();
    message = voiceFinishingMessage;
    _notify();

    try {
      String heardText;
      try {
        heardText = await _speech.stopAndTranscribe();
      } on Object {
        heardText = '';
      }
      final transcript = _removeWakeName(heardText);
      this.transcript = transcript;
      status = VoiceStatus.idle;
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
        message = voiceBrainNotReadyMessage;
        _notify();
        return;
      }
      await onTranscript(transcript, candidates);
    } finally {
      await _resumeWakeWord();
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
