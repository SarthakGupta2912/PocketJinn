// What is this file for?
// Runs one verified in-app action ("play Arijit Singh on Spotify", "send
// hi to Sarthak on Telegram"). The target app resolves in this order: the
// app named in the request, the saved favourite for its category, the
// only installed app of that category, a spoken choice (remembered for
// next time), or an honest Play Store offer. Message sends only open the
// chat ready to send — the user always presses send themselves, and in
// this build only the test contact may be messaged this way.

import 'package:flutter/services.dart';

import '../core/app_categories.dart';
import '../core/constants.dart';
import '../models/installed_app.dart';
import '../services/app_inventory_service.dart';
import 'app_skills/app_skill.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Spoken app names that really mean "any app of this category" when the
/// named one is not installed (for example any browser when Chrome is
/// missing).
const Map<String, String> _categorySynonyms = {
  'chrome': 'browser',
  'browser': 'browser',
  'internet': 'browser',
  'web': 'browser',
  'google': 'browser',
  'maps': 'maps',
  'google maps': 'maps',
  'map app': 'maps',
  'music app': 'music',
  'music player': 'music',
  'video app': 'video',
};

/// Runs one documented in-app action on an installed app.
class RunAppActionTool extends BaseTool {
  const RunAppActionTool({required this.inventory});

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  @override
  String get name => 'run_app_action';

