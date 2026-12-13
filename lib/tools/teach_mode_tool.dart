// What is this file for?
// Rung 5 entry point: "Jinn, let me teach you how to …". Shows the
// recording pill (native side), records the user's own taps/typing,
// then verifies by replay and saves the recipe only when replay works.

import '../services/agent_loop_service.dart';
import 'app_tool_helpers.dart';
import 'base_tool.dart';

/// Starts teach mode for one task.
class TeachModeTool extends BaseTool {
  const TeachModeTool({required this.agent});

  /// The agent/teach service.
  final AgentLoopService agent;

  @override
  String get name => 'teach_mode';

  @override
  String get description =>
      'Learn a task by watching the user do it once on screen.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'task': {
        'type': 'string',
        'description': 'What the user will show Jinn how to do.',
      },
    },
    'required': <String>['task'],
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final task = appStringArg(arguments, 'task');
    if (task.isEmpty) {
      return const {
        'status': 'error',
        'message': 'Tell me what you will teach me first.',
      };
    }
    final result = await agent.startTeach(task);
    return {
      'status': result.success ? 'success' : 'error',
      'message': result.message,
      'rung': result.rung,
      'stepsUsed': result.stepsUsed,
    };
  }
}
