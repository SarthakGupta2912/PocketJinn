// What is this file for?
// Checks that a FunctionGemma call written as plain text is recognised, and
// that its markup never reaches the user.
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_jinn/services/raw_tool_call.dart';

void main() {
  group('parseRawToolCall', () {
    const known = {'turn_off_wake', 'get_current_time', 'set_alarm'};

    test('reads a bare call with no body', () {
      final call = parseRawToolCall(
        '<start_function_call>call:turn_off_wake',
        knownTools: known,
      );
      expect(call?.tool, 'turn_off_wake');
      expect(call?.arguments, isEmpty);
    });

    test('reads a complete call with arguments', () {
      final call = parseRawToolCall(
        '<start_function_call>call:set_alarm{hour:7,minute:30}'
        '<end_function_call>',
        knownTools: known,
      );
      expect(call?.tool, 'set_alarm');
      expect(call?.arguments['hour'], 7);
      expect(call?.arguments['minute'], 30);
    });

    test('ignores a tool the app does not have', () {
      expect(
        parseRawToolCall(
          '<start_function_call>call:launch_missiles',
          knownTools: known,
        ),
        isNull,
      );
    });

    test('ignores ordinary text', () {
      expect(parseRawToolCall('The time is noon.', knownTools: known), isNull);
    });
  });

  group('stripRawToolCall', () {
    test('removes a bare call', () {
      expect(
        stripRawToolCall('<start_function_call>call:turn_off_wake'),
        isEmpty,
      );
    });

    test('removes a complete call but keeps the sentence', () {
      expect(
        stripRawToolCall(
          'Done. <start_function_call>call:get_current_time{}'
          '<end_function_call>',
        ),
        'Done.',
      );
    });

    test('keeps normal text unchanged', () {
      expect(
        stripRawToolCall('The battery is 50 percent.'),
        'The battery is 50 percent.',
      );
    });
  });
}
