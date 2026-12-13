// What is this file for?
// Turns Jinn's replies into spoken audio. It uses one small engine interface,
// with a sherpa-onnx offline engine first and an Android TextToSpeech method
// channel as the last fallback.

// VERIFIED API NOTE (sherpa_onnx 2.0.3, read from the installed package):
// There is NO `PiperTts` class in this Dart package. The TTS API is:
//   sherpa.initBindingsAsync()
//   sherpa.OfflineTts(sherpa.OfflineTtsConfig(model: sherpa.OfflineTtsModelConfig(...)))
//   OfflineTts.generate({text, sid, speed}) -> GeneratedAudio(samples, sampleRate)
//   OfflineTts.generateWithCallback({text, sid, speed, callback}) -> GeneratedAudio
//   OfflineTts.generateWithConfig({text, config, onProgress})
//   OfflineTts.free(), .sampleRate, .numSpeakers, .lang
//   sherpa.writeWave({filename, samples, sampleRate})
// Model families available in OfflineTtsModelConfig: vits, matcha, kokoro,
// kitten, zipvoice, pocket, supertonic. Kokoro uses
// OfflineTtsKokoroModelConfig(model, voices, tokens, lexicon, lang, ...).
// Hindi Piper voices use the VITS family:
// OfflineTtsVitsModelConfig(model, lexicon, tokens, noiseScale, ...).
// Official Kokoro models are Chinese+English only, so Hindi uses VITS/Piper.
// The offline engine is therefore AVAILABLE in this package version. What is
// NOT provided by Flutter is audio playback: generated samples must be written
// to a WAV file and played by a small native handler (`playTtsWav`). Until that
// handler exists, `speak()` returns false and TtsService falls back to Android
// TextToSpeech through the same method channel.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../core/personality_constants.dart';

/// Method channel for the native TTS handlers (to be added in MainActivity).
/// Calls are wrapped in try/catch, so a missing handler never crashes the app.
const String ttsChannelName = 'com.Sarthak.pocket_jinn/tts';

/// Folder in app-private storage. It is outside git and survives restarts.
const String ttsFolderName = 'pocket_jinn_tts';

/// Name of the small JSON file that remembers voice and speed.
const String ttsSettingsFileName = 'voice_settings.json';

/// Name of the temporary WAV written for the offline engine.
const String ttsOutputFileName = 'jinn_speech.wav';

/// The three voice choices shown in Settings.
enum TtsVoice { kokoroEnglish, piperHindi, android }

/// Short label for each voice choice.
String ttsVoiceLabel(TtsVoice voice) => switch (voice) {
  TtsVoice.kokoroEnglish => 'Kokoro English (offline)',
  TtsVoice.piperHindi => 'Piper Hindi (offline)',
  TtsVoice.android => 'Android text to speech',
};

/// Language hint sent to the voice engine.
enum TtsLanguage { auto, english, hindi }

/// Short label for each language choice.
String ttsLanguageLabel(TtsLanguage language) => switch (language) {
  TtsLanguage.auto => 'Auto',
  TtsLanguage.english => 'English',
  TtsLanguage.hindi => 'Hindi',
};

/// Language code understood by Android TextToSpeech.
String ttsLanguageCode(TtsLanguage language) => switch (language) {
  TtsLanguage.auto => '',
  TtsLanguage.english => 'en',
  TtsLanguage.hindi => 'hi',
};

/// The small set of saved voice settings.
class TtsSettings {
  const TtsSettings({
    this.voice = TtsVoice.kokoroEnglish,
    this.speed = 1.0,
    this.language = TtsLanguage.auto,
    this.personality = PersonalityLevel.friendly,
  });

  final TtsVoice voice;
  final double speed;
  final TtsLanguage language;
  final PersonalityLevel personality;

  /// Returns a copy with only the given fields changed.
  TtsSettings copyWith({
    TtsVoice? voice,
    double? speed,
    TtsLanguage? language,
    PersonalityLevel? personality,
  }) {
    return TtsSettings(
      voice: voice ?? this.voice,
      speed: speed ?? this.speed,
      language: language ?? this.language,
      personality: personality ?? this.personality,
    );
  }

  /// Converts the settings to plain JSON for the settings file.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'voice': voice.name,
    'speed': speed,
    'language': language.name,
    'personality': personality.name,
  };

  /// Reads settings written by [toJson], ignoring unknown names.
  factory TtsSettings.fromJson(Map<String, dynamic> json) {
    return TtsSettings(
      voice: TtsVoice.values.firstWhere(
        (value) => value.name == json['voice'],
        orElse: () => TtsVoice.kokoroEnglish,
      ),
      speed: (json['speed'] as num?)?.toDouble() ?? 1.0,
      language: TtsLanguage.values.firstWhere(
        (value) => value.name == json['language'],
        orElse: () => TtsLanguage.auto,
      ),
      personality: PersonalityLevel.values.firstWhere(
        (value) => value.name == json['personality'],
        orElse: () => PersonalityLevel.friendly,
      ),
    );
  }
}

