// What is this file for?
// The big round microphone button that is the main action of the home screen.

import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../core/responsive.dart';

/// Shows a large circular microphone button with a touch ripple. While the
/// ending pause builds, a ring fills around the button to show the command
/// is about to send on its own.
class MicrophoneButton extends StatelessWidget {
  const MicrophoneButton({
    super.key,
    required this.onPressed,
    this.isListening = false,
    this.semanticLabel = microphoneButtonLabel,
    this.silenceProgress = 0,
  });

  /// What happens when the user taps the microphone.
  final VoidCallback onPressed;

  /// When true, the button turns into a stop button with a red color.
  final bool isListening;

  /// Words read by a screen reader for the current button state.
  final String semanticLabel;

  /// How much of the ending pause has passed, 0 to 1 while listening.
  final double silenceProgress;

  /// Builds the circle using sizes that fit phones and tablets.
  @override
  Widget build(BuildContext context) {
    final double buttonSize = Responsive.value(
      context,
      phone: AppSizes.microphoneButtonPhone,
      tablet: AppSizes.microphoneButtonTablet,
    );
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final Color backgroundColor = isListening
        ? colorScheme.error
        : colorScheme.primary;
    final Color iconColor = isListening
        ? colorScheme.onError
        : colorScheme.onPrimary;

    final double ringProgress = silenceProgress.clamp(0.0, 1.0).toDouble();
    return Semantics(
      button: true,
      label: semanticLabel,
      child: SizedBox(
        width: buttonSize + 16,
        height: buttonSize + 16,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (isListening && ringProgress > 0)
              SizedBox(
                width: buttonSize + 12,
                height: buttonSize + 12,
                child: CircularProgressIndicator(
                  value: ringProgress,
                  strokeWidth: 3,
                  color: colorScheme.error,
                ),
              ),
            SizedBox(
              width: buttonSize,
              height: buttonSize,
              child: Material(
                color: backgroundColor,
                elevation: AppSizes.microphoneElevation,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onPressed,
                  child: Icon(
                    isListening ? Icons.stop_rounded : Icons.mic_rounded,
                    color: iconColor,
                    size: buttonSize * AppSizes.microphoneIconFraction,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
