// What is this file for?
// Checks that the listening indicator is sent to the Android notification when
// a voice command starts and stops.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_jinn/controllers/wake_word_controller.dart';
import 'package:pocket_jinn/core/wake_constants.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('command listening updates the Android notification', () async {
    const channel = MethodChannel(wakeChannelName);
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final controller = WakeWordController(onWake: () async => true);
    addTearDown(controller.dispose);

    await controller.setCommandListening(true);
    await controller.setCommandListening(false);

    expect(calls, hasLength(2));
    expect(calls.first.method, 'setCommandListening');
    expect(calls.first.arguments, {'listening': true});
    expect(calls.last.method, 'setCommandListening');
    expect(calls.last.arguments, {'listening': false});
  });
}
