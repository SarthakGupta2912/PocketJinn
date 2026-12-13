// What is this file for?
// The Sherpa offline speech engine: downloads Qwen3-ASR, captures the mic,
// uses Silero VAD to find the end of speech, then transcribes on the device.

part of 'speech_service.dart';

/// Offline multilingual recognition with the Qwen3-ASR model.
class SherpaSpeechEngine implements SpeechEngine {
  final VoiceModelStore _modelStore = VoiceModelStore();
  final PreviewModelStore _previewStore = PreviewModelStore();
  final WhisperPreviewEngine _preview = WhisperPreviewEngine();
  sherpa.OfflineRecognizer? _recognizer;
  sherpa.VoiceActivityDetector? _voiceDetector;
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _audioSubscription;
  final List<double> _recordedSamples = <double>[];
  final List<Float32List> _pendingPreview = <Float32List>[];
  int _pendingPreviewSamples = 0;
  bool _previewStarted = false;
  DateTime? _lastSpeechAt;
  bool _areBindingsLoaded = false;
  bool _speechEnded = false;
  bool _speechAccepted = false;
  String _languageCode = '';
  void Function()? _onSpeechEnd;
  void Function(double level, double silenceProgress)? _onLevel;

  /// Fast pause endpoint fed by every microphone chunk, independent of the
  /// VAD segment timing, so a finished command sends without waiting for a
  /// VAD segment that quiet speech may never produce.
  SpeechEndpointDetector? _endpoint;
  Timer? _endpointWatchdog;
  DateTime? _lastChunkAt;
  int _totalSamples = 0;
  int? _firstSpeechSample;
  int? _lastSpeechSample;

  @override
  String get displayName => sherpaEngineName;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> prepare({required void Function(int) onProgress}) async {
    try {
      await _previewStore.download(
        onProgress: (percent) => onProgress((percent * 0.1).round()),
      );
    } on Object {
      // Live words are optional; the final transcript still works.
    }
    await _modelStore.download(
      onProgress: (percent) => onProgress(10 + (percent * 0.9).round()),
    );
  }

  @override
  Future<bool> isInstalled() async =>
      await _modelStore.isInstalled() && await _previewStore.isInstalled();

  @override
  Future<void> initialize({
    List<String> hotwords = const [],
    String languageCode = '',
  }) async {
    _languageCode = languageCode;
    final previewReady = _preview.warmUp(languageCode: languageCode);
    if (_recognizer == null) {
      await _loadQwen3(hotwords);
    }
    await previewReady;
  }

  /// Loads the multilingual Qwen3 model once.
  Future<void> _loadQwen3(List<String> hotwords) async {
    final loadStarted = DateTime.now();
    if (!_areBindingsLoaded) {
      await sherpa.initBindingsAsync();
      _areBindingsLoaded = true;
    }
    final folder = await voiceModelDirectory();
    _recognizer = sherpa.OfflineRecognizer(
      sherpa.OfflineRecognizerConfig(
        model: sherpa.OfflineModelConfig(
          qwen3Asr: sherpa.OfflineQwen3AsrModelConfig(
            convFrontend: p.join(folder.path, 'conv_frontend.onnx'),
            encoder: p.join(folder.path, 'encoder.int8.onnx'),
            decoder: p.join(folder.path, 'decoder.int8.onnx'),
            tokenizer: p.join(folder.path, 'tokenizer'),
            hotwords: hotwords.join(','),
            maxNewTokens: 128,
          ),
          tokens: '',
          numThreads: 4,
          debug: false,
        ),
      ),
    );
    _voiceDetector = createVoiceDetector(folder.path);
    if (kDebugMode) {
      debugPrint(
        'Qwen3 load ms: ${DateTime.now().difference(loadStarted).inMilliseconds}',
      );
    }
  }

