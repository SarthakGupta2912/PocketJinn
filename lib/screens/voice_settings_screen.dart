// What is this file for?
// Lets the owner pick a voice, speed, language and personality, prepare the
// offline model, and hear ten sample sentences with one tap.

import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/personality_constants.dart';
import '../services/tts_service.dart';
import '../widgets/app_button.dart';
import '../widgets/app_card.dart';
import '../widgets/app_dropdown.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/app_text.dart';

/// Screen for voice output and Jinn's reply style.
class VoiceSettingsScreen extends StatefulWidget {
  const VoiceSettingsScreen({super.key, required this.ttsService});

  /// The one speech service shared with the rest of the app.
  final TtsService ttsService;

  @override
  State<VoiceSettingsScreen> createState() => _VoiceSettingsScreenState();
}

class _VoiceSettingsScreenState extends State<VoiceSettingsScreen> {
  bool _preparing = false;
  int _progress = 0;
  String _status = '';
  bool _testing = false;
  int _testIndex = 0;

  @override
  void initState() {
    super.initState();
    widget.ttsService.loadSettings().then((_) {
      if (mounted) setState(() {});
    });
  }

  /// Prepares the selected engine and shows download progress.
  Future<void> _prepareVoice() async {
    if (_preparing) return;
    setState(() {
      _preparing = true;
      _progress = 0;
      _status = 'Preparing voice...';
    });
    final ready = await widget.ttsService.prepare(
      onProgress: (percent) {
        if (mounted) setState(() => _progress = percent);
      },
    );
    if (!mounted) return;
    setState(() {
      _preparing = false;
      _status = ready
          ? 'Ready: ${widget.ttsService.activeEngineName}'
          : 'Offline voice not ready. Using Android text to speech.';
    });
  }

  /// Speaks all ten sample lines, one after the other.
  Future<void> _runVoiceTest() async {
    if (_testing) return;
    setState(() {
      _testing = true;
      _testIndex = 0;
      _status = 'Voice test started.';
    });

    for (var index = 0; index < voiceTestSentences.length; index++) {
      if (!mounted) return;
      setState(() => _testIndex = index + 1);
      await widget.ttsService.speak(voiceTestSentences[index]);

      // Wait for this sentence to finish before starting the next one.
      var waited = 0;
      while (widget.ttsService.isSpeaking && waited < 150) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        waited++;
      }
    }
    if (!mounted) return;
    setState(() {
      _testing = false;
      _status = 'Voice test finished (${voiceTestSentences.length} lines).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final TtsSettings settings = widget.ttsService.settings;

    return AppScaffold(
      title: 'Voice & personality',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.medium),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const AppText('Voice', role: AppTextRole.title),
                  const SizedBox(height: AppSpacing.medium),
                  AppDropdown<String>(
                    label: 'Voice engine',
                    value: ttsVoiceLabel(settings.voice),
                    items: [
                      for (final voice in TtsVoice.values) ttsVoiceLabel(voice),
                    ],
                    onChanged: (label) {
                      final chosen = TtsVoice.values.firstWhere(
                        (voice) => ttsVoiceLabel(voice) == label,
                      );
                      widget.ttsService.setVoice(chosen);
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: AppSpacing.medium),
                  AppDropdown<String>(
                    label: 'Language',
                    value: ttsLanguageLabel(settings.language),
                    items: [
                      for (final language in TtsLanguage.values)
                        ttsLanguageLabel(language),
                    ],
                    onChanged: (label) {
                      final chosen = TtsLanguage.values.firstWhere(
                        (language) => ttsLanguageLabel(language) == label,
                      );
                      widget.ttsService.setLanguage(chosen);
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: AppSpacing.medium),
                  AppText(
                    'Speed: ${settings.speed.toStringAsFixed(1)}x',
                    role: AppTextRole.caption,
                  ),
                  Slider(
                    value: settings.speed,
                    min: 0.5,
                    max: 2.0,
                    divisions: 15,
                    label: '${settings.speed.toStringAsFixed(1)}x',
                    onChanged: (value) {
                      widget.ttsService.setSpeed(value);
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: AppSpacing.small),
                  AppButton(
                    label: 'Prepare this voice',
                    icon: Icons.download_outlined,
                    isLoading: _preparing,
                    onPressed: _prepareVoice,
                  ),
                  if (_preparing) ...<Widget>[
                    const SizedBox(height: AppSpacing.small),
                    LinearProgressIndicator(value: _progress / 100),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.medium),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const AppText('Personality', role: AppTextRole.title),
                  const SizedBox(height: AppSpacing.medium),
                  AppDropdown<String>(
                    label: 'Reply style',
                    value: settings.personality.label,
                    items: [
                      for (final level in PersonalityLevel.values) level.label,
                    ],
                    onChanged: (label) {
                      final chosen = PersonalityLevel.values.firstWhere(
                        (level) => level.label == label,
                      );
                      widget.ttsService.setPersonality(chosen);
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: AppSpacing.small),
                  const AppText(
                    'Jinn stays brief: two short sentences for actions, '
                    'four for answers. Replies change with the style you pick.',
                    role: AppTextRole.caption,
                    useMutedColor: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.medium),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const AppText('Voice test', role: AppTextRole.title),
                  const SizedBox(height: AppSpacing.small),
                  const AppText(
                    'Speaks ten short lines in English, Hindi and Hinglish.',
                    role: AppTextRole.caption,
                    useMutedColor: true,
                  ),
                  const SizedBox(height: AppSpacing.medium),
                  AppButton(
                    label: _testing
                        ? 'Testing $_testIndex of ${voiceTestSentences.length}'
                        : 'Voice test',
                    icon: Icons.volume_up_outlined,
                    isLoading: _testing,
                    onPressed: _runVoiceTest,
                  ),
                  if (_status.isNotEmpty) ...<Widget>[
                    const SizedBox(height: AppSpacing.small),
                    AppText(_status, role: AppTextRole.caption),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
