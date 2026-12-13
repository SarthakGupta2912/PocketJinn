// What is this file for?
// Answers "what can you do in WhatsApp?" by listing only the verified
// skills for that installed app, in friendly words. Apps without a skill
// are reported honestly as open-only.

import '../services/app_inventory_service.dart';
import 'app_skills/app_skill.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Lists the verified in-app actions for one installed app.
class AppSkillsInfoTool extends BaseTool {
  const AppSkillsInfoTool({required this.inventory});

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  @override
  String get name => 'app_skills_info';

  @override
  String get description =>
      'What Pocket Jinn can do inside one named installed app.';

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
    final skill = skillForPackage(app.packageName);
    if (skill == null) {
      return {
        'status': 'success',
        'message':
            'I can open ${app.label}, but I do not know how to do things '
            'inside it yet.',
      };
    }
    final actions = skill.actions
        .map((action) => action.description)
        .join('; ');
    return {'status': 'success', 'message': 'In ${app.label} I can $actions.'};
  }
}
