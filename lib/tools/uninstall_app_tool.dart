// What is this file for?
// Opens the system uninstall dialog for one named app. The tool is risky,
// so the user confirms here first, and Android's own dialog stays fully
// user-controlled — nothing is uninstalled by the assistant itself.

import 'package:flutter/services.dart';

import '../services/app_inventory_service.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Opens the system uninstall confirmation for one installed app.
class UninstallAppTool extends BaseTool {
  const UninstallAppTool({required this.inventory});

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  @override
  String get name => 'uninstall_app';

  @override
  String get description =>
      'Uninstall one named app. Always asks the user first, then Android '
      'shows its own uninstall confirmation.';

  @override
  bool get isRisky => true;

  @override
  String get confirmationLabel => 'Uninstall';

  @override
  String confirmationMessageFor(Map<String, dynamic> arguments) {
    final name = appStringArg(arguments, 'app');
    return name.isEmpty
        ? 'Uninstall this app?'
        : 'Uninstall $name from this phone?';
  }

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
      return const {
        'status': 'error',
        'message': 'Which app should I uninstall?',
      };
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
      final message = await inventory.uninstallApp(app);
      return {'status': 'success', 'message': message};
    } on PlatformException catch (error) {
      return {
        'status': 'error',
        'message': error.message ?? '${app.label} could not be uninstalled.',
      };
    } on Object catch (error) {
      return {
        'status': 'error',
        'message': '${app.label} could not be uninstalled: $error',
      };
    }
  }
}
