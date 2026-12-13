// What is this file for?
// Answers "do I have Spotify?" from the on-device inventory. When the app
// is missing it offers the Play Store page; the assistant asks first and
// only opens the store after the user says yes to the next turn.

import '../services/app_inventory_service.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Checks whether one named app is installed.
class HasAppTool extends BaseTool {
  const HasAppTool({required this.inventory});

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  @override
  String get name => 'has_app';

  @override
  String get description =>
      'Check whether a named app is installed on this phone.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'name': {
        'type': 'string',
        'description': 'The app name the user asked about.',
      },
    },
    'required': <String>['name'],
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final name = appStringArg(arguments, 'name');
    if (name.isEmpty) {
      return const {'status': 'error', 'message': 'Which app should I check?'};
    }
    final resolution = await resolveSpokenApp(inventory, name);
    if (inventory.apps.isEmpty) return inventoryNotReady();
    final app = resolution.app;
    if (app != null) {
      final version = app.versionName.isEmpty
          ? ''
          : ', version ${app.versionName}';
      return {
        'status': 'success',
        'found': true,
        'packageName': app.packageName,
        'message': 'Yes, ${app.label} is installed$version.',
      };
    }
    if (resolution.ambiguous) {
      return {
        'status': 'success',
        'found': true,
        'message':
            'Yes — did you mean ${ambiguousMessage(resolution.candidates)}?',
      };
    }
    return {
      'status': 'not_found',
      'found': false,
      'playStoreQuery': name,
      'message':
          'No, $name is not installed. Want me to open the Play Store page?',
    };
  }
}