/// Returns the app-private folder that holds TTS models and the settings file.
Future<Directory> ttsModelDirectory() async {
  final supportFolder = await getApplicationSupportDirectory();
  final folder = Directory(p.join(supportFolder.path, ttsFolderName));
  await folder.create(recursive: true);
  return folder;
}

/// Ten short sample lines for the Voice test button. Keep this a top-level
/// constant so a debug broadcast can reuse the exact same list.
const List<String> voiceTestSentences = <String>[
  'Hello Pocket Jinn, are you there?',
  'What time is it right now?',
  'Please call Sarthak.',
  'The weather is lovely today.',
  'Thanks Jinn, that was quick.',
  'नमस्ते पॉकेट जिन, क्या आप सुन रहे हैं?',
  'अभी क्या समय हो रहा है?',
  'कृपया मेरी बैटरी लेवल बताइए।',
  'Kya tum mere liye alarm set kar sakte ho?',
  'Batao, aaj ka din kaise hai?',
];

/// The small contract every speech output engine follows.
abstract class TtsEngine {
  /// Name shown in Settings.
  String get displayName;

  /// True when this engine can run on this device.
  Future<bool> isAvailable();

  /// Downloads or checks the model, reporting progress from 0 to 100.
  Future<void> prepare({required void Function(int) onProgress});

  /// True when all model files are already on the device.
  Future<bool> isInstalled();

  /// Loads the model once. Safe to call more than once.
  Future<void> initialize();

  /// Prepares the next sentence early while the current one is speaking.
  /// The default is a no-op for engines that need no preparation.
  Future<void> prepareSentence(
    String text, {
    double speed = 1.0,
    String languageCode = '',
  }) async {}

  /// Speaks one sentence. Returns false when the engine cannot play it.
  Future<bool> speak(
    String text, {
    double speed = 1.0,
    String languageCode = '',
  });

  /// Stops any speech in progress.
  Future<void> stop();

  /// Level from 0 to 1 for the pulsing orb; 0 when unavailable.
  double get currentLevel => 0;

  /// Releases native resources.
  void dispose();
}

/// Android TextToSpeech through a tiny method channel.
///
/// The native side needs: `isTtsAvailable`, `speakTts`, `stopTts`.
/// A missing handler simply returns false, so the app keeps working.
class AndroidTtsEngine implements TtsEngine {
  static const MethodChannel _channel = MethodChannel(ttsChannelName);

  @override
  String get displayName => 'Android text to speech';

  @override
  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('isTtsAvailable') ?? false;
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
  Future<void> initialize() async {}

  @override
  Future<void> prepareSentence(
    String text, {
    double speed = 1.0,
    String languageCode = '',
  }) async {}

  @override
  Future<bool> speak(
    String text, {
    double speed = 1.0,
    String languageCode = '',
  }) async {
    try {
      final played = await _channel.invokeMethod<bool>(
        'speakTts',
        <String, Object>{
          'text': text,
          'speed': speed,
          'languageCode': languageCode,
        },
      );
      return played ?? false;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stopTts');
    } on Object {
      // No native handler yet, nothing to stop.
    }
  }

  @override
  double get currentLevel => 0;

  @override
  void dispose() {}
}

/// Offline TTS using the verified sherpa_onnx 2.0.3 [sherpa.OfflineTts] API.
///
/// Model files live in app-private storage. Model URLs are NOT hard-coded:
/// only place verified files there, or pass URLs with [modelUrls]. File names
/// match the usual sherpa-onnx release layout and can be changed here once a
/// release has been checked on the device.
class SherpaTtsEngine implements TtsEngine {
  SherpaTtsEngine({
    required this.voice,
    this.modelUrls = const <String, String>{},
    this.speakerId = 0,
  });

  static const MethodChannel _channel = MethodChannel(ttsChannelName);

  final TtsVoice voice;

  /// Map of file name to download URL. Empty means "files are copied manually".
  final Map<String, String> modelUrls;

  /// Speaker / voice id passed to OfflineTts.generate.
  final int speakerId;

  sherpa.OfflineTts? _tts;
  bool _bindingsReady = false;
  double _level = 0;
  String? _preparedText;
  sherpa.GeneratedAudio? _preparedAudio;