  @override
  Future<void> startListening({
    required void Function() onSpeechEnd,
    void Function(String)? onPartialText,
    void Function(double level, double silenceProgress)? onLevel,
    Duration endpointSilence = voiceEndpointSilenceDefault,
  }) async {
    await initialize(languageCode: _languageCode);
    _recordedSamples.clear();
    _pendingPreview.clear();
    _pendingPreviewSamples = 0;
    _previewStarted = false;
    _lastSpeechAt = null;
    _speechEnded = false;
    _speechAccepted = false;
    _totalSamples = 0;
    _firstSpeechSample = null;
    _lastSpeechSample = null;
    _lastChunkAt = null;
    _endpointWatchdog?.cancel();
    _endpoint = SpeechEndpointDetector(
      silenceDuration: endpointSilence,
      speechThreshold: voiceEndpointSpeechRms,
      continueThreshold: voiceEndpointSilenceRms,
      noiseMultiplier: voiceEndpointNoiseMultiplier,
      levelReference: voiceEndpointLevelReference,
      minSpeechDuration: voiceEndpointMinSpeech,
    );
    _onSpeechEnd = onSpeechEnd;
    _onLevel = onLevel;
    _voiceDetector?.reset();
    if (onPartialText != null) {
      // Live words are proof of speech: they reset the pause countdown too.
      await _preview.start(
        onPartialText: (text) {
          if (text.trim().isNotEmpty) _endpoint?.noteTranscript();
          onPartialText(text);
          _reportLevel();
        },
      );
    }
    _recorder ??= AudioRecorder();
    final audio = await _recorder!.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: voiceSampleRate,
        numChannels: 1,
        // Raw microphone levels, matching the wake-word capture: automatic
        // gain would boost room hiss into the endpoint's speech range and
        // make its thresholds meaningless from one device to the next.
        autoGain: false,
        echoCancel: false,
        noiseSuppress: false,
        androidConfig: AndroidRecordConfig(
          audioSource: AndroidAudioSource.mic,
          muteAudio: false,
        ),
      ),
    );
    _audioSubscription = audio.listen(
      _handleAudioChunk,
      // A failed stream ends the command with whatever was captured, instead
      // of leaving the microphone open until the maximum duration.
      onError: (Object error, StackTrace _) {
        if (kDebugMode) debugPrint('Mic stream error: $error');
        _notifySpeechEndOnce();
      },
    );
    _startEndpointWatchdog();
  }

  @override
  Future<String> stopAndTranscribe() async {
    _endpointWatchdog?.cancel();
    _endpointWatchdog = null;
    await _audioSubscription?.cancel();
    _audioSubscription = null;
    _preview.stop();
    try {
      await _recorder?.stop();
    } on Object {
      // The recorder may already be stopped; nothing else to do here.
    }
    final samples = _trimmedSamples();
    if (!_hasRealSpeech(samples)) return '';
    // Trimming the quiet around speech makes the final decode itself faster,
    // on top of ending the recording as soon as the pause is detected.
    return transcribeSamples(samples);
  }

  @override
  Future<String> transcribeFile(String path) async {
    final started = DateTime.now();
    await initialize(languageCode: _languageCode);
    final wave = sherpa.readWave(path);
    final text = await transcribeSamples(wave.samples);
    if (kDebugMode) {
      debugPrint(
        'Qwen3 decode ms: ${DateTime.now().difference(started).inMilliseconds}',
      );
    }
    return text;
  }

  @override
  Future<void> dispose() async {
    _endpointWatchdog?.cancel();
    _endpointWatchdog = null;
    await _audioSubscription?.cancel();
    _audioSubscription = null;
    await _preview.dispose();
    await _recorder?.dispose();
    _recorder = null;
    _voiceDetector?.free();
    _voiceDetector = null;
    _recognizer?.free();
    _recognizer = null;
  }

  /// Feeds one audio chunk to VAD and keeps the spoken parts.
  void _handleAudioChunk(Uint8List bytes) {
    if (_speechEnded) return;
    final samples = Float32List(bytes.length ~/ 2);
    final data = ByteData.sublistView(bytes);
    var sumSquares = 0.0;
    for (var i = 0; i < samples.length; i++) {
      final value = data.getInt16(i * 2, Endian.little) / 32768.0;
      samples[i] = value;
      sumSquares += value * value;
    }
    _lastChunkAt = DateTime.now();
    // Keep every chunk. VAD only decides when to stop; it must not decide
    // which audio is sent to the recognizer, or quiet speech is lost.
    _recordedSamples.addAll(samples);
    if (_trackSpeechWindow(samples.length, sumSquares)) {
      _reportLevel();
      _notifySpeechEndOnce();
      return;
    }
    _reportLevel();
    _voiceDetector?.acceptWaveform(samples);
    _feedPreviewWhenSpeaking(samples);
    while (_voiceDetector != null && !_voiceDetector!.isEmpty()) {
      final segment = _voiceDetector!.front();
      _voiceDetector!.pop();
      final level = _meanSquare(segment.samples);
      if (kDebugMode) {
        final seconds = segment.samples.length / voiceSampleRate;
        debugPrint(
          'VAD segment ${seconds.toStringAsFixed(2)} s level '
          '${level.toStringAsFixed(4)}',
        );
      }
      if (level < voiceMinSpeechLevel) continue;
      _speechAccepted = true;
      _notifySpeechEndOnce();
    }
  }

  /// Feeds one window to the fast endpoint and remembers where speech ran,
  /// for trimming. Returns true when the ending pause is complete.
  bool _trackSpeechWindow(int sampleCount, double sumSquares) {
    final endpoint = _endpoint;
    final window = Duration(
      microseconds: (sampleCount * 1000000 / voiceSampleRate).round(),
    );
    final startSample = _totalSamples;
    _totalSamples += sampleCount;
    if (endpoint == null || sampleCount == 0) return false;
    final rms = sqrt(sumSquares / sampleCount);
    final ended = endpoint.feedLevel(rms, window);
    if (endpoint.lastWindowWasSpeech) {
      _firstSpeechSample ??= startSample;
      _lastSpeechSample = _totalSamples;
      if (endpoint.hasHeardSpeech) _speechAccepted = true;
    }
    return ended;
  }

  /// Sends the current meter level and pause progress to the interface.
  void _reportLevel() {
    final endpoint = _endpoint;
    final onLevel = _onLevel;
    if (endpoint == null || onLevel == null) return;
    onLevel(endpoint.displayLevel, endpoint.silenceProgress);
  }

  /// While the stream is flowing the chunks drive the endpoint. If chunks
  /// stall - a backgrounded app, a hiccuping device - this feeds the elapsed
  /// time as silence, so a finished command still sends promptly.
  void _startEndpointWatchdog() {
    _endpointWatchdog?.cancel();
    _endpointWatchdog = Timer.periodic(voiceEndpointWatchdogInterval, (_) {
      if (_speechEnded) return;
      final lastChunkAt = _lastChunkAt;
      if (lastChunkAt == null) return;
      final now = DateTime.now();
      if (now.difference(lastChunkAt) < voiceEndpointWatchdogInterval * 2) {
        return;
      }
      final elapsed = now.difference(lastChunkAt);
      if (_endpoint?.advanceSilence(elapsed) ?? false) {
        _notifySpeechEndOnce();
        return;
      }
      _reportLevel();
      _lastChunkAt = now;
    });
  }

  /// The recording with the quiet before and after speech cut away, keeping
  /// a short pre-roll and tail so no word edge is lost.
  List<double> _trimmedSamples() {
    final all = _recordedSamples;
    final first = _firstSpeechSample;
    final last = _lastSpeechSample;
    if (all.isEmpty || first == null || last == null) return all;
    final preRoll = (voiceTrimPreRoll.inMilliseconds * voiceSampleRate / 1000)
        .round();
    final tail = (voiceTrimTail.inMilliseconds * voiceSampleRate / 1000)
        .round();
    var start = first - preRoll;
    if (start < 0) start = 0;
    var end = last + tail;
    if (end > all.length) end = all.length;
    if (start >= end || end - start >= all.length) return all;
    if (kDebugMode) {
      debugPrint(
        'Trimmed ${(all.length - (end - start)) / voiceSampleRate} s of silence',
      );
    }
    return all.sublist(start, end);
  }

  /// True when VAD heard real speech, or a manual stop captured a loud sound.
  bool _hasRealSpeech(Iterable<double> samples) {
    final peak = _peakOf(samples);
    if (kDebugMode) {
      debugPrint('Recording peak: ${peak.toStringAsFixed(3)}');
    }
    return _speechAccepted || peak >= voiceMinSpeechPeak;
  }

  /// Highest absolute sample value in a recording.
  double _peakOf(Iterable<double> samples) {
    var peak = 0.0;
    for (final sample in samples) {
      final value = sample.abs();
      if (value > peak) peak = value;
    }
    return peak;
  }

  /// Mean square volume of a chunk, used to tell speech from quiet noise.
  double _meanSquare(Iterable<double> samples) {
    var total = 0.0;
    var count = 0;
    for (final sample in samples) {
      total += sample * sample;
      count++;
    }
    return count > 0 ? total / count : 0;
  }

  /// Calls the controller only once per recording.
  void _notifySpeechEndOnce() {
    if (_speechEnded) return;
    _speechEnded = true;
    _onSpeechEnd?.call();
  }

  /// Sends audio to the live preview only around real speech, and keeps a
  /// short pre-roll so the first word is not lost when speech is confirmed.
  void _feedPreviewWhenSpeaking(Float32List samples) {
    final detector = _voiceDetector;
    if (detector == null) return;
    final now = DateTime.now();
    final chunkLevel = _meanSquare(samples);
    // The energy endpoint and the VAD vote together: either one hearing
    // speech starts the live preview, so quiet voices still show live words.
    final endpointHears = _endpoint?.lastWindowWasSpeech ?? false;
    final speaking =
        (detector.isDetected() || endpointHears) &&
        chunkLevel >= previewChunkMinMeanSquare;
    if (speaking) _lastSpeechAt = now;
    final lastSpeechAt = _lastSpeechAt;
    final isRecent =
        lastSpeechAt != null &&
        now.difference(lastSpeechAt).inMilliseconds <=
            (previewSpeechHoldSeconds * 1000).round();
    if (!isRecent) _previewStarted = false;
    if (_previewStarted) {
      _preview.accept(samples);
      return;
    }
    _pendingPreview.add(samples);
    _pendingPreviewSamples += samples.length;
    final maxPreroll = (previewStartSeconds * previewSampleRate).round();
    while (_pendingPreviewSamples > maxPreroll) {
      _pendingPreviewSamples -= _pendingPreview.removeAt(0).length;
    }
    if (!speaking) return;
    for (final chunk in _pendingPreview) {
      _preview.accept(chunk);
    }
    _pendingPreview.clear();
    _pendingPreviewSamples = 0;
    _previewStarted = true;
  }
}
