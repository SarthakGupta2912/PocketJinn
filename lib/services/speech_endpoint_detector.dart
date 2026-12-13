// What is this file for?
// Decides, from the live microphone level alone, that the user has finished
// speaking. It is the reference app's amplitude-and-silence idea, fed by the
// PCM stream Pocket Jinn already captures instead of polling a platform
// channel, so it costs nothing extra and keeps working in the background.

import 'dart:math' as math;

/// Watches level windows and live transcript text for one recording.
///
/// The countdown is only armed after real speech: sustained loud sound, or
/// recognised words. Room noise, clicks and breaths before that can never end
/// a command, and any new speech energy or transcript text resets the pause.
/// [feedLevel] returns true exactly once, when the pause is complete.
class SpeechEndpointDetector {
  SpeechEndpointDetector({
    required this.silenceDuration,
    required this.speechThreshold,
    required this.continueThreshold,
    required this.noiseMultiplier,
    required this.levelReference,
    this.minSpeechDuration = const Duration(milliseconds: 250),
  });

  /// Quiet that must follow speech before the command is sent.
  final Duration silenceDuration;

  /// Level at or above this counts as speech energy.
  final double speechThreshold;

  /// Level at or above this counts as speech continuing (below [speechThreshold]).
  final double continueThreshold;

  /// A window must also clear the measured room noise by this factor.
  final double noiseMultiplier;

  /// Level shown as a full microphone meter in the interface.
  final double levelReference;

  /// Speech energy needed before the pause countdown arms.
  final Duration minSpeechDuration;

  bool _hasHeardSpeech = false;
  bool _fired = false;
  bool _lastWindowWasSpeech = false;
  Duration _speechProgress = Duration.zero;
  Duration _silence = Duration.zero;
  double _noiseFloor = 0;
  bool _noiseFloorReady = false;
  double _displayLevel = 0;

  /// True once real speech has armed the automatic send.
  bool get hasHeardSpeech => _hasHeardSpeech;

  /// True once the endpoint has fired for this recording.
  bool get hasFired => _fired;

  /// True when the latest window sounded like speech, loud or continuing.
  bool get lastWindowWasSpeech => _lastWindowWasSpeech;

  /// Smoothed 0 to 1 level for the interface meter.
  double get displayLevel => _displayLevel;

  /// How much of the ending pause has passed, 0 before speech and 1 at send.
  double get silenceProgress {
    if (!_hasHeardSpeech || _fired || silenceDuration <= Duration.zero) {
      return 0;
    }
    return (_silence.inMicroseconds / silenceDuration.inMicroseconds)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  /// Speech level needed right now, including the room-noise adaptation.
  double get speechLevelNow =>
      math.max(speechThreshold, _noiseFloor * noiseMultiplier);

  /// Feeds one measured window. Returns true once, at the finished pause.
  bool feedLevel(double level, Duration window) {
    if (_fired) return false;
    if (window <= Duration.zero) return false;

    final loud = level >= speechLevelNow && level >= continueThreshold;
    final audible = level >= _continueLevelNow;
    _lastWindowWasSpeech = audible;

    // The meter follows speech at once and falls back gently between words.
    final target = (level / levelReference).clamp(0.0, 1.0).toDouble();
    _displayLevel = target > _displayLevel
        ? target
        : _displayLevel * 0.75 + target * 0.25;

    if (loud) {
      _speechProgress += window;
      _silence = Duration.zero;
      if (_speechProgress >= minSpeechDuration) _hasHeardSpeech = true;
      return false;
    }
    if (audible) {
      // Soft speech still counts half towards arming, and resets the pause.
      _speechProgress += window ~/ 2;
      _silence = Duration.zero;
      if (_speechProgress >= minSpeechDuration) _hasHeardSpeech = true;
      return false;
    }

    // A silent window: learn the room, decay the arming progress, and count
    // towards the ending pause once speech has been heard.
    _updateNoiseFloor(level);
    _speechProgress = _speechProgress - window * 2;
    if (_speechProgress < Duration.zero) {
      _speechProgress = Duration.zero;
    }
    _silence += window;
    if (_hasHeardSpeech && _silence >= silenceDuration) {
      _fired = true;
      _displayLevel = 0;
      return true;
    }
    return false;
  }

  /// Advances the pause as if [elapsed] were silent. A stalled stream (for
  /// example an app in the background) uses this so a finished command still
  /// sends instead of waiting for audio that may never arrive.
  bool advanceSilence(Duration elapsed) {
    if (_fired || elapsed <= Duration.zero) return false;
    _lastWindowWasSpeech = false;
    _displayLevel *= 0.7;
    _speechProgress = _speechProgress - elapsed * 2;
    if (_speechProgress < Duration.zero) {
      _speechProgress = Duration.zero;
    }
    if (!_hasHeardSpeech) return false;
    _silence += elapsed;
    if (_silence >= silenceDuration) {
      _fired = true;
      _displayLevel = 0;
      return true;
    }
    return false;
  }

  /// Recognised words prove speech and reset the pause, exactly like the
  /// reference app resetting its countdown on new transcript text.
  void noteTranscript() {
    if (_fired) return;
    _hasHeardSpeech = true;
    _speechProgress = minSpeechDuration;
    _silence = Duration.zero;
  }

  /// Clears every value for the next recording.
  void reset() {
    _hasHeardSpeech = false;
    _fired = false;
    _lastWindowWasSpeech = false;
    _speechProgress = Duration.zero;
    _silence = Duration.zero;
    _noiseFloor = 0;
    _noiseFloorReady = false;
    _displayLevel = 0;
  }

  /// Continuing-speech level for this room, never above the speech level.
  double get _continueLevelNow {
    final adapted = _noiseFloor * (noiseMultiplier * 0.6);
    return math.min(speechLevelNow * 0.8, math.max(continueThreshold, adapted));
  }

  /// Tracks room tone from silent windows only, so speech never raises it.
  void _updateNoiseFloor(double level) {
    if (!_noiseFloorReady) {
      _noiseFloor = level;
      _noiseFloorReady = true;
      return;
    }
    _noiseFloor += (level - _noiseFloor) * 0.2;
  }
}
