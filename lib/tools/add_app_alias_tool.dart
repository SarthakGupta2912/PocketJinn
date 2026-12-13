// What is this file for?
// Saves a user-taught short name for an installed app ("call Instagram
// insta") into the on-device alias file, so the inventory search finds
// the app by that spoken name from next time on.

import '../services/app_inventory_service.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Remembers a spoken alias for one installed app.
class AddAppAliasTool extends BaseTool {
  const AddAppAliasTool({required this.inventory});

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  @override
  String get name => 'add_app_alias';

  @override
  String get description =>
      'Remember a short spoken name for an installed app, such as calling '
      'Instagram "insta".';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'alias': {'type': 'string', 'description': 'The short name to remember.'},
      'app': {
        'type': 'string',
        'description': 'The installed app it should point to.',
      },
    },
    'required': <String>['alias', 'app'],
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final alias = appStringArg(arguments, 'alias');
    final name = appStringArg(arguments, 'app');
    if (alias.isEmpty || name.isEmpty) {
      return const {
        'status': 'error',
        'message': 'Tell me the short name and which app it belongs to.',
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
    await inventory.addUserAlias(alias, app.packageName);
    return {
      'status': 'success',
      'message': 'Okay, I will call ${app.label} "$alias" from now on.',
    };
  }
}
