// What is this file for?
// Answers "which apps do I have?" from the on-device inventory: a short
// spoken summary only, with the full list handed to the screen. It never
// reads dozens of names aloud and never sends the list anywhere.

import '../core/app_categories.dart';
import '../services/app_inventory_service.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Lists installed apps by category and sort, answered from the inventory.
class ListAppsTool extends BaseTool {
  const ListAppsTool({required this.inventory});

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  @override
  String get name => 'list_apps';

  @override
  String get description =>
      'List installed apps (optional category filter and name/recent/oldest '
      'sort). The reply is a short spoken summary; the full list shows on '
      'screen.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'category': {
        'type': 'string',
        'description':
            'Optional category key such as music, video, social or maps.',
      },
      'userAppsOnly': {
        'type': 'boolean',
        'description': 'When true, only apps the user installed themselves.',
      },
      'sort': {
        'type': 'string',
        'enum': ['name', 'recent', 'oldest'],
        'description': 'Sort order. Defaults to name.',
      },
    },
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    await inventory.ensureApps();
    if (inventory.apps.isEmpty) return inventoryNotReady();
    final category = appStringArg(arguments, 'category');
    final userOnly = arguments['userAppsOnly'] == true;
    final sort = appStringArg(arguments, 'sort');
    final source = userOnly
        ? inventory.apps.where((app) => app.isUserApp).toList()
        : inventory.apps;
    final list = inventory.sortedApps(
      source,
      category: category.isEmpty ? null : category,
      sort: sort.isEmpty ? 'name' : sort,
    );
    final categoryLabel = category.isEmpty
        ? ''
        : ' ${appCategoryLabel(category).toLowerCase()}';
    final newest = inventory.sortedApps(list, sort: 'recent').take(3).toList();
    final message = StringBuffer('You have ${list.length}$categoryLabel apps.');
    if (newest.isNotEmpty) {
      message.write(
        ' Newest are ${joinSpokenNames(newest.map((a) => a.label).toList())}.',
      );
    }
    if (list.isNotEmpty) message.write(' The full list is on screen.');
    return {
      'status': 'success',
      'message': message.toString(),
      'count': list.length,
      'apps': list.map((app) => app.toJson()).toList(),
    };
  }
}
