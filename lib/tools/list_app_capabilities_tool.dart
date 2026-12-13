// What is this file for?
// Answers "what can Chrome do?" (Rung 2): the app's verified curated
// skills, its declared static shortcuts, its Jinn App Contract actions,
// and what it can receive through share targets — all read on-device.

import '../services/app_capability_service.dart';
import '../services/app_inventory_service.dart';
import 'app_skills/app_skill.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Lists what Pocket Jinn can do inside one installed app.
class ListAppCapabilitiesTool extends BaseTool {
  const ListAppCapabilitiesTool({
    required this.inventory,
    required this.capabilities,
  });

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  /// The Rung 2 capability scanner.
  final AppCapabilityService capabilities;

  @override
  String get name => 'list_app_capabilities';

  @override
  String get description =>
      'What Pocket Jinn can do inside one named installed app: skills, '
      'shortcuts and declared actions.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'app': {
        'type': 'string',
        'description': 'The app name the user asked about.',
      },
    },
    'required': <String>['app'],
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final name = appStringArg(arguments, 'app');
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
            '$name is not installed. Want me to open the Play Store page?',
      };
    }
    final caps = await capabilities.capabilitiesFor(app);
    final skill = skillForPackage(app.packageName);
    final parts = <String>[];
    if (skill != null) {
      final descriptions = skill.actions.map((a) => a.description).join('; ');
      parts.add('In ${app.label} I can $descriptions');
    }
    final shortcutLabels = (caps?.shortcuts ?? const [])
        .map((shortcut) => shortcut.displayLabel)
        .where((label) => label.isNotEmpty)
        .toList();
    if (shortcutLabels.isNotEmpty) {
      parts.add('Shortcuts: ${shortcutLabels.take(5).join(', ')}');
    }
    final actionTitles = (caps?.jinnActions ?? const [])
        .map((action) => action.displayTitle)
        .where((title) => title.isNotEmpty)
        .toList();
    if (actionTitles.isNotEmpty) {
      parts.add('Actions: ${actionTitles.take(5).join(', ')}');
    }
    final shareTypes = caps?.shareMimeTypes ?? const <String>[];
    if (shareTypes.isNotEmpty && skill == null) {
      parts.add('It can also receive shared ${shareTypes.join(', ')}');
    }
    final message = parts.isEmpty
        ? 'I can open ${app.label}, but I found no extra actions it '
              'declares. I do not know how to do things inside it yet.'
        : '${parts.join('. ')}.';
    return {
      'status': 'success',
      'message': message,
      'packageName': app.packageName,
      'skills': [
        if (skill != null)
          for (final action in skill.actions)
            {'name': action.name, 'description': action.description},
      ],
      'shortcuts': (caps?.shortcuts ?? const [])
          .map((shortcut) => shortcut.toJson())
          .toList(),
      'jinnActions': (caps?.jinnActions ?? const [])
          .map((action) => action.toJson())
          .toList(),
      'exportedActivityCount': caps?.exportedActivities.length ?? 0,
      'shareMimeTypes': shareTypes,
    };
  }
}
