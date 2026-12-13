// What is this file for?
// The home-screen card that turns the offline "Hey Jinn" wake word on or off
// and shows what the detector is doing.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../controllers/wake_word_controller.dart';
import '../core/app_theme.dart';
import '../core/wake_constants.dart';
import '../core/wake_keywords.dart';
import '../screens/wake_lab_screen.dart';
import 'app_card.dart';
import 'app_text.dart';
import 'section_title.dart';

/// Shows the wake-word switch, its current state and a short explanation.
class WakeWordCard extends StatelessWidget {
  const WakeWordCard({super.key, required this.controller});

  /// The detector owned by the home screen.
  final WakeWordController controller;

  /// Builds the card with the switch and the live status line.
  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle(title: wakeTitle),
          const SizedBox(height: AppSpacing.small),
          Row(
            children: [
              const Expanded(
                child: AppText(wakeToggleLabel, role: AppTextRole.body),
              ),
              Switch(
                value: controller.isEnabled,
                onChanged: controller.isBusy
                    ? null
                    : (value) => unawaited(controller.toggle(value)),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.small),
          Row(
            children: [
              const AppText('Wake name', role: AppTextRole.caption),
              const SizedBox(width: AppSpacing.medium),
              DropdownButton<String>(
                value: controller.wakeName,
                items: wakeNameOptions
                    .map(
                      (name) => DropdownMenuItem<String>(
                        value: name,
                        child: Text(name),
                      ),
                    )
                    .toList(),
                onChanged: controller.isBusy
                    ? null
                    : (name) {
                        if (name != null) {
                          unawaited(controller.setWakeName(name));
                        }
                      },
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.small),
          Row(
            children: [
              const AppText('Sensitivity', role: AppTextRole.caption),
              const SizedBox(width: AppSpacing.medium),
              Expanded(
                child: Slider(
                  value: controller.sensitivity.index.toDouble(),
                  min: 0,
                  max: 2,
                  divisions: 2,
                  label: controller.sensitivity.name,
                  onChanged: controller.isBusy
                      ? null
                      : (value) => unawaited(
                          controller.setSensitivity(
                            WakeSensitivity.values[value.round()],
                          ),
                        ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.extraSmall),
          const AppText(
            wakeSensitivityHint,
            role: AppTextRole.caption,
            useMutedColor: true,
          ),
          const SizedBox(height: AppSpacing.extraSmall),
          AppText(controller.statusLine, role: AppTextRole.body),
          const SizedBox(height: AppSpacing.extraSmall),
          AppText(
            controller.message,
            role: AppTextRole.caption,
            useMutedColor: true,
          ),
          const SizedBox(height: AppSpacing.small),
          const AppText(
            wakeNote,
            role: AppTextRole.caption,
            useMutedColor: true,
          ),
          if (kDebugMode) ...[
            const SizedBox(height: AppSpacing.small),
            TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => WakeLabScreen(controller: controller),
                ),
              ),
              child: const Text('Open $wakeLabTitle'),
            ),
          ],
        ],
      ),
    );
  }
}
