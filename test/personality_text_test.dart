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
      expect(jinnSystemPrompt, contains('answer in 4'));
    });

    test('keeps Jinn honest and varies the wording', () {
      expect(jinnSystemPrompt, contains('Never pretend'));
      expect(jinnSystemPrompt, contains('Vary your phrasing'));
    });

    test('stays short enough for the 1024 token window', () {
      expect(jinnSystemPrompt.length, lessThan(400));
    });

    test('asks for a positive, unique voice', () {
      expect(jinnSystemPrompt, contains('Use a tool when one'));
      expect(jinnSystemPrompt, contains('Never refuse help'));
      expect(jinnSystemPrompt, contains('quietly witty'));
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

  group('positive replies', () {
    test('help, greetings, thanks and identity answer locally', () {
      expect(conversationalReply('help'), jinnHelpReply);
      expect(conversationalReply('what can you do?'), jinnHelpReply);
      expect(conversationalReply('hello'), jinnGreetingReply);
      expect(conversationalReply('thank you'), jinnThanksReply);
      expect(conversationalReply('who are you'), jinnIdentityReply);
    });

    test('normal commands are left for the model', () {
      expect(conversationalReply('what time is it'), isNull);
      expect(conversationalReply('set an alarm for 7 am'), isNull);
      expect(conversationalReply('hey jinn, what time is it'), isNull);
      expect(conversationalReply('thanks, open maps'), isNull);
    });

    test('a bare greeting with the wake name still answers', () {
      expect(conversationalReply('hey jinn'), jinnGreetingReply);
      expect(conversationalReply('thank you jinn'), jinnThanksReply);
    });

    test('Hinglish help and identity get a positive reply', () {
      expect(conversationalReply('aap kya kar sakte ho'), jinnHelpReply);
      expect(conversationalReply('tum kya kar sakte ho'), jinnHelpReply);
      expect(conversationalReply('aap kaun ho'), jinnIdentityReply);
    });

    test('a refusal becomes the positive fallback', () {
      expect(positiveReply('I am sorry, I cannot do that.'), jinnFallbackReply);
      expect(positiveReply('I do not have access.'), jinnFallbackReply);
    });

    test('a useful answer is unchanged', () {
      expect(
        positiveReply('The battery is 76 percent.'),
        'The battery is 76 percent.',
      );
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
