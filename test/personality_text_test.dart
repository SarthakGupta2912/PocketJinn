// What is this file for?
// Checks the personality text: short sentence limits, varied phrases and the
// Hindi reaction lines. No model or network is involved.

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_jinn/core/personality_constants.dart';
import 'package:pocket_jinn/services/tts_service.dart';

/// Matches any Devanagari character, so a Hindi line cannot be an English one.
final RegExp _devanagari = RegExp(r'[\u0900-\u097F]');

void main() {
  group('Jinn system prompt', () {
    test('limits actions to two short sentences', () {
      expect(jinnSystemPrompt, contains('2 short sentences'));
      expect(jinnSystemPrompt, contains('actions'));
    });

    test('limits answers to four short sentences', () {
      expect(jinnSystemPrompt, contains('4 short sentences'));
      expect(jinnSystemPrompt, contains('answers'));
    });

    test('keeps Jinn honest and varies the wording', () {
      expect(jinnSystemPrompt, contains('Never pretend'));
      expect(jinnSystemPrompt, contains('Vary your phrasing'));
      expect(jinnSystemPrompt, contains('light humour'));
    });

    test('every personality level adds a tone hint', () {
      for (final level in PersonalityLevel.values) {
        expect(level.promptHint, isNotEmpty);
        expect(level.label, isNotEmpty);
      }
    });
  });

  group('reaction phrase groups', () {
    test('every group has at least five variants', () {
      personalityPhrases.forEach((name, phrases) {
        expect(
          phrases.length,
          greaterThanOrEqualTo(5),
          reason: '$name needs at least five phrases.',
        );
      });
      expect(personalityPhrases.length, 6);
    });

    test('Hindi groups really contain Hindi text', () {
      const hindiGroups = <String>['ack_hi', 'success_hi', 'error_hi'];
      for (final name in hindiGroups) {
        final phrases = personalityPhrases[name]!;
        expect(phrases.length, greaterThanOrEqualTo(5));
        for (final phrase in phrases) {
          expect(
            _devanagari.hasMatch(phrase),
            isTrue,
            reason: '$name phrase "$phrase" is not in Hindi.',
          );
        }
      }
    });

    test('English groups contain English words', () {
      const englishGroups = <String>['ack_en', 'success_en', 'error_en'];
      for (final name in englishGroups) {
        final phrases = personalityPhrases[name]!;
        expect(phrases.length, greaterThanOrEqualTo(5));
        for (final phrase in phrases) {
          expect(_devanagari.hasMatch(phrase), isFalse);
        }
      }
    });
  });

  group('phrase picking', () {
    test('never repeats the last phrase', () {
      for (final entry in personalityPhrases.entries) {
        final phrases = entry.value;
        final last = phrases.first;
        final picked = pickDifferentPhrase(phrases, lastPhrase: last);
        expect(picked, isNot(last), reason: '${entry.key} repeated a phrase.');
      }
    });

    test('rotates instead of always returning the first phrase', () {
      final phrases = acknowledgementEnglish;
      final picked = <String>[];
      for (var offset = 0; offset < phrases.length; offset++) {
        picked.add(pickDifferentPhrase(phrases, startIndex: offset));
      }
      expect(picked.toSet().length, greaterThan(1));
    });

    test('the remembered chooser avoids a repeat every time', () {
      final chooser = PhraseChooser();
      final phrases = successHindi;
      var previous = '';
      for (var index = 0; index < 12; index++) {
        final picked = chooser.next('success_hi', phrases);
        expect(picked, isNot(previous));
        previous = picked;
      }
    });

    test('a single available phrase is still returned safely', () {
      expect(pickDifferentPhrase(const <String>['Only one']), 'Only one');
      expect(pickDifferentPhrase(const <String>[]), '');
    });
  });

  group('voice test lines', () {
    test('has ten sample sentences', () {
      expect(voiceTestSentences.length, 10);
      expect(
        voiceTestSentences.every((line) => line.trim().isNotEmpty),
        isTrue,
      );
    });

    test('covers English, Hindi and Hinglish', () {
      expect(
        voiceTestSentences.any((line) => _devanagari.hasMatch(line)),
        isTrue,
        reason: 'At least one line should be in Hindi.',
      );
      expect(
        voiceTestSentences.any(
          (line) => line.toLowerCase().contains('kya tum'),
        ),
        isTrue,
        reason: 'At least one line should be casual Hinglish.',
      );
    });

    test('sentence splitting works for both scripts', () {
      final parts = TtsService.splitIntoSentences(
        'Hello there. क्या समय हुआ है? One more!',
      );
      expect(parts.length, 3);
      expect(parts.first, 'Hello there.');
    });
  });
}
