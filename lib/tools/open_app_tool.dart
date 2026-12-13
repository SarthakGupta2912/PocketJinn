// What is this file for?
// Opens one installed app the user named. When the inventory is available
// the app is resolved there (fuzzy, Hindi-aware, ambiguity-checked);
// before the first scan finishes it falls back to the older allowlist
// bridge. It never guesses a package the user did not name.

import 'package:flutter/services.dart';

import '../services/app_inventory_service.dart';
import '../services/app_service.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Opens a named app such as Google Maps, YouTube or the camera.
class OpenAppTool extends BaseTool {
  const OpenAppTool({required this.apps, this.inventory});

  /// Bridge that reaches the Kotlin app handoff.
  final AppService apps;

  /// On-device inventory used first when it has read the phone's apps.
  final AppInventoryService? inventory;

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
    final inv = inventory;
    if (inv != null) {
      await inv.ensureApps();
      if (inv.apps.isNotEmpty) {
        final resolution = await resolveSpokenApp(inv, app);
        if (resolution.ambiguous) {
          return {
            'status': 'ambiguous',
            'message': ambiguousMessage(resolution.candidates),
          };
        }
        final found = resolution.app;
        if (found == null) {
          return {
            'status': 'not_found',
            'playStoreQuery': app,
            'message':
                '$app is not installed. Want me to open the Play Store page?',
          };
        }
        try {
          final message = await inv.openApp(found);
          return {'status': 'success', 'message': message};
        } on PlatformException catch (error) {
          return {
            'status': 'error',
            'message': error.message ?? '${found.label} could not open.',
          };
        } on Object catch (error) {
          return {
            'status': 'error',
            'message': '${found.label} could not open: $error',
          };
        }
      }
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
