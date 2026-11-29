// What is this file for?
// A short, honest help screen that opens the Android pages which keep the
// offline wake listener running: notifications, battery and auto-start.
import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/wake_constants.dart';
import '../services/keep_alive_service.dart';
import '../widgets/app_button.dart';
import '../widgets/app_card.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/app_text.dart';
import '../widgets/responsive_body.dart';
import '../widgets/section_title.dart';

/// Shows the three phone settings that help the wake listener stay alive.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

/// Checks the battery setting and opens the matching Android pages.
class _OnboardingScreenState extends State<OnboardingScreen>
    with WidgetsBindingObserver {
  final KeepAliveService _service = KeepAliveService();
  bool _batteryIgnored = false;
  bool _overlayEnabled = false;
  bool _canDrawOverlay = true;
  bool _isBusy = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshBattery());
    unawaited(_refreshOverlay());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Refreshes the battery answer when the user comes back from a page.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshBattery());
      unawaited(_refreshOverlay());
    }
  }

  /// Builds the help cards and the done button.
  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: onboardingTitle,
      body: ResponsiveBody(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(
            top: AppSpacing.small,
            bottom: AppSpacing.extraLarge,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    AppText(onboardingIntro, role: AppTextRole.body),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.large),
              _buildNotificationCard(),
              const SizedBox(height: AppSpacing.large),
              _buildBatteryCard(),
              const SizedBox(height: AppSpacing.large),
              _buildAutoStartCard(),
              const SizedBox(height: AppSpacing.large),
              _buildOverlayCard(),
              const SizedBox(height: AppSpacing.large),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const AppText(
                      onboardingHonestNote,
                      role: AppTextRole.caption,
                      useMutedColor: true,
                    ),
                    const SizedBox(height: AppSpacing.medium),
                    AppButton(
                      label: onboardingOpenAppInfoButton,
                      isSecondary: true,
                      onPressed: _isBusy ? null : _openAppInfo,
                    ),
                  ],
                ),
              ),
              if (_status.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.medium),
                AppText(
                  _status,
                  role: AppTextRole.caption,
                  useMutedColor: true,
                ),
              ],
              const SizedBox(height: AppSpacing.large),
              AppButton(
                label: onboardingDoneButton,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Notification permission card.
  Widget _buildNotificationCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle(title: onboardingNotificationsTitle),
          const SizedBox(height: AppSpacing.small),
          const AppText(
            onboardingNotificationsNote,
            role: AppTextRole.caption,
            useMutedColor: true,
          ),
          const SizedBox(height: AppSpacing.medium),
          AppButton(
            label: onboardingAllowNotificationsButton,
            isSecondary: true,
            onPressed: _isBusy ? null : _allowNotifications,
          ),
        ],
      ),
    );
  }

  /// Battery optimisation card.
  Widget _buildBatteryCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle(title: onboardingBatteryTitle),
          const SizedBox(height: AppSpacing.small),
          const AppText(
            onboardingBatteryNote,
            role: AppTextRole.caption,
            useMutedColor: true,
          ),
          const SizedBox(height: AppSpacing.small),
          AppText(
            _batteryIgnored
                ? onboardingBatteryAlreadyAllowed
                : onboardingBatteryStillOn,
            role: AppTextRole.caption,
            useMutedColor: !_batteryIgnored,
          ),
          const SizedBox(height: AppSpacing.medium),
          AppButton(
            label: onboardingOpenBatteryButton,
            isSecondary: true,
            onPressed: _isBusy ? null : _openBattery,
          ),
        ],
      ),
    );
  }

  /// Manufacturer auto-start card.
  Widget _buildAutoStartCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle(title: onboardingAutoStartTitle),
          const SizedBox(height: AppSpacing.small),
          const AppText(
            onboardingAutoStartNote,
            role: AppTextRole.caption,
            useMutedColor: true,
          ),
          const SizedBox(height: AppSpacing.medium),
          AppButton(
            label: onboardingOpenAutoStartButton,
            isSecondary: true,
            onPressed: _isBusy ? null : _openAutoStart,
          ),
        ],
      ),
    );
  }

  /// Floating button and Quick Settings tile card.
  Widget _buildOverlayCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle(title: onboardingOverlayTitle),
          const SizedBox(height: AppSpacing.small),
          const AppText(
            onboardingOverlayNote,
            role: AppTextRole.caption,
            useMutedColor: true,
          ),
          const SizedBox(height: AppSpacing.small),
          const AppText(
            onboardingTileNote,
            role: AppTextRole.caption,
            useMutedColor: true,
          ),
          Switch(
            value: _overlayEnabled,
            onChanged: _isBusy
                ? null
                : (value) => unawaited(_toggleOverlay(value)),
          ),
          if (!_canDrawOverlay) ...[
            const SizedBox(height: AppSpacing.small),
            const AppText(
              onboardingOverlayBlocked,
              role: AppTextRole.caption,
              useMutedColor: true,
            ),
            const SizedBox(height: AppSpacing.small),
            AppButton(
              label: 'Open overlay settings',
              isSecondary: true,
              onPressed: () => unawaited(_service.openPage('overlay')),
            ),
          ],
        ],
      ),
    );
  }

  /// Reads the floating-button state.
  Future<void> _refreshOverlay() async {
    final enabled = await _service.isOverlayEnabled();
    final allowed = await _service.canDrawOverlay();
    if (!mounted) return;
    setState(() {
      _overlayEnabled = enabled;
      _canDrawOverlay = allowed;
    });
  }

  /// Turns the floating button on, asking for permission when needed.
  Future<void> _toggleOverlay(bool value) async {
    if (value && !_canDrawOverlay) {
      await _service.openPage('overlay');
      return;
    }
    final saved = await _service.setOverlayEnabled(value);
    if (!mounted) return;
    setState(() => _overlayEnabled = saved);
  }

  /// Asks Android for notification access.
  Future<void> _allowNotifications() async {
    setState(() => _isBusy = true);
    final allowed = await _service.requestNotificationPermission();
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _status = allowed
          ? onboardingNotificationAllowed
          : onboardingNotificationBlocked;
    });
  }

  /// Opens the battery exemption page.
  Future<void> _openBattery() async {
    final opened = await _service.openPage('battery');
    if (!mounted) return;
    setState(
      () => _status = opened ? onboardingActionOpened : onboardingActionFailed,
    );
  }

  /// Opens the manufacturer auto-start page.
  Future<void> _openAutoStart() async {
    final opened = await _service.openPage('autoStart');
    if (!mounted) return;
    setState(
      () => _status = opened ? onboardingActionOpened : onboardingActionFailed,
    );
  }

  /// Opens this app's information page as a safe fallback.
  Future<void> _openAppInfo() async {
    final opened = await _service.openPage('appDetails');
    if (!mounted) return;
    setState(
      () => _status = opened ? onboardingActionOpened : onboardingActionFailed,
    );
  }

  /// Reads whether battery optimisation is already off.
  Future<void> _refreshBattery() async {
    final ignored = await _service.isIgnoringBatteryOptimizations();
    if (!mounted) return;
    setState(() => _batteryIgnored = ignored);
  }
}
