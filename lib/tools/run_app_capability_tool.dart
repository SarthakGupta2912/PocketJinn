// What is this file for?
// Runs one discovered capability inside an app (Rung 2): a curated skill
// action, a static shortcut, or a Jinn App Contract action, matched by
// fuzzy spoken label. Always confirms first: capabilities can reach
// inside other apps, so the user approves the exact thing being run.
// Non-exported targets are refused, never attempted.

import 'package:flutter/services.dart';

import '../models/app_capability.dart';
import '../services/app_capability_service.dart';
import '../services/app_inventory_service.dart';
import '../services/name_matcher.dart';
import 'app_skills/app_skill.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';
import 'run_app_action_tool.dart';

/// Runs one named capability inside one installed app.
class RunAppCapabilityTool extends BaseTool {
  const RunAppCapabilityTool({
    required this.inventory,
    required this.capabilities,
  });

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  /// The Rung 2 capability scanner.
  final AppCapabilityService capabilities;

  @override
  String get name => 'run_app_capability';

  @override
  String get description =>
      'Run one named capability inside an installed app, such as a '
      'shortcut or a declared in-app action.';

  @override
  bool get isRisky => true;

  @override
  String get confirmationLabel => 'Run it';

  @override
  String confirmationMessageFor(Map<String, dynamic> arguments) {
    final capability = appStringArg(arguments, 'capability');
    final app = appStringArg(arguments, 'app');
    return capability.isEmpty
        ? 'Run this in the app?'
        : 'Run "$capability"${app.isEmpty ? '' : ' in $app'}?';
  }

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'app': {'type': 'string', 'description': 'App name.'},
      'capability': {
        'type': 'string',
        'description': 'Capability name the user said.',
      },
      'query': {'type': 'string', 'description': 'Search words if needed.'},
      'text': {'type': 'string', 'description': 'Message text if needed.'},
      'contactName': {'type': 'string', 'description': 'Who it is for.'},
    },
    'required': <String>['app', 'capability'],
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final appName = appStringArg(arguments, 'app');
    final capability = appStringArg(arguments, 'capability');
    if (appName.isEmpty || capability.isEmpty) {
      return const {
        'status': 'error',
        'message': 'Tell me the app and what to do inside it.',
      };
    }
    final resolution = await resolveSpokenApp(inventory, appName);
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
        'playStoreQuery': appName,
        'message':
            '$appName is not installed. Want me to open the Play Store page?',
      };
    }
    final caps = await capabilities.capabilitiesFor(app);
    final spoken = await NameMatcher.toLatinText(capability);
    final lower = capability.toLowerCase();

    // 1) Curated skill actions first (verified builders).
    final skill = skillForPackage(app.packageName);
    if (skill != null) {
      final matched = await _matchCurated(skill, spoken, lower);
      if (matched != null) {
        return RunAppActionTool(inventory: inventory).run({
          'action': matched,
          'packageName': app.packageName,
          for (final key in const [
            'query',
            'text',
            'phone',
            'username',
            'contactName',
            'title',
            'location',
            'to',
            'subject',
          ])
            if (appStringArg(arguments, key).isNotEmpty)
              key: appStringArg(arguments, key),
        });
      }
    }

    // 2) Discovered static shortcuts.
    final shortcuts = caps?.shortcuts ?? const <DiscoveredShortcut>[];
    final shortcut = await _bestMatch(spoken, [
      for (final s in shortcuts) [s.displayLabel, s.shortLabel, s.id],
    ]);
    if (shortcut >= 0 && shortcuts.isNotEmpty) {
      final found = shortcuts[shortcut];
      try {
        final message = await capabilities.runShortcut(app.packageName, found);
        return {'status': 'success', 'message': message};
      } on CapabilityFailure catch (failure) {
        return {'status': 'error', 'message': failure.message};
      } on PlatformException catch (error) {
        return {
          'status': 'error',
          'message': error.message ?? 'That could not open.',
        };
      }
    }

    // 3) Jinn App Contract actions.
    final actions = caps?.jinnActions ?? const <JinnAction>[];
    final actionIndex = await _bestMatch(spoken, [
      for (final action in actions)
        [
          action.displayTitle,
          action.id,
          action.description,
          if (action.descriptionHi.isNotEmpty) action.descriptionHi,
        ],
    ]);
    if (actionIndex >= 0 && actions.isNotEmpty) {
      final action = actions[actionIndex];
      if (!action.exported) {
        return const {
          'status': 'error',
          'message': 'That action is private in this app, so I cannot run it.',
        };
      }
      final params = <String, Object?>{};
      final missing = <String>[];
      for (final param in action.parameters) {
        final value = appStringArg(arguments, param.name);
        if (value.isEmpty) {
          if (param.name == 'query' || param.name == 'text') {
            // Common spoken parameters may arrive under generic keys.
            final fallback = appStringArg(arguments, 'query').isNotEmpty
                ? appStringArg(arguments, 'query')
                : appStringArg(arguments, 'text');
            if (fallback.isNotEmpty) params[param.name] = fallback;
          }
          if (params[param.name] == null && param.required) {
            missing.add(param.name);
          }
          continue;
        }
        params[param.name] = value;
      }
      if (missing.isNotEmpty) {
        return {
          'status': 'error',
          'message': 'Tell me the ${missing.join(' and ')} first.',
        };
      }
      try {
        final message = await capabilities.runJinnAction(
          app.packageName,
          action,
          params,
        );
        return {'status': 'success', 'message': message};
      } on CapabilityFailure catch (failure) {
        return {'status': 'error', 'message': failure.message};
      } on PlatformException catch (error) {
        return {
          'status': 'error',
          'message': error.message ?? 'That could not open.',
        };
      }
    }

    // 4) Nothing matched: say what was found instead of guessing.
    final foundNames = <String>[
      for (final s in shortcuts) s.displayLabel,
      for (final a in actions) a.displayTitle,
      if (skill != null)
        for (final a in skill.actions) a.description,
    ].where((name) => name.isNotEmpty).toList();
    return {
      'status': 'error',
      'message': foundNames.isEmpty
          ? 'I could not find $capability in ${app.label}. I can only open it.'
          : 'I could not find $capability in ${app.label}. I found: '
                '${foundNames.take(3).join(', ')}.',
    };
  }

  /// Matches a curated action by exact name, incognito/play intent, or
  /// fuzzy description score.
  Future<String?> _matchCurated(
    AppSkill skill,
    String spoken,
    String lower,
  ) async {
    for (final action in skill.actions) {
      if (action.name == lower.replaceAll(' ', '_')) return action.name;
    }
    if ((lower.contains('incognito') || lower.contains('private')) &&
        skill.actionNamed('open_incognito') != null) {
      return 'open_incognito';
    }
    if ((lower.contains('search') || lower.contains('play')) &&
        skill.actionNamed('search') == null &&
        skill.actionNamed('play_search') != null) {
      return 'play_search';
    }
    var bestIndex = -1;
    var bestScore = 0.0;
    for (var i = 0; i < skill.actions.length; i++) {
      final action = skill.actions[i];
      final score = NameMatcher.scoreLatinText(
        spoken,
        await NameMatcher.toLatinText(action.description),
      );
      if (score > bestScore) {
        bestScore = score;
        bestIndex = i;
      }
    }
    return bestScore >= appMatchThreshold && bestIndex >= 0
        ? skill.actions[bestIndex].name
        : null;
  }

  /// Index of the best fuzzy match, or -1 when nothing is close enough.
  Future<int> _bestMatch(String spoken, List<List<String>> labels) async {
    var bestIndex = -1;
    var bestScore = 0.0;
    for (var i = 0; i < labels.length; i++) {
      for (final label in labels[i]) {
        if (label.isEmpty) continue;
        final latin = await NameMatcher.toLatinText(label);
        final score = NameMatcher.scoreLatinText(spoken, latin);
        if (score > bestScore) {
          bestScore = score;
          bestIndex = i;
        }
      }
    }
    return bestScore >= appMatchThreshold ? bestIndex : -1;
  }
}
