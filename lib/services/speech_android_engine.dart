// What is this file for?
// The Android speech engine. It uses the platform SpeechRecognizer with
// EXTRA_PREFER_OFFLINE, so recognition is done by Android when it has offline
// language data installed. The recognizer's level and partial results drive
// the same fast pause endpoint as the Sherpa engine, so the command sends
// when the user pauses instead of waiting for Android's own slow endpoint.

part of 'speech_service.dart';

/// Speech recognition through Android's own offline speech recognizer.
class AndroidSpeechEngine implements SpeechEngine {
  AndroidSpeechEngine({this.languageCode = ''});

  /// Short language code such as "hi" or "en"; empty means device default.
  final String languageCode;

  static const MethodChannel _channel = MethodChannel(androidToolsChannelName);
  Completer<String> _resultCompleter = Completer<String>();
  void Function()? _onSpeechEnd;
  void Function(String)? _onPartialText;
  void Function(double level, double silenceProgress)? _onLevel;
  bool _handlerReady = false;
  bool _speechEnded = false;

  /// Fast pause endpoint fed by the recognizer's RMS levels and live words.
  SpeechEndpointDetector? _endpoint;
  Timer? _endpointWatchdog;
  DateTime? _lastInputAt;

  @override
  String get displayName => androidEngineName;

  @override
  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('isAndroidSpeechAvailable') ??
          false;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> prepare({required void Function(int) onProgress}) async {
    onProgress(100);
  }

  @override
  Future<bool> isInstalled() async => true;

  @override
  Future<void> initialize({
    List<String> hotwords = const [],
    String languageCode = '',
  }) async {
    if (_handlerReady) return;
    _channel.setMethodCallHandler(_handleNativeCall);
    _handlerReady = true;
  }

  @override
  Future<void> startListening({
    required void Function() onSpeechEnd,
    void Function(String)? onPartialText,
    void Function(double level, double silenceProgress)? onLevel,
    Duration endpointSilence = voiceEndpointSilenceDefault,
  }) async {
    await initialize();
    _resultCompleter = Completer<String>();
    _onSpeechEnd = onSpeechEnd;
    _onPartialText = onPartialText;
    _onLevel = onLevel;
    _speechEnded = false;
    _lastInputAt = DateTime.now();
    _endpointWatchdog?.cancel();
    _endpoint = SpeechEndpointDetector(
      silenceDuration: endpointSilence,
      speechThreshold: androidEndpointSpeechLevel,
      continueThreshold: androidEndpointSilenceLevel,
      noiseMultiplier: androidEndpointNoiseMultiplier,
      levelReference: androidEndpointLevelReference,
      minSpeechDuration: voiceEndpointMinSpeech,
    );
    await _channel.invokeMethod<void>('startAndroidSpeech', {
      'languageCode': languageCode,
    });
    _startEndpointWatchdog();
  }

  @override
  Future<String> stopAndTranscribe() async {
    _endpointWatchdog?.cancel();
    _endpointWatchdog = null;
    await _channel.invokeMethod<void>('stopAndroidSpeech');
    if (_resultCompleter.isCompleted) return '';
    try {
      // Stopping the recognizer answers quickly; five seconds is a generous
      // ceiling that can never leave the screen stuck in "finishing".
      return await _resultCompleter.future.timeout(const Duration(seconds: 5));
    } on Object {
      return '';
    }
  }

  @override
  Future<String> transcribeFile(String path) {
    throw UnsupportedError('Android speech cannot transcribe a saved file.');
  }

  @override
  Future<void> dispose() async {
    _endpointWatchdog?.cancel();
    _endpointWatchdog = null;
    _channel.setMethodCallHandler(null);
    _handlerReady = false;
  }

  /// Calls the controller only once per recording.
  void _notifySpeechEndOnce() {
    if (_speechEnded) return;
    _speechEnded = true;
    _onSpeechEnd?.call();
  }

  /// Sends the current meter level and pause progress to the interface.
  void _reportLevel() {
    final endpoint = _endpoint;
    final onLevel = _onLevel;
    if (endpoint == null || onLevel == null) return;
    onLevel(endpoint.displayLevel, endpoint.silenceProgress);
  }

  /// If level events stall (a backgrounded app), feeds the elapsed time as
  /// silence so a finished command still sends promptly.
  void _startEndpointWatchdog() {
    _endpointWatchdog?.cancel();
    _endpointWatchdog = Timer.periodic(voiceEndpointWatchdogInterval, (_) {
      if (_speechEnded) return;
      final lastInputAt = _lastInputAt;
      if (lastInputAt == null) return;
      final now = DateTime.now();
      if (now.difference(lastInputAt) < voiceEndpointWatchdogInterval * 2) {
        return;
      }
      if (_endpoint?.advanceSilence(now.difference(lastInputAt)) ?? false) {
        _notifySpeechEndOnce();
        return;
      }
      _reportLevel();
      _lastInputAt = now;
    });
  }

  /// Handles results sent back from the Kotlin speech recognizer.
  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onSpeechResult') {
      final arguments = call.arguments as Map<dynamic, dynamic>?;
      final text = arguments?['text'] as String? ?? '';
      if (!_resultCompleter.isCompleted) _resultCompleter.complete(text);
      return;
    }
    if (call.method == 'onSpeechEnd') {
      // Android's own endpoint, kept as a backup when our pause is longer.
      _notifySpeechEndOnce();
      return;
    }
    if (call.method == 'onSpeechRms') {
      _handleLevel(call.arguments);
      return;
    }
    if (call.method == 'onSpeechPartial') {
      final arguments = call.arguments as Map<dynamic, dynamic>?;
      final text = arguments?['text'] as String? ?? '';
      if (text.trim().isNotEmpty) {
        _endpoint?.noteTranscript();
        _onPartialText?.call(text);
        _reportLevel();
      }
      return;
    }
    if (call.method == 'onSpeechError' && !_resultCompleter.isCompleted) {
      _resultCompleter.complete('');
    }
  }

  /// Feeds one recognizer level into the endpoint, timed by wall clock.
  void _handleLevel(Object? arguments) {
    final endpoint = _endpoint;
    if (endpoint == null || _speechEnded) return;
    final level = (arguments as Map<dynamic, dynamic>?)?['level'] as num? ?? 0;
    final now = DateTime.now();
    final lastInputAt = _lastInputAt ?? now;
    var window = now.difference(lastInputAt);
    _lastInputAt = now;
    if (window <= const Duration(milliseconds: 10)) {
      window = const Duration(milliseconds: 10);
    }
    if (window > const Duration(milliseconds: 400)) {
      window = const Duration(milliseconds: 400);
    }
    if (endpoint.feedLevel(level.toDouble(), window)) {
      _reportLevel();
      _notifySpeechEndOnce();
      return;
    }
    _reportLevel();
  }
}
