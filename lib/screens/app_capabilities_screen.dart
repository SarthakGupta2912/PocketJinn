// What is this file for?
// "What can Jinn do in this app?" — grouped as Actions (verified curated
// skills), Shortcuts (discovered static shortcuts), Contract actions
// (the app's own Jinn App Contract), and Learned skills (recipes), each
// with a Run button. One column on phones, two columns on tablets.

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/app_capability.dart';
import '../models/installed_app.dart';
import '../services/agent_loop_service.dart';
import '../services/app_capability_service.dart';
import '../services/app_inventory_service.dart';
import '../services/recipe_service.dart';
import '../tools/app_skills/app_skill.dart';
import '../widgets/app_button.dart';
import '../widgets/app_card.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/app_text.dart';
import '../widgets/app_text_field.dart';
import '../widgets/responsive_body.dart';
import '../widgets/section_title.dart';

/// Capabilities of one installed app, with run buttons.
class AppCapabilitiesScreen extends StatefulWidget {
  const AppCapabilitiesScreen({
    super.key,
    required this.app,
    required this.inventory,
    required this.capabilities,
    this.agent,
    this.recipes,
  });

  /// The app this screen is about.
  final InstalledApp app;

  /// Inventory used to run curated skills.
  final AppInventoryService inventory;

  /// Capability scanner used for shortcuts and contract actions.
  final AppCapabilityService capabilities;

  /// Agent service for learned-skill replay (optional).
  final AgentLoopService? agent;

  /// Learned recipes (optional).
  final RecipeService? recipes;

  @override
  State<AppCapabilitiesScreen> createState() => _AppCapabilitiesScreenState();
}

