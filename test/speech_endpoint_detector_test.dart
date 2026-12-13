// What is this file for?
// Checks the fast pause endpoint: it must send promptly after real speech,
// and must never send on room noise, clicks, or pauses inside a sentence.

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_jinn/core/voice_constants.dart';
import 'package:pocket_jinn/services/speech_endpoint_detector.dart';

void main() {
  const window = Duration(milliseconds: 100);

  SpeechEndpointDetector detector({
    Duration silence = const Duration(seconds: 1),
  }) {
    return SpeechEndpointDetector(
      silenceDuration: silence,
      speechThreshold: voiceEndpointSpeechRms,
      continueThreshold: voiceEndpointSilenceRms,
      noiseMultiplier: voiceEndpointNoiseMultiplier,
      levelReference: voiceEndpointLevelReference,
      minSpeechDuration: voiceEndpointMinSpeech,
    );
  }

  bool feed(SpeechEndpointDetector d, double level, int times) {
    var fired = false;
    for (var i = 0; i < times; i++) {
      fired = d.feedLevel(level, window) || fired;
    }
    return fired;
  }

  test('silence alone never arms or fires', () {
    final d = detector();
    expect(feed(d, 0.002, 50), isFalse);
    expect(d.hasHeardSpeech, isFalse);
    expect(d.silenceProgress, 0);
  });

  test('sends after the pause that follows speech, exactly once', () {
    final d = detector();
    expect(feed(d, 0.08, 5), isFalse); // 500 ms of speech arms it.
    expect(d.hasHeardSpeech, isTrue);
    expect(feed(d, 0.002, 9), isFalse); // 900 ms of quiet is not enough.
    expect(d.silenceProgress, closeTo(0.9, 0.01));
    expect(feed(d, 0.002, 1), isTrue); // 1000 ms sends.
    expect(feed(d, 0.002, 5), isFalse); // and never twice.
  });

  test('a pause inside a sentence resets the countdown', () {
    final d = detector();
    feed(d, 0.08, 5);
    feed(d, 0.002, 6); // Thinking pause.
    expect(feed(d, 0.08, 3), isFalse); // Speaking again.
    expect(feed(d, 0.002, 9), isFalse);
    expect(feed(d, 0.002, 1), isTrue);
  });

  test('soft continuing speech holds the pause open', () {
    final d = detector();
    feed(d, 0.08, 5);
    // Above the continue level but below the loud level, for two seconds.
    expect(feed(d, 0.012, 20), isFalse);
    expect(d.silenceProgress, 0);
  });

  test('live words arm the endpoint and reset the pause', () {
    final d = detector();
    feed(d, 0.08, 1); // One loud window alone would not arm it.
    d.noteTranscript();
    expect(d.hasHeardSpeech, isTrue);
    expect(feed(d, 0.002, 9), isFalse);
    d.noteTranscript(); // New words arrive before the pause completes.
    expect(feed(d, 0.002, 9), isFalse);
    expect(feed(d, 0.002, 1), isTrue);
  });

  test('a short click never sends a command', () {
    final d = detector();
    feed(d, 0.09, 1); // 100 ms click, below the minimum speech.
    expect(feed(d, 0.002, 30), isFalse);
    expect(d.hasHeardSpeech, isFalse);
  });

  test('room noise raises the bar for what counts as speech', () {
    final d = detector();
    feed(d, 0.0075, 20); // A noisy room settles the noise floor near 0.0075.
    // 0.012 is under three times that room, so it cannot arm the endpoint.
    expect(feed(d, 0.012, 5), isFalse);
    expect(d.hasHeardSpeech, isFalse);
    feed(d, 0.09, 5); // A real voice still arms it.
    expect(d.hasHeardSpeech, isTrue);
    expect(feed(d, 0.0075, 10), isTrue);
  });

  test('a stalled stream still sends after the pause', () {
    final d = detector();
    feed(d, 0.08, 5);
    expect(d.advanceSilence(const Duration(milliseconds: 900)), isFalse);
    expect(d.advanceSilence(const Duration(milliseconds: 100)), isTrue);
    expect(d.advanceSilence(const Duration(seconds: 1)), isFalse);
  });

  test('nothing sends before speech, even when advancing silence', () {
    final d = detector();
    expect(d.advanceSilence(const Duration(seconds: 5)), isFalse);
  });

  test('reset clears the recording state', () {
    final d = detector();
    feed(d, 0.08, 5);
    d.reset();
    expect(d.hasHeardSpeech, isFalse);
    expect(d.hasFired, isFalse);
    expect(feed(d, 0.002, 20), isFalse);
  });

  test('the relaxed pause waits longer than the fast pause', () {
    final fast = detector(silence: const Duration(milliseconds: 700));
    final relaxed = detector(silence: const Duration(milliseconds: 1600));
    feed(fast, 0.08, 5);
    feed(relaxed, 0.08, 5);
    expect(feed(fast, 0.002, 7), isTrue);
    expect(feed(relaxed, 0.002, 7), isFalse);
    expect(feed(relaxed, 0.002, 9), isTrue);
  });
}
