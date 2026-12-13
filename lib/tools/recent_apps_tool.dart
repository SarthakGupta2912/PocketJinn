// What is this file for?
// Answers "which app did I install yesterday?" and "newest apps" from the
// inventory install/update times Android reports.

import '../models/installed_app.dart';
import '../services/app_inventory_service.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Lists recently installed (or updated) apps.
class RecentAppsTool extends BaseTool {
  const RecentAppsTool({required this.inventory});

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  @override
  String get name => 'recent_apps';

  @override
  String get description =>
      'Recently installed apps. Use sinceDays for today (0), yesterday (1) '
      'or the last N days; omit it for the most recently installed or '
      'updated apps overall.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'limit': {
        'type': 'integer',
        'description': 'How many apps to name, up to 10. Default 5.',
      },
      'sinceDays': {
        'type': 'integer',
        'description':
            'Only apps installed within this many days (0 = today, 1 = '
            'yesterday). Omit for overall most recent.',
      },
      'openFirst': {
        'type': 'boolean',
        'description':
            'When true, open the newest matching app instead of listing.',
      },
    },
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    await inventory.ensureApps();
    if (inventory.apps.isEmpty) return inventoryNotReady();
    final limit = appIntArg(arguments, 'limit', 5).clamp(1, 10);
    final openFirst = arguments['openFirst'] == true;
    final hasSince = arguments.containsKey('sinceDays');
    final sinceDays = appIntArg(arguments, 'sinceDays', 0);
    final now = DateTime.now();
    final List<InstalledApp> matches;
    final String windowWords;
    if (hasSince) {
      final DateTime cutoff;
      if (sinceDays <= 0) {
        cutoff = DateTime(now.year, now.month, now.day);
        windowWords = 'today';
      } else if (sinceDays == 1) {
        final yesterday = now.subtract(const Duration(days: 1));
        cutoff = DateTime(yesterday.year, yesterday.month, yesterday.day);
        windowWords = 'yesterday';
        final end = cutoff.add(const Duration(days: 1));
        matches =
            inventory.apps
                .where(
                  (app) =>
                      !app.firstInstallTime.isBefore(cutoff) &&
                      app.firstInstallTime.isBefore(end),
                )
                .toList()
              ..sort(
                (a, b) => b.firstInstallTime.compareTo(a.firstInstallTime),
              );
        return _answer(
          matches.take(limit).toList(),
          'Installed $windowWords',
          openFirst: openFirst,
        );
      } else {
        cutoff = now.subtract(Duration(days: sinceDays));
        windowWords = 'in the last $sinceDays days';
      }
      matches =
          inventory.apps
              .where((app) => !app.firstInstallTime.isBefore(cutoff))
              .toList()
            ..sort((a, b) => b.firstInstallTime.compareTo(a.firstInstallTime));
      return _answer(
        matches.take(limit).toList(),
        'Installed $windowWords',
        openFirst: openFirst,
      );
    }
    final byActivity = inventory.apps.toList()
      ..sort((a, b) {
        final aTime = a.lastUpdateTime.isAfter(a.firstInstallTime)
            ? a.lastUpdateTime
            : a.firstInstallTime;
        final bTime = b.lastUpdateTime.isAfter(b.firstInstallTime)
            ? b.lastUpdateTime
            : b.firstInstallTime;
        return bTime.compareTo(aTime);
      });
    return _answer(
      byActivity.take(limit).toList(),
      'Most recently active',
      openFirst: openFirst,
    );
  }

  /// Builds the spoken answer, optionally opening the newest match.
  Future<Map<String, dynamic>> _answer(
    List<InstalledApp> apps,
    String heading, {
    required bool openFirst,
  }) async {
    if (apps.isEmpty) {
      return {
        'status': 'success',
        'apps': const <dynamic>[],
        'message': '$heading: I found no apps.',
      };
    }
    if (openFirst) {
      final first = apps.first;
      try {
        await inventory.openApp(first);
        return {
          'status': 'success',
          'apps': apps.map((app) => app.toJson()).toList(),
          'message':
              'Opening ${first.label}, ${heading.toLowerCase()} on '
              '${formatAppDate(first.firstInstallTime)}.',
        };
      } on Object {
        // Fall through to naming it when opening fails.
      }
    }
    final names = apps.map((app) => app.label).toList();
    return {
      'status': 'success',
      'apps': apps.map((app) => app.toJson()).toList(),
      'message': '$heading: ${joinSpokenNames(names)}.',
    };
  }
}
