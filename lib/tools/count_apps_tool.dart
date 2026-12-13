// What is this file for?
// Answers "how many apps do I have?" for all apps or one category,
// straight from the on-device inventory count.

import '../core/app_categories.dart';
import '../services/app_inventory_service.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Counts installed apps, optionally within one category.
class CountAppsTool extends BaseTool {
  const CountAppsTool({required this.inventory});

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  @override
  String get name => 'count_apps';

  @override
  String get description =>
      'How many apps are installed, optionally only in one category.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'category': {
        'type': 'string',
        'description': 'Optional category key such as music or games.',
      },
    },
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    await inventory.ensureApps();
    if (inventory.apps.isEmpty) return inventoryNotReady();
    final category = appStringArg(arguments, 'category');
    if (category.isEmpty) {
      return {
        'status': 'success',
        'count': inventory.count,
        'message': 'You have ${inventory.count} apps on this phone.',
      };
    }
    final count = inventory.appsInCategory(category).length;
    return {
      'status': 'success',
      'count': count,
      'message':
          'You have $count ${appCategoryLabel(category).toLowerCase()} apps.',
    };
  }
}
