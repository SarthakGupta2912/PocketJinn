// What is this file for?
// Opens a Play Store details or search page using the official https
// links. Used after the user agrees (a missing app offers this first).

import 'package:flutter/services.dart';

import '../services/app_inventory_service.dart';
import 'base_tool.dart';

/// Opens the Play Store for one known package or a search query.
class OpenPlayStoreTool extends BaseTool {
  const OpenPlayStoreTool({required this.inventory});

  /// Bridge that opens the store page.
  final AppInventoryService inventory;

  @override
  String get name => 'open_play_store';

  @override
  String get description =>
      'Open the Google Play Store page for a package, or a Play Store '
      'search for a query.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'packageName': {
        'type': 'string',
        'description': 'Optional exact package name for a details page.',
      },
      'query': {
        'type': 'string',
        'description': 'Optional search words when no package is known.',
      },
    },
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final packageName = arguments['packageName'] is String
        ? (arguments['packageName'] as String).trim()
        : '';
    final query = arguments['query'] is String
        ? (arguments['query'] as String).trim()
        : '';
    if (packageName.isEmpty && query.isEmpty) {
      return const {
        'status': 'error',
        'message': 'Which app should I look for?',
      };
    }
    try {
      final message = await inventory.openPlayStore(
        packageName: packageName.isEmpty ? null : packageName,
        query: query.isEmpty ? null : query,
      );
      return {'status': 'success', 'message': message};
    } on PlatformException catch (error) {
      return {
        'status': 'error',
        'message': error.message ?? 'The Play Store could not open.',
      };
    } on Object catch (error) {
      return {
        'status': 'error',
        'message': 'The Play Store could not open: $error',
      };
    }
  }
}
