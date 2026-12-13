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

  group('friendly small talk', () {
    test('"how are you" answers warmly and asks back', () {
      for (final question in [
        'how are you',
        'How are you doing today?',
        "how's it going",
        'how is it going',
        'whats up',
        "what's up",
        'tum kaise ho',
        'aap kaise ho',
        'hey jinn, how are you',
        'how are you jinn',
      ]) {
        expect(
          conversationalReply(question),
          isIn(jinnHowAreYouReplies),
          reason: question,
        );
      }
    });

    test('how-are-you replies rotate instead of repeating', () {
      final first = conversationalReply('how are you', variant: 0);
      final second = conversationalReply('how are you', variant: 1);
      final wrapped = conversationalReply(
        'how are you',
        variant: jinnHowAreYouReplies.length,
      );
      expect(second, isNot(first));
      expect(wrapped, first);
    });

    test('answering "I am fine" keeps the chat going', () {
      expect(conversationalReply('I am fine'), jinnUserFineReply);
      expect(conversationalReply("i'm good, thanks"), jinnUserFineReply);
    });

    test('joke requests tell jokes and rotate', () {
      for (final ask in [
        'tell me a joke',
        'Tell me a joke.',
        'ek joke sunao',
        'any joke',
        'make me laugh',
      ]) {
        expect(conversationalReply(ask), isIn(jinnJokes), reason: ask);
      }
      final first = conversationalReply('another joke', variant: 0);
      final second = conversationalReply('another joke', variant: 1);
      expect(second, isNot(first));
    });

    test('every joke is a short spoken sentence', () {
      for (final joke in jinnJokes) {
        expect(joke.trim(), isNotEmpty);
        expect(joke.length, lessThan(120), reason: joke);
      }
    });

    test('goodnight, goodbye and playful questions answer locally', () {
      expect(conversationalReply('good night'), jinnGoodNightReply);
      expect(conversationalReply('bye jinn'), jinnGoodbyeReply);
      expect(conversationalReply('i love you'), jinnLoveReply);
      expect(conversationalReply('will you marry me'), jinnMarryReply);
      expect(conversationalReply('how old are you'), jinnAgeReply);
      expect(conversationalReply('who made you'), jinnMakerReply);
      expect(
        conversationalReply('what is your favourite colour'),
        jinnFavouriteColourReply,
      );
      expect(
        conversationalReply('what is your favorite food'),
        jinnFavouriteFoodReply,
      );
      expect(conversationalReply('are you human'), jinnHumanReply);
      expect(conversationalReply('sing a song'), jinnSingReply);
      expect(
        conversationalReply('what is the meaning of life'),
        jinnMeaningOfLifeReply,
      );
    });

    test('real commands are not swallowed by small talk', () {
      expect(conversationalReply('how are you going to open maps'), isNull);
      expect(conversationalReply('what time is it'), isNull);
      expect(conversationalReply('set an alarm for 7'), isNull);
      expect(conversationalReply('good morning, what is the time'), isNull);
    });

    test('the model prompt asks for warm brief chat', () {
      expect(jinnSystemPrompt, contains('Chat warmly'));
    });

    test('goodbye and stop words end an open conversation', () {
      for (final stop in [
        'bye',
        'goodbye',
        'good bye',
        'bye bye',
        'bye jinn',
        'jinn bye',
        'thanks bye',
        'thanks, bye jinn',
        'okay bye',
        'see you',
        'see you later',
        'good night',
        'stop',
        'stop listening',
        "that's all",
        'thats all',
        'that is it',
        'never mind',
        'nevermind',
        'end the conversation',
        'quit',
      ]) {
        expect(isStopConversationCommand(stop), isTrue, reason: stop);
      }
    });

    test('longer commands containing stop words do not end anything', () {
      for (final keepGoing in [
        'bye, what time is it',
        'stop the alarm',
        'stopwatch open karo',
        'sometimes I wonder',
        'good morning',
        'set an alarm for bye o clock',
        '',
      ]) {
        expect(
          isStopConversationCommand(keepGoing),
          isFalse,
          reason: keepGoing,
        );
      }
    });

    test('"thanks bye" also gets the goodbye reply locally', () {
      expect(conversationalReply('thanks bye'), jinnGoodbyeReply);
      expect(conversationalReply('thanks, goodbye jinn'), jinnGoodbyeReply);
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