  // Keep this declaration short: it is the one Stage 10 tool the model
  // still sees, and every schema word counts in its 1024-token window.
  @override
  String get description =>
      'Do something inside an installed app: play_search, send_message, '
      'navigate, search, compose, dial, send_text, open_url, create_event, '
      'show_alarms, or open.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'action': {'type': 'string', 'description': 'Action name.'},
      'app': {'type': 'string', 'description': 'App name.'},
      'packageName': {'type': 'string', 'description': 'Exact package.'},
      'category': {'type': 'string', 'description': 'music, video, …'},
      'query': {'type': 'string', 'description': 'Search words.'},
      'text': {'type': 'string', 'description': 'Message text.'},
      'contactName': {'type': 'string', 'description': 'Who to message.'},
      'phone': {'type': 'string', 'description': 'Phone number.'},
      'username': {'type': 'string', 'description': 'Telegram username.'},
    },
    'required': <String>['action'],
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final action = appStringArg(arguments, 'action');
    if (action.isEmpty) {
      return const {'status': 'error', 'message': 'Say what to do first.'};
    }
    await inventory.ensureApps();
    if (inventory.apps.isEmpty) return inventoryNotReady();

    final target = await _resolveTarget(arguments);
    if (target is Map<String, dynamic>) return target;
    final app = target as InstalledApp;

    if (action == 'open') {
      try {
        final message = await inventory.openApp(app);
        return {'status': 'success', 'message': message};
      } on PlatformException catch (error) {
        return {
          'status': 'error',
          'message': error.message ?? '${app.label} could not open.',
        };
      }
    }

    final skill = skillForPackage(app.packageName);
    if (skill == null) {
      // No verified knowledge of this app: open it and say so honestly.
      try {
        await inventory.openApp(app);
      } on Object {
        // The explanation matters more than the open here.
      }
      return {
        'status': 'unsupported',
        'message':
            'Opening ${app.label}. I can open it, but I do not know how to '
            'do that inside this app yet.',
      };
    }
    // YouTube/Spotify call their search "play_search"; a plain search
    // request to them means exactly that.
    var effectiveAction = action;
    var skillAction = skill.actionNamed(effectiveAction);
    if (skillAction == null && action == 'search') {
      effectiveAction = 'play_search';
      skillAction = skill.actionNamed(effectiveAction);
    }
    if (skillAction == null) {
      final available = skill.actions.map((a) => a.description).join('; ');
      return {
        'status': 'unsupported',
        'message':
            'I cannot do that inside ${app.label} yet. I can $available.',
      };
    }

    final parameters = <String, String>{
      for (final key in const [
        'query',
        'text',
        'phone',
        'username',
        'title',
        'location',
        'to',
        'subject',
        'beginMillis',
        'endMillis',
      ])
        if (appStringArg(arguments, key).isNotEmpty)
          key: appStringArg(arguments, key),
    };
    final contactProblem = _applyContactRule(action, arguments, parameters);
    if (contactProblem != null) return contactProblem;

    final spec = skill.buildIntent(
      effectiveAction,
      parameters,
      app.packageName,
    );
    if (spec == null) {
      return {'status': 'error', 'message': _missingDetailMessage(action)};
    }
    try {
      await inventory.runSkillIntent(
        action: spec.action,
        uri: spec.uri,
        packageName: spec.packageName,
        type: spec.type,
        componentClass: spec.componentClass,
        extras: spec.extras,
      );
      return {'status': 'success', 'message': skillAction.doneMessage};
    } on PlatformException catch (error) {
      return {
        'status': 'error',
        'message': error.message ?? 'That could not open.',
      };
    } on Object catch (error) {
      return {'status': 'error', 'message': 'That could not open: $error'};
    }
  }

  /// Resolves the target app, or returns a ready-made result map (choice
  /// question, not-found offer, or error) when resolution cannot decide.
  Future<Object> _resolveTarget(Map<String, dynamic> arguments) async {
    final packageName = appStringArg(arguments, 'packageName');
    if (packageName.isNotEmpty) {
      for (final app in inventory.apps) {
        if (app.packageName == packageName) return app;
      }
      return {
        'status': 'not_found',
        'playStoreQuery': packageName,
        'message':
            'That app is not installed. Want me to open the Play Store page?',
      };
    }
    final appName = appStringArg(arguments, 'app');
    if (appName.isNotEmpty) {
      final resolution = await resolveSpokenApp(inventory, appName);
      if (resolution.app != null) return resolution.app!;
      if (resolution.ambiguous) {
        return {
          'status': 'ambiguous',
          'message': ambiguousMessage(resolution.candidates),
        };
      }
      // "Chrome" with no Chrome installed still means: use my browser.
      final synonym = _categorySynonyms[appName.toLowerCase().trim()];
      if (synonym != null) return _resolveCategory(arguments, synonym);
      return {
        'status': 'not_found',
        'playStoreQuery': appName,
        'message':
            '$appName is not installed. Want me to open the Play Store page?',
      };
    }
    final category = appStringArg(arguments, 'category');
    if (category.isNotEmpty) {
      return _resolveCategory(arguments, category);
    }
    return const {
      'status': 'error',
      'message': 'Say which app, or say music or video.',
    };
  }

  /// Category resolution: saved favourite, then the only app, then a
  /// spoken choice, then an honest Play Store offer.
  Future<Object> _resolveCategory(
    Map<String, dynamic> arguments,
    String category,
  ) async {
    final preferred = inventory.preferredPackageForCategory(category);
    if (preferred != null) {
      for (final app in inventory.apps) {
        if (app.packageName == preferred) return app;
      }
    }
    final inCategory = inventory.appsInCategory(category);
    if (inCategory.length == 1) return inCategory.first;
    if (inCategory.length > 1) {
      final choices = inCategory.take(4).toList();
      return {
        'status': 'ambiguous',
        'choiceCategory': category,
        'choiceAction': appStringArg(arguments, 'action'),
        'choiceQuery': appStringArg(arguments, 'query'),
        'choices': [
          for (final app in choices)
            {'label': app.label, 'packageName': app.packageName},
        ],
        'message':
            'Which app: ${joinSpokenNames(choices.map((a) => a.label).toList())}? '
            'I will remember your choice.',
      };
    }
    return {
      'status': 'not_found',
      'playStoreQuery': appCategoryLabel(category).toLowerCase(),
      'message':
          'No ${appCategoryLabel(category).toLowerCase()} app is installed. '
          'Want me to open the Play Store page?',
    };
  }

  /// Message sends in this build may only target the test contact, the
  /// same rule as call/SMS. Fills the phone parameter when it matches.
  Map<String, dynamic>? _applyContactRule(
    String action,
    Map<String, dynamic> arguments,
    Map<String, String> parameters,
  ) {
    if (action != 'send_message' && action != 'send_text') return null;
    if ((parameters['phone'] ?? '').isNotEmpty ||
        (parameters['username'] ?? '').isNotEmpty) {
      return null;
    }
    final contactName = appStringArg(arguments, 'contactName');
    if (contactName.isEmpty) return null;
    final clean = contactName.toLowerCase().replaceAll(RegExp(r'[^a-z ]'), '');
    if (clean.contains(testContactName)) {
      parameters['phone'] = testContactNumber;
      return null;
    }
    return const {
      'status': 'error',
      'message': 'I can only message sarthak in this build.',
    };
  }

  String _missingDetailMessage(String action) {
    return switch (action) {
      'play_search' || 'search' => 'Tell me what to search or play first.',
      'send_message' ||
      'send_text' => 'Tell me who to message and what to say.',
      'dial' => 'Tell me the number to dial.',
      'navigate' => 'Tell me where to navigate first.',
      'create_event' => 'Tell me the event name first.',
      _ => 'I need a little more detail for that.',
    };
  }
}
