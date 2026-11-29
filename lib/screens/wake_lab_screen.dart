// What is this file for?
// A debug-only screen for testing the real microphone path: live level,
// detections, the exact keyword lines and a five-second WAV recorder.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../controllers/wake_word_controller.dart';
import '../core/app_theme.dart';
import '../core/wake_constants.dart';
import '../core/wake_keywords.dart';
import '../widgets/app_button.dart';
import '../widgets/app_card.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/app_text.dart';
import '../widgets/section_title.dart';

/// Opens the lab only in debug builds.
class WakeLabScreen extends StatelessWidget {
  const WakeLabScreen({super.key, required this.controller});

  final WakeWordController controller;

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) {
      return const AppScaffold(
        title: wakeLabTitle,
        body: Center(child: AppText('Debug builds only.')),
      );
    }
    return _LabBody(controller: controller);
  }
}

/// Builds the live part of the lab from the controller's notifier.
class _LabBody extends StatelessWidget {
  const _LabBody({required this.controller});

  final WakeWordController controller;

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: wakeLabTitle,
      body: ValueListenableBuilder<WakeLabInfo>(
        valueListenable: controller.lab,
        builder: (context, info, child) => ListView(
          padding: const EdgeInsets.all(AppSpacing.medium),
          children: [
            const AppText(wakeLabNote, role: AppTextRole.caption),
            const SizedBox(height: AppSpacing.large),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionTitle(title: wakeLabLevelLabel),
                  const SizedBox(height: AppSpacing.small),
                  LinearProgressIndicator(value: info.level, minHeight: 12),
                  const SizedBox(height: AppSpacing.medium),
                  AppText(
                    '$wakeLabScoreLabel: '
                    '${info.detectionLevel.toStringAsFixed(4)}',
                  ),
                  const SizedBox(height: AppSpacing.small),
                  AppText('$wakeLabDetectionsLabel: ${info.detections}'),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.large),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionTitle(title: 'Wake name'),
                  DropdownButton<String>(
                    value: info.name,
                    items: wakeNameOptions
                        .map(
                          (name) => DropdownMenuItem<String>(
                            value: name,
                            child: Text(name),
                          ),
                        )
                        .toList(),
                    onChanged: (name) {
                      if (name != null) unawaited(controller.setWakeName(name));
                    },
                  ),
                  const SizedBox(height: AppSpacing.small),
                  const SectionTitle(title: wakeLabSensitivityLabel),
                  Slider(
                    value: info.sensitivity.index.toDouble(),
                    min: 0,
                    max: 2,
                    divisions: 2,
                    label: info.sensitivity.name,
                    onChanged: (value) {
                      final level = WakeSensitivity.values[value.round()];
                      unawaited(controller.setSensitivity(level));
                    },
                  ),
                  AppText(
                    'Boost ${wakeSensitivityLevels[info.sensitivity]!.score}, '
                    'threshold ${wakeSensitivityLevels[info.sensitivity]!.threshold}',
                    role: AppTextRole.caption,
                    useMutedColor: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.large),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionTitle(title: wakeLabKeywordsLabel),
                  for (final line in info.keywords)
                    Padding(
                      padding: const EdgeInsets.only(
                        bottom: AppSpacing.extraSmall,
                      ),
                      child: AppText(
                        line,
                        role: AppTextRole.caption,
                        useMutedColor: true,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.large),
            AppButton(
              label: wakeLabRecordButton,
              isSecondary: true,
              onPressed: () async {
                final path = await controller.recordLabWav();
                if (path != null && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('$wakeLabSaved: $path')),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
