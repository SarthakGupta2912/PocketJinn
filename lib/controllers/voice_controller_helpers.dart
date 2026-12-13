// What is this file for?
// Small helpers for voice messages, wake words and safe screen updates.

part of 'voice_controller.dart';

/// Part of VoiceController for small voice helpers.
extension VoiceControllerHelpers on VoiceController {
  /// True when the top name guesses are weak or very close together.
  bool isNameMatchUncertain(List<ContactCandidate> guesses) =>
      _matcher.isUncertain(guesses);

  /// True when a named engine can run on this device.
  Future<bool> isEngineAvailable(String engineName) {
    final engine = _engines[engineName];
    if (engine == null) return Future.value(false);
    return engine.isAvailable();
  }

  /// Stops once when VAD hears the end of speech.
  void _handleSpeechEnd() {
    if (status != VoiceStatus.listening) return;
    unawaited(_finishListening());
  }

  /// Shows the live microphone level without rebuilding the screen for
  /// every audio chunk: at most ten times a second, or when the ending
  /// pause visibly advances. Real voice energy also cancels the no-speech
  /// timer, so a long sentence is never cut off just because the live-word
  /// preview is unavailable.
  void _showLevel(double newLevel, double newSilenceProgress) {
    level = newLevel.clamp(0.0, 1.0).toDouble();
    silenceProgress = newSilenceProgress.clamp(0.0, 1.0).toDouble();
    if (level > 0.15 && !_heardSpeech) {
      _heardSpeech = true;
      _noSpeechTimer?.cancel();
      _noSpeechTimer = null;
    }
    final now = DateTime.now();
    final last = _lastLevelNotifyAt;
    final progressMoved =
        (silenceProgress - _lastNotifiedSilenceProgress).abs() >= 0.1;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 100) &&
        !progressMoved) {
      return;
    }
    _lastLevelNotifyAt = now;
    _lastNotifiedSilenceProgress = silenceProgress;
    _notify();
  }

  /// Shows live words without rebuilding for the same text twice.
  void _showPartialText(String text) {
    if (text.trim().isNotEmpty) {
      _heardSpeech = true;
      _noSpeechTimer?.cancel();
      _noSpeechTimer = null;
    }
    if (text == transcript) return;
    transcript = text;
    _notify();
  }

  /// Updates the download message only when the whole percentage changes.
  void _showDownloadProgress(int percent) {
    if (percent == downloadPercent) return;
    downloadPercent = percent;
    message = '$voiceDownloadingMessage $percent%';
    _notify();
  }

  /// Drops a leading "Hey Jinn" or "Jinn" from the spoken words.
  String _removeWakeName(String text) {
    var cleaned = text.trim();
    final lowerText = cleaned.toLowerCase();
    for (final wakeName in _wakeNames) {
      if (!lowerText.startsWith(wakeName)) continue;
      cleaned = cleaned.substring(wakeName.length).trim();
      cleaned = cleaned.replaceFirst(RegExp(r'^[,.\s]+'), '');
      break;
    }
    return cleaned.trim();
  }

  /// Returns the short code from a language label such as "Hindi (hi)".
  String _languageCode(String language) {
    final match = RegExp(r'\(([a-z]+)\)').firstMatch(language);
    return match?.group(1) ?? '';
  }
}

/// Wake names that may be spoken before the real command.
const List<String> _wakeNames = ['hey jinn', 'hi jinn', 'jinn'];
