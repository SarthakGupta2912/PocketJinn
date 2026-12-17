// What is this file for?
// A small ask-for-text dialog that owns its text controllers. The
// controllers must live until the dialog is fully closed, not just until
// showDialog() returns, or debug builds trip a framework assertion while
// the closing animation still builds the text field.

import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import 'app_button.dart';
import 'app_text.dart';
import 'app_text_field.dart';

/// One text box inside an [AppPromptDialog].
class AppPromptField {
  const AppPromptField({required this.key, required this.hint});

  /// Name used to look up this field's answer in the result map.
  final String key;

  /// Grey helper text shown while the box is empty.
  final String hint;
}

/// Asks the user for one or more text values.
///
/// Returns a map of field keys to trimmed text, or null when cancelled.
class AppPromptDialog extends StatefulWidget {
  const AppPromptDialog({
    super.key,
    required this.title,
    required this.fields,
    this.message,
    this.confirmLabel = 'OK',
  });

  /// Dialog heading.
  final String title;

  /// Optional sentence shown above the fields.
  final String? message;

  /// The text boxes to show, in order.
  final List<AppPromptField> fields;

  /// Text on the main button.
  final String confirmLabel;

  @override
  State<AppPromptDialog> createState() => _AppPromptDialogState();
}

class _AppPromptDialogState extends State<AppPromptDialog> {
  late final Map<String, TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = {
      for (final field in widget.fields) field.key: TextEditingController(),
    };
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: AppText(widget.title, role: AppTextRole.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.message != null) ...[
            AppText(widget.message!, role: AppTextRole.body),
            const SizedBox(height: AppSpacing.small),
          ],
          for (final field in widget.fields) ...[
            AppTextField(
              controller: _controllers[field.key]!,
              hintText: field.hint,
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
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppButton(
          label: widget.confirmLabel,
          expand: false,
          onPressed: () => Navigator.of(context).pop({
            for (final field in widget.fields)
              field.key: _controllers[field.key]!.text.trim(),
          }),
        ),
      ],
    );
  }
}