  /// Expected file names, chosen from the documented release layouts.
  List<String> get fileNames => switch (voice) {
    TtsVoice.kokoroEnglish => const <String>[
      'model.onnx',
      'voices.bin',
      'tokens.txt',
      'lexicon.txt',
    ],
    TtsVoice.piperHindi => const <String>[
      'model.onnx',
      'tokens.txt',
      'lexicon.txt',
    ],
    TtsVoice.android => const <String>[],
  };

  @override
  String get displayName => ttsVoiceLabel(voice);

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> isInstalled() async {
    final folder = await ttsModelDirectory();
    for (final name in fileNames) {
      final file = File(p.join(folder.path, name));
      if (!await file.exists()) return false;
      if (await file.length() == 0) return false;
    }
    return true;
  }

  @override
  Future<void> prepare({required void Function(int) onProgress}) async {
    if (await isInstalled()) {
      onProgress(100);
      return;
    }
    if (modelUrls.isEmpty) {
      final folder = await ttsModelDirectory();
      throw StateError(
        'No offline TTS files in ${folder.path}. '
        'Copy the verified ${voice.name} files there, or pass modelUrls.',
      );
    }
    await downloadModelFiles(modelUrls, onProgress: onProgress);
  }

  /// Downloads missing model files with dart:io HttpClient and reports overall
  /// progress. Each file is written to a .part file first, then renamed.
  Future<void> downloadModelFiles(
    Map<String, String> urls, {
    required void Function(int) onProgress,
  }) async {
    final folder = await ttsModelDirectory();
    final names = fileNames;
    final client = HttpClient();
    try {
      for (var index = 0; index < names.length; index++) {
        final name = names[index];
        final url = urls[name];
        if (url == null || url.isEmpty) {
          throw StateError('No verified URL for the TTS file "$name".');
        }
        final target = File(p.join(folder.path, name));
        if (await target.exists() && await target.length() > 0) {
          onProgress(((index + 1) * 100) ~/ names.length);
          continue;
        }
        final partial = File('${target.path}.part');
        if (await partial.exists()) await partial.delete();

        final request = await client.getUrl(Uri.parse(url));
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          await partial.delete();
          throw HttpException(
            'TTS download failed with ${response.statusCode} for "$name".',
          );
        }
        final total = response.contentLength;
        var received = 0;
        final sink = partial.openWrite();
        try {
          await for (final chunk in response) {
            sink.add(chunk);
            received += chunk.length;
            final fraction = total > 0 ? received / total : 0.0;
            onProgress(((index + fraction) * 100 / names.length).round());
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        await partial.rename(target.path);
      }
    } finally {
      client.close(force: true);
    }
    onProgress(100);
  }

  @override
  Future<void> initialize() async {
    if (_tts != null) return;
    if (!_bindingsReady) {
      await sherpa.initBindingsAsync();
      _bindingsReady = true;
    }
    final folder = await ttsModelDirectory();
    final model = p.join(folder.path, 'model.onnx');

    final sherpa.OfflineTtsModelConfig modelConfig;
    if (voice == TtsVoice.kokoroEnglish) {
      // Kokoro is Chinese+English only in the official model list.
      modelConfig = sherpa.OfflineTtsModelConfig(
        kokoro: sherpa.OfflineTtsKokoroModelConfig(
          model: model,
          voices: p.join(folder.path, 'voices.bin'),
          tokens: p.join(folder.path, 'tokens.txt'),
          lexicon: p.join(folder.path, 'lexicon.txt'),
          lang: 'en',
        ),
        numThreads: 2,
        debug: false,
      );
    } else {
      // Hindi Piper / VITS voice, for example a hi_IN model.
      modelConfig = sherpa.OfflineTtsModelConfig(
        vits: sherpa.OfflineTtsVitsModelConfig(
          model: model,
          lexicon: p.join(folder.path, 'lexicon.txt'),
          tokens: p.join(folder.path, 'tokens.txt'),
        ),
        numThreads: 2,
        debug: false,
      );
    }
    _tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(model: modelConfig));
  }

  @override
  Future<void> prepareSentence(
    String text, {
    double speed = 1.0,
    String languageCode = '',
  }) async {
    if (_tts == null) return;
    try {
      _preparedText = text;
      _preparedAudio = _tts!.generate(text: text, sid: speakerId, speed: speed);
    } on Object {
      _preparedText = null;
      _preparedAudio = null;
    }
  }

