// What is this file for?
// Wraps the small Android method channel used by the open-app tool. It only
// passes an app name to Kotlin; the installed app is chosen on the device.

import 'package:flutter/services.dart';

import '../core/constants.dart';

/// Used when Kotlin opens an app but sends no reply text.
const String openAppFallbackMessage = 'Opening the app.';

/// Used when the app name is empty or too long.
const String openAppMissingMessage = 'Say which app to open.';

/// Sends an app name to the Kotlin app handoff.
class AppService {
  const AppService();

  static const MethodChannel _channel = MethodChannel(androidToolsChannelName);

  /// Asks Android to open the installed app matching [app].
  Future<String> openApp(String app) async {
    final reply = await _channel.invokeMethod<String>('openApp', {'app': app});
    return reply ?? openAppFallbackMessage;
  }
}
