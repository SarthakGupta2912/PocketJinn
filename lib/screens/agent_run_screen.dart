// What is this file for?
// The agent run screen: what Jinn is trying, each step as it happens,
// and one big Stop button. Wording stays honest — on-device agents get
// stuck often, and the screen says so before anything goes wrong.

import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../services/agent_loop_service.dart';
import '../widgets/app_button.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/app_text.dart';
import '../widgets/jinn_orb.dart';
import '../widgets/responsive_body.dart';

/// Live view of one accessibility agent run.
class AgentRunScreen extends StatelessWidget {
  const AgentRunScreen({super.key, required this.agent});

  /// The running agent service.
  final AgentLoopService agent;

  JinnOrbState _orbState() {
    return switch (agent.phase) {
      AgentPhase.thinking => JinnOrbState.thinking,
      AgentPhase.acting => JinnOrbState.listening,
      AgentPhase.done => JinnOrbState.happy,
      AgentPhase.failed => JinnOrbState.confused,
      AgentPhase.stopped => JinnOrbState.idle,
      AgentPhase.idle => JinnOrbState.idle,
    };
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'Jinn is working',
      body: ResponsiveBody(
        child: ListenableBuilder(
          listenable: agent,
          builder: (context, child) {
            return Padding(
              padding: const EdgeInsets.all(AppSpacing.medium),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: JinnOrb(state: _orbState(), size: 120)),
                  const SizedBox(height: AppSpacing.small),
                  AppText(
                    agent.currentGoal.isEmpty
                        ? 'Waiting to start…'
                        : agent.currentGoal,
                    role: AppTextRole.title,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.extraSmall),
                  const AppText(
                    "I'll try, and I'll tell you if I get stuck.",
                    role: AppTextRole.caption,
                    useMutedColor: true,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.medium),
                  Expanded(
                    child: agent.logEntries.isEmpty
                        ? const Center(
                            child: AppText(
                              'Steps will appear here as Jinn works.',
                              role: AppTextRole.body,
                              textAlign: TextAlign.center,
                            ),
                          )
                        : ListView.builder(
                            itemCount: agent.logEntries.length,
                            itemBuilder: (context, index) {
                              final entry = agent.logEntries[index];
                              return ListTile(
                                leading: Icon(
                                  entry.ok
                                      ? Icons.check_circle_rounded
                                      : Icons.error_outline_rounded,
                                ),
                                title: AppText(
                                  'Step ${entry.step}: ${entry.actionText}',
                                  role: AppTextRole.body,
                                ),
                                subtitle: entry.thought.isEmpty
                                    ? null
                                    : AppText(
                                        entry.thought,
                                        role: AppTextRole.caption,
                                        useMutedColor: true,
                                      ),
                              );
                            },
                          ),
                  ),
                  if (agent.lastMessage.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.small),
                    AppText(
                      agent.lastMessage,
                      role: AppTextRole.body,
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.medium),
                  AppButton(
                    label: 'Stop',
                    icon: Icons.stop_rounded,
                    onPressed: agent.stop,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