  @override
  Future<bool> speak(
    String text, {
    double speed = 1.0,
    String languageCode = '',
  }) async {
    if (text.trim().isEmpty) return true;
    try {
      await initialize();
      final sherpa.GeneratedAudio audio;
      if (_preparedText == text && _preparedAudio != null) {
        audio = _preparedAudio!;
        _preparedAudio = null;
        _preparedText = null;
      } else {
        audio = _tts!.generateWithCallback(
          text: text,
          sid: speakerId,
          speed: speed,
          callback: (Float32List samples) {
            _updateLevel(samples);
            return 0;
          },
        );
      }
      final folder = await ttsModelDirectory();
      final wavPath = p.join(folder.path, ttsOutputFileName);
      final written = sherpa.writeWave(
        filename: wavPath,
        samples: audio.samples,
        sampleRate: audio.sampleRate,
      );
      if (!written) return false;
      final played = await _channel.invokeMethod<bool>(
        'playTtsWav',
        <String, Object>{'path': wavPath, 'speed': speed},
      );
      return played ?? false;
    } on Object {
      // Missing native playback handler -> let TtsService use Android TTS.
      _level = 0;
      return false;
    }
    // TtsService hides the level once playback ends, so keep it here while
    // the WAV is playing.
  }

  /// Coarse volume estimate from a chunk of generated samples, 0..1.
  void _updateLevel(Float32List samples) {
    if (samples.isEmpty) return;
    var sum = 0.0;
    var count = 0;
    for (var i = 0; i < samples.length; i += 16) {
      final value = samples[i];
      sum += value * value;
      count++;
    }
    if (count == 0) return;
    final rms = mathSqrt(sum / count);
    final level = (rms * 4).clamp(0.0, 1.0).toDouble();
    if (level > _level) _level = level;
  }

  @override
  Future<void> stop() async {
    _level = 0;
    _preparedAudio = null;
    _preparedText = null;
    try {
      await _channel.invokeMethod<void>('stopTts');
    } on Object {
      // No native handler yet.
    }
  }

  @override
  double get currentLevel => _level;

  @override
  void dispose() {
    _tts?.free();
    _tts = null;
    _bindingsReady = false;
  }
}

/// Tiny square-root helper so the level code stays easy to read.
double mathSqrt(double value) => value <= 0 ? 0 : math.sqrt(value);

/// The facade used by screens: sentence queue, fallback, level and settings.
class TtsService {
  TtsService({TtsSettings? settings})
    : _settings = settings ?? const TtsSettings() {
    _engines = <TtsVoice, TtsEngine>{
      TtsVoice.kokoroEnglish: SherpaTtsEngine(voice: TtsVoice.kokoroEnglish),
      TtsVoice.piperHindi: SherpaTtsEngine(voice: TtsVoice.piperHindi),
      TtsVoice.android: AndroidTtsEngine(),
    };
    _activeEngine = _engines[_settings.voice]!;
  }

  final TtsSettingsFile _settingsFileHelper = const TtsSettingsFile();
  late final Map<TtsVoice, TtsEngine> _engines;
  late TtsEngine _activeEngine;
  TtsSettings _settings;
  final List<String> _queue = <String>[];
  bool _speaking = false;
  int _token = 0;

  /// Current saved settings.
  TtsSettings get settings => _settings;

  /// Name of the engine actually being used right now.
  String get activeEngineName => _activeEngine.displayName;

  /// True while a sentence is being spoken.
  bool get isSpeaking => _speaking;

  /// Volume level from 0 to 1 for the orb; 0 when the engine gives none.
  double get currentLevel {
    if (!_speaking) return 0;
    return _activeEngine.currentLevel.clamp(0.0, 1.0).toDouble();
  }

  /// Changes the voice and saves the choice.
  void setVoice(TtsVoice voice) {
    _settings = _settings.copyWith(voice: voice);
    _activeEngine = _engines[voice]!;
    _saveSettings();
  }

  /// Changes the speed (0.5 to 2.0) and saves it.
  void setSpeed(double speed) {
    final safe = speed < 0.5
        ? 0.5
        : speed > 2.0
        ? 2.0
        : speed;
    _settings = _settings.copyWith(speed: safe);
    _saveSettings();
  }

  /// Changes the language hint and saves it.
  void setLanguage(TtsLanguage language) {
    _settings = _settings.copyWith(language: language);
    _saveSettings();
  }

  /// Changes the personality level and saves it.
  void setPersonality(PersonalityLevel personality) {
    _settings = _settings.copyWith(personality: personality);
    _saveSettings();
  }

  /// Reads saved settings from the app support folder, if any.
  Future<void> loadSettings() async {
    try {
      final json = await _settingsFileHelper.read();
      if (json == null) return;
      _settings = TtsSettings.fromJson(json);
      _activeEngine = _engines[_settings.voice]!;
    } on Object {
      // Keep the in-memory defaults if the file is missing or damaged.
    }
  }

