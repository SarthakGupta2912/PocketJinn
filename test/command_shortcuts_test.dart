// What is this file for?
// Checks the exact commands that are answered without asking the tiny model,
// so a phrasing change cannot silently turn them back into a refusal.
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_jinn/services/command_shortcuts.dart';

void main() {
  group('commandShortcut', () {
    test('reads common time questions', () {
      for (final phrase in [
        'what time is it',
        "what's the time",
        'current time',
        'tell me the time',
        'kitne baje',
      ]) {
        final call = commandShortcut(phrase);
        expect(call?.tool, 'get_current_time', reason: phrase);
        expect(call?.arguments, isEmpty, reason: phrase);
      }
    });

    test('reads spoken sums into an expression', () {
      final call = commandShortcut('what is three plus two');
      expect(call?.tool, 'calculate');
      expect(call?.arguments['expression'], '3+2');
    });

    test('reads digit sums and keeps the operators', () {
      final call = commandShortcut('calculate 12 times 5');
      expect(call?.tool, 'calculate');
      expect(call?.arguments['expression'], '12*5');
    });

    test('reads an alarm with am and pm', () {
      final morning = commandShortcut('set an alarm for 7 am');
      expect(morning?.tool, 'set_alarm');
      expect(morning?.arguments['hour'], 7);
      expect(morning?.arguments['minute'], 0);

      final evening = commandShortcut('set an alarm for 7:30 pm');
      expect(evening?.arguments['hour'], 19);
      expect(evening?.arguments['minute'], 30);
    });

    test('opens only a known app by name', () {
      final call = commandShortcut('open google maps');
      expect(call?.tool, 'open_app');
      expect(call?.arguments['app'], 'google maps');
      expect(commandShortcut('open the space station'), isNull);
    });

    test('leaves ordinary questions to the model', () {
      expect(commandShortcut('how are you'), isNull);
      expect(commandShortcut('battery level'), isNull);
      expect(commandShortcut('tell me a joke'), isNull);
    });
  });
}
