// What is this file for?
// Answers "when did I install PUBG?" and similar questions from the
// inventory facts Android itself reports: version, install and update
// dates, size when readable, and system versus user app.

import '../core/app_categories.dart';
import '../services/app_inventory_service.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Reports facts about one installed app.
class AppInfoTool extends BaseTool {
  const AppInfoTool({required this.inventory});

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  @override
  String get name => 'app_info';

  @override
  String get description =>
      'Facts about one installed app: version, installed date, last '
      'updated date, size and whether it is a system app.';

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
      return {
        'status': 'not_found',
        'playStoreQuery': name,
        'message':
            'I cannot find $name on this phone. Want me to open the Play '
            'Store page?',
      };
    }
    final parts = <String>[app.label];
    if (app.versionName.isNotEmpty) parts.add('version ${app.versionName}');
    parts.add('installed on ${formatAppDate(app.firstInstallTime)}');
    parts.add('last updated ${formatAppDate(app.lastUpdateTime)}');
    final size = humanSize(app.sizeBytes);
    if (size.isNotEmpty) parts.add(size);
    parts.add(
      app.isSystemApp ? 'a pre-installed system app' : 'an app you installed',
    );
    parts.add(appCategoryLabel(app.categoryKey).toLowerCase());
    return {
      'status': 'success',
      'app': app.toJson(),
      'message': '${parts.join(', ')}.',
    };
  }
}