  /// Writes the current settings. Errors are ignored on purpose.
  void _saveSettings() {
    _settingsFileHelper.write(_settings.toJson());
  }

  /// Prepares the chosen engine. Falls back to Android TTS on any error.
  /// Returns true when the chosen offline engine is ready.
  Future<bool> prepare({required void Function(int) onProgress}) async {
    final selected = _engines[_settings.voice]!;
    _activeEngine = selected;
    try {
      // On Android this also starts the native TextToSpeech engine early, so
      // the first spoken reply does not arrive before the engine is ready.
      await selected.isAvailable();
      await selected.prepare(onProgress: onProgress);
      await selected.initialize();
      return true;
    } on Object {
      _activeEngine = _engines[TtsVoice.android]!;
      await _activeEngine.isAvailable();
      await _activeEngine.prepare(onProgress: onProgress);
      return false;
    }
  }

  /// True when the chosen engine has all its files already.
  Future<bool> isInstalled() => _engines[_settings.voice]!.isInstalled();

  /// Splits text into short sentences for the speech queue.
  ///
  /// Handles English punctuation and the Hindi danda, plus plain newlines.
  static List<String> splitIntoSentences(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return <String>[];
    return trimmed
        .split(RegExp(r'(?<=[.!?।])\s+|\n+'))
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
  }

  /// Speaks a whole reply. Sentences are queued and played one at a time.
  Future<void> speak(String text) async {
    final sentences = splitIntoSentences(text);
    if (sentences.isEmpty) return;
    _queue.addAll(sentences);
    await _pump();
  }

  /// Clears the queue and stops the current sentence.
  Future<void> stop() async {
    _token++;
    _queue.clear();
    _speaking = false;
    try {
      await _activeEngine.stop();
    } on Object {
      // Ignore stop errors.
    }
  }

  /// Plays queued sentences. The next sentence is prepared while this one
  /// is playing, so short replies feel quicker.
  Future<void> _pump() async {
    if (_speaking) return;
    _speaking = true;
    final token = ++_token;
    try {
      while (_queue.isNotEmpty && token == _token) {
        final sentence = _queue.removeAt(0);
        final next = _queue.isEmpty ? null : _queue.first;
        final preparing = next == null ? null : _prepareAhead(next);
        await _speakOne(sentence);
        if (preparing != null) await preparing;
      }
    } finally {
      if (token == _token) _speaking = false;
    }
  }

  /// Starts preparing the following sentence without blocking playback.
  Future<void> _prepareAhead(String sentence) async {
    try {
      await _activeEngine.prepareSentence(
        sentence,
        speed: _settings.speed,
        languageCode: ttsLanguageCode(_settings.language),
      );
    } on Object {
      // Preparation is optional; speak() will generate on demand.
    }
  }

  /// Speaks one sentence, switching to Android TTS if the engine fails.
  Future<void> _speakOne(String sentence) async {
    final primary = _activeEngine;
    final token = _token;
    var played = false;
    try {
      played = await primary.speak(
        sentence,
        speed: _settings.speed,
        languageCode: ttsLanguageCode(_settings.language),
      );
    } on Object {
      played = false;
    }
    // A stop while this sentence was playing also releases its call (as a
    // failure); never fall through and speak it again with the fallback.
    if (token != _token) return;
    if (played || primary == _engines[TtsVoice.android]) return;

    final fallback = _engines[TtsVoice.android]!;
    _activeEngine = fallback;
    try {
      await fallback.speak(
        sentence,
        speed: _settings.speed,
        languageCode: ttsLanguageCode(_settings.language),
      );
    } on Object {
      // Nothing else to try.
    }
  }

  /// Releases all engines.
  void dispose() {
    stop();
    for (final engine in _engines.values) {
      engine.dispose();
    }
  }
}

/// Reads and writes the tiny voice settings JSON file.
class TtsSettingsFile {
  const TtsSettingsFile();

  Future<File> _file() async {
    final folder = await ttsModelDirectory();
    return File(p.join(folder.path, ttsSettingsFileName));
  }

  Future<Map<String, dynamic>?> read() async {
    final file = await _file();
    if (!await file.exists()) return null;
    final decoded = jsonDecode(await file.readAsString());
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  Future<void> write(Map<String, dynamic> json) async {
    try {
      final file = await _file();
      await file.writeAsString(jsonEncode(json));
    } on Object {
      // Settings are a convenience; never fail a UI action because of them.
    }
  }
}
