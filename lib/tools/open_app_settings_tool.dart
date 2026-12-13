// What is this file for?
// Opens one app's own Android settings page (permissions, storage, data)
// for the app the user named, resolved from the inventory.

import 'package:flutter/services.dart';

import '../services/app_inventory_service.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Opens the system settings page of one installed app.
class OpenAppSettingsTool extends BaseTool {
  const OpenAppSettingsTool({required this.inventory});

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  @override
  String get name => 'open_app_settings';

  @override
  String get description => "Open one installed app's Android settings page.";

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'app': {'type': 'string', 'description': 'The app name the user said.'},
    },
    'required': <String>['app'],
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final name = appStringArg(arguments, 'app');
    if (name.isEmpty) {
      return const {'status': 'error', 'message': 'Which app do you mean?'};
    }
    final resolution = await resolveSpokenApp(inventory, name);
    if (inventory.apps.isEmpty) return inventoryNotReady();
    if (resolution.ambiguous) {
      return {
        'status': 'ambiguous',
        'message': ambiguousMessage(resolution.candidates),
      };
    }
    final app = resolution.app;
    if (app == null) {
      return {'status': 'error', 'message': '$name is not installed.'};
    }
    try {
      final message = await inventory.openAppSettings(app);
      return {'status': 'success', 'message': message};
    } on PlatformException catch (error) {
      return {
        'status': 'error',
        'message': error.message ?? '${app.label} settings could not open.',
      };
    } on Object catch (error) {
      return {
        'status': 'error',
        'message': '${app.label} settings could not open: $error',
      };
    }
  }
}
