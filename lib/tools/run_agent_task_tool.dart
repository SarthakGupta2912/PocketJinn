// What is this file for?
// Runs one goal inside one app through the capability ladder: learned
// recipe first (Rung 3, deterministic, no model calls), then the
// accessibility agent loop (Rung 4). The agent confirms risky steps
// itself; a successful run may be saved as a recipe after the user
// confirms it was right (dialog here, or by voice next turn).

import '../services/agent_loop_service.dart';
import '../services/app_inventory_service.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Runs one in-app task through recipes, then the agent loop.
class RunAgentTaskTool extends BaseTool {
  const RunAgentTaskTool({required this.inventory, required this.agent});

  /// The on-device inventory of launchable apps.
  final AppInventoryService inventory;

  /// The accessibility agent loop (Rung 4) and replay engine (Rung 3).
  final AgentLoopService agent;

  @override
  String get name => 'run_agent_task';

  @override
  String get description =>
      'Do a task inside an installed app step by step on screen.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'goal': {'type': 'string', 'description': 'What to do, in full.'},
      'app': {'type': 'string', 'description': 'App name, if given.'},
    },
    'required': <String>['goal'],
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final goal = appStringArg(arguments, 'goal');
    final appName = appStringArg(arguments, 'app');
    if (goal.isEmpty) {
      return const {'status': 'error', 'message': 'Tell me what to do first.'};
    }
    String? packageName;
    String? appLabel;
    if (appName.isNotEmpty) {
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
      packageName = app.packageName;
      appLabel = app.label;
    }

    // Rung 3 first: a matching learned recipe replays deterministically.
    if (packageName != null) {
      final recipe = await agent.findRecipeForTask(packageName, goal);
      if (recipe != null) {
        final replay = await agent.replayRecipe(recipe);
        if (replay.success) {
          return {
            'status': 'success',
            'message': replay.message,
            'rung': 3,
            'stepsUsed': replay.stepsUsed,
            'secondsUsed': replay.secondsUsed,
          };
        }
        // Fall through to the agent loop from here, honestly.
      }
    }

    // Rung 4: the agent loop.
    final result = await agent.runTask(
      goal: goal,
      packageName: packageName,
      appLabel: appLabel,
    );
    final payload = <String, dynamic>{
      'status': result.success ? 'success' : 'error',
      'message': result.message,
      'rung': result.rung,
      'stepsUsed': result.stepsUsed,
      'secondsUsed': result.secondsUsed,
    };
    final draft = result.draftRecipe;
    if (result.success && draft != null) {
      payload['recipeDraft'] = draft.toJson();
      // Ask now (dialog when available); the controller also accepts a
      // spoken "that was right" next turn for the same draft.
      final affirmed = await agent.confirmAction(
        title: 'Was that right?',
        message: 'Save this as a learned skill for next time?\n$goal',
        label: 'Yes, save it',
      );
      if (affirmed == true) {
        await agent.recipes?.save(draft);
        payload.remove('recipeDraft');
        payload['savedRecipe'] = true;
        payload['message'] = '${result.message} Saved as a learned skill.';
      }
    }
    return payload;
  }
}
