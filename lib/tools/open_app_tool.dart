// What is this file for?
// A safe tool that opens one installed app from a short allowlist. It never
// guesses a package or opens an app the user did not name.

import 'package:flutter/services.dart';

import '../services/app_service.dart';
import 'base_tool.dart';

/// Opens a named app such as Google Maps, YouTube or the camera.
class OpenAppTool extends BaseTool {
  const OpenAppTool({required this.apps});

  /// Bridge that reaches the Kotlin app handoff.
  final AppService apps;

  @override
  String get name => 'open_app';

  @override
  String get description => 'Open a named installed app.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'app': {
        'type': 'string',
        'description': 'The app name the user said, for example Google Maps.',
      },
    },
    'required': <String>['app'],
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final raw = arguments['app'];
    final app = raw is String ? raw.trim().replaceAll(RegExp(r'\s+'), ' ') : '';
    if (app.isEmpty || app.length > 60) {
      return const {'status': 'error', 'message': openAppMissingMessage};
    }
    try {
      final message = await apps.openApp(app);
      return {'status': 'success', 'message': message};
    } on PlatformException catch (error) {
      return {
        'status': 'error',
        'message': error.message ?? 'The app could not open.',
      };
    } on Object catch (error) {
      return {'status': 'error', 'message': 'The app could not open: $error'};
    }
  }
}