class _AppCapabilitiesScreenState extends State<AppCapabilitiesScreen> {
  late final Future<AppCapabilities?> _capsFuture;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _capsFuture = widget.capabilities.capabilitiesFor(widget.app);
  }

  void _say(String message) {
    if (!mounted) return;
    setState(() => _status = message);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Asks for the values one action needs, or returns null when cancelled.
  Future<Map<String, String>?> _askValues(
    String title,
    List<(String, String)> fields,
  ) async {
    if (fields.isEmpty) return const <String, String>{};
    final controllers = <String, TextEditingController>{
      for (final field in fields) field.$1: TextEditingController(),
    };
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: AppText(title, role: AppTextRole.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final field in fields) ...[
              AppTextField(
                controller: controllers[field.$1]!,
                hintText: field.$2,
              ),
              const SizedBox(height: AppSpacing.small),
            ],
          ],
        ),
        actionsPadding: const EdgeInsets.all(AppSpacing.medium),
        actions: [
          AppButton(
            label: 'Cancel',
            isSecondary: true,
            expand: false,
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
          AppButton(
            label: 'Run',
            expand: false,
            onPressed: () => Navigator.of(dialogContext).pop({
              for (final field in fields)
                field.$1: controllers[field.$1]!.text.trim(),
            }),
          ),
        ],
      ),
    );
    for (final controller in controllers.values) {
      controller.dispose();
    }
    return result;
  }

  /// Fields a curated action needs before it can run.
  List<(String, String)> _fieldsForCurated(String action) {
    return switch (action) {
      'search' ||
      'play_search' ||
      'navigate' => [('query', 'What to search for')],
      'send_message' || 'send_text' => [
        ('contactName', 'Who to message'),
        ('text', 'Message text'),
      ],
      'compose' => [
        ('to', 'Email address (optional)'),
        ('subject', 'Subject (optional)'),
        ('body', 'Message (optional)'),
      ],
      'dial' => [('number', 'Phone number')],
      'create_event' => [('title', 'Event name')],
      'open_url' => [('url', 'Website link')],
      _ => const [],
    };
  }

  Future<void> _runCurated(AppSkillAction action) async {
    final values = await _askValues(
      '${widget.app.label}: ${action.description}',
      _fieldsForCurated(action.name),
    );
    if (values == null || !mounted) return;
    final skill = skillForPackage(widget.app.packageName);
    final spec = skill?.buildIntent(
      action.name,
      values,
      widget.app.packageName,
    );
    if (spec == null) {
      _say('Tell me the needed words first.');
      return;
    }
    try {
      await widget.inventory.runSkillIntent(
        action: spec.action,
        uri: spec.uri,
        packageName: spec.packageName,
        type: spec.type,
        componentClass: spec.componentClass,
        extras: spec.extras,
      );
      _say(action.doneMessage);
    } on Object catch (error) {
      _say('That could not open: $error');
    }
  }

  Future<void> _runShortcut(DiscoveredShortcut shortcut) async {
    try {
      final message = await widget.capabilities.runShortcut(
        widget.app.packageName,
        shortcut,
      );
      _say(message);
    } on CapabilityFailure catch (failure) {
      _say(failure.message);
    } on Object catch (error) {
      _say('That could not open: $error');
    }
  }

  Future<void> _runJinnAction(JinnAction action) async {
    if (!action.exported) {
      _say('That action is private in this app, so I cannot run it.');
      return;
    }
    if (action.risky) {
      final ok = await AppConfirmDialog.show(
        context: context,
        title: 'Run this action?',
        message: '${action.displayTitle} in ${widget.app.label}?',
        confirmLabel: 'Run it',
      );
      if (!ok || !mounted) return;
    }
    final values = await _askValues(action.displayTitle, [
      for (final param in action.parameters)
        (
          param.name,
          param.description.isEmpty ? param.name : param.description,
        ),
    ]);
    if (values == null || !mounted) return;
    for (final param in action.parameters) {
      if (param.required && (values[param.name] ?? '').isEmpty) {
        _say('Tell me the ${param.name} first.');
        return;
      }
    }
    try {
      final message = await widget.capabilities.runJinnAction(
        widget.app.packageName,
        action,
        values,
      );
      _say(message);
    } on CapabilityFailure catch (failure) {
      _say(failure.message);
    } on Object catch (error) {
      _say('That could not open: $error');
    }
  }

  Future<void> _replayRecipe(String recipeId) async {
    final agent = widget.agent;
    final recipes = widget.recipes;
    if (agent == null || recipes == null) return;
    final recipe = recipes.recipes
        .where((candidate) => candidate.id == recipeId)
        .firstOrNull;
    if (recipe == null) return;
    final values = <String, String>{};
    for (final name in recipe.parameters) {
      final value = await _askValues('Learned skill value', [(name, name)]);
      if (value == null || !mounted) return;
      values[name] = value[name] ?? '';
    }
    final result = await agent.replayRecipe(recipe, parameters: values);
    _say(result.message);
  }

  @override
  Widget build(BuildContext context) {
    final skill = skillForPackage(widget.app.packageName);
    return AppScaffold(
      title: 'What Jinn can do in ${widget.app.label}',
      body: ResponsiveBody(
        child: FutureBuilder<AppCapabilities?>(
          future: _capsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final caps = snapshot.data;
            final learned = widget.recipes?.forPackage(widget.app.packageName);
            final left = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _actionsCard(skill),
                const SizedBox(height: AppSpacing.large),
                _shortcutsCard(caps),
              ],
            );
            final right = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _contractCard(caps),
                const SizedBox(height: AppSpacing.large),
                _learnedCard(learned),
              ],
            );
            return SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.medium),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppText(
                    widget.app.packageName,
                    role: AppTextRole.caption,
                    useMutedColor: true,
                    textAlign: TextAlign.center,
                  ),
                  if (_status.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.small),
                    AppText(_status, role: AppTextRole.body),
                  ],
                  const SizedBox(height: AppSpacing.medium),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth >= 700) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: left),
                            const SizedBox(width: AppSpacing.large),
                            Expanded(child: right),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          left,
                          const SizedBox(height: AppSpacing.large),
                          right,
                        ],
                      );
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _actionsCard(AppSkill? skill) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle(title: 'Actions'),
          const SizedBox(height: AppSpacing.small),
          if (skill == null)
            const AppText(
              'No verified in-app actions for this app yet. Jinn can only open it.',
              role: AppTextRole.body,
            )
          else
            for (final action in skill.actions) ...[
              ListTile(
                title: AppText(action.description, role: AppTextRole.body),
                subtitle: AppText(
                  action.name,
                  role: AppTextRole.caption,
                  useMutedColor: true,
                ),
                trailing: AppButton(
                  label: 'Run',
                  expand: false,
                  onPressed: () => unawaited(_runCurated(action)),
                ),
              ),
            ],
        ],
      ),
    );
  }

  Widget _shortcutsCard(AppCapabilities? caps) {
    final shortcuts = caps?.shortcuts ?? const <DiscoveredShortcut>[];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle(title: 'Shortcuts'),
          const SizedBox(height: AppSpacing.small),
          if (shortcuts.isEmpty)
            const AppText(
              'This app does not declare any shortcuts.',
              role: AppTextRole.body,
            )
          else
            for (final shortcut in shortcuts)
              ListTile(
                title: AppText(
                  shortcut.displayLabel.isEmpty
                      ? shortcut.id
                      : shortcut.displayLabel,
                  role: AppTextRole.body,
                ),
                subtitle: AppText(
                  !shortcut.enabled
                      ? 'Turned off in the app'
                      : !shortcut.exported
                      ? 'Private to the app'
                      : shortcut.id,
                  role: AppTextRole.caption,
                  useMutedColor: true,
                ),
                trailing: shortcut.enabled && shortcut.exported
                    ? AppButton(
                        label: 'Run',
                        expand: false,
                        onPressed: () => unawaited(_runShortcut(shortcut)),
                      )
                    : null,
              ),
        ],
      ),
    );
  }

  Widget _contractCard(AppCapabilities? caps) {
    final actions = caps?.jinnActions ?? const <JinnAction>[];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle(title: 'Declared actions'),
          const SizedBox(height: AppSpacing.small),
          if (actions.isEmpty)
            const AppText(
              'This app does not declare Jinn actions. (App makers: see docs/JINN_APP_CONTRACT.md.)',
              role: AppTextRole.body,
            )
          else
            for (final action in actions)
              ListTile(
                title: AppText(action.displayTitle, role: AppTextRole.body),
                subtitle: AppText(
                  [
                    action.description,
                    if (action.risky) 'Asks before running',
                    if (!action.exported) 'Private',
                  ].where((part) => part.isNotEmpty).join(' • '),
                  role: AppTextRole.caption,
                  useMutedColor: true,
                ),
                trailing: action.exported
                    ? AppButton(
                        label: 'Run',
                        expand: false,
                        onPressed: () => unawaited(_runJinnAction(action)),
                      )
                    : null,
              ),
        ],
      ),
    );
  }

  Widget _learnedCard(List<dynamic>? learned) {
    final recipes = learned ?? const [];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle(title: 'Learned skills'),
          const SizedBox(height: AppSpacing.small),
          if (recipes.isEmpty)
            const AppText(
              'Nothing learned for this app yet. Teach Jinn by voice: "let me teach you how to …".',
              role: AppTextRole.body,
            )
          else
            for (final recipe in recipes)
              ListTile(
                title: AppText(
                  recipe.taskName.toString(),
                  role: AppTextRole.body,
                ),
                subtitle: AppText(
                  '${recipe.steps.length} steps • app version ${recipe.versionName}',
                  role: AppTextRole.caption,
                  useMutedColor: true,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppButton(
                      label: 'Replay',
                      expand: false,
                      onPressed: () =>
                          unawaited(_replayRecipe(recipe.id.toString())),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded),
                      tooltip: 'Delete learned skill',
                      onPressed: () async {
                        await widget.recipes?.delete(recipe.id.toString());
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
