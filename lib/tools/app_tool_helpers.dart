// What is this file for?
// Small shared helpers for the app tools: reading arguments, resolving a
// spoken name against the inventory, and formatting dates and sizes for
// speech. Keeping them here means every app tool answers the same way.

import '../models/installed_app.dart';
import '../services/app_inventory_service.dart';

/// Reads a trimmed string argument, or an empty string.
String appStringArg(Map<String, dynamic> arguments, String key) {
  final value = arguments[key];
  return value is String ? value.trim() : '';
}

/// Reads an integer argument with a fallback.
int appIntArg(Map<String, dynamic> arguments, String key, int fallback) {
  final value = arguments[key];
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

/// How a spoken app name resolved against the inventory.
class AppResolution {
  const AppResolution({
    required this.candidates,
    this.app,
    this.ambiguous = false,
  });

  /// Ranked matches (may be empty).
  final List<AppCandidate> candidates;

  /// The one clear winner when there is one.
  final InstalledApp? app;

  /// True when two or more close matches need the user to choose.
  final bool ambiguous;

  /// True when nothing matched well enough.
  bool get notFound => app == null && !ambiguous;
}

/// True when the top two matches are both confident and nearly tied, the
/// WhatsApp vs WhatsApp Business case. An exact full-name score (1.0) is
/// never ambiguous: saying the exact label picks that app.
bool isAmbiguousMatch(List<AppCandidate> candidates) {
  if (candidates.length < 2) return false;
  final first = candidates.first;
  final second = candidates[1];
  if (first.score >= 0.999) return false;
  return first.score >= appConfidentScore &&
      second.score >= appConfidentScore &&
      first.score - second.score < 0.15;
}

/// Resolves a spoken name to one app, a choice, or nothing.
Future<AppResolution> resolveSpokenApp(
  AppInventoryService inventory,
  String spokenName,
) async {
  await inventory.ensureApps();
  final candidates = await inventory.findAppsByName(spokenName);
  if (candidates.isEmpty || candidates.first.score < appConfidentScore) {
    return AppResolution(candidates: candidates);
  }
  if (isAmbiguousMatch(candidates)) {
    return AppResolution(candidates: candidates, ambiguous: true);
  }
  return AppResolution(candidates: candidates, app: candidates.first.app);
}

/// The shared "make sure the inventory is loaded" error result.
Map<String, dynamic> inventoryNotReady() {
  return const {
    'status': 'error',
    'message': 'I am still reading your apps. Please ask again in a moment.',
  };
}

/// Asks which of the close matches the user meant.
String ambiguousMessage(List<AppCandidate> candidates) {
  final names = candidates.take(2).map((c) => c.app.label).join(' or ');
  return 'Which one: $names?';
}

/// Short spoken date like "5 Jan 2026", or "an unknown date" for epoch 0.
String formatAppDate(DateTime time) {
  if (time.year <= 1970) return 'an unknown date';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${time.day} ${months[time.month - 1]} ${time.year}';
}

/// Human size for speech: "about 85 MB", or empty when unknown.
String humanSize(int bytes) {
  if (bytes <= 0) return '';
  final mb = bytes / (1024 * 1024);
  if (mb >= 1024) return 'about ${(mb / 1024).toStringAsFixed(1)} GB';
  return 'about ${mb.toStringAsFixed(0)} MB';
}

/// Joins names the spoken way: "A, B and C".
String joinSpokenNames(List<String> names) {
  if (names.isEmpty) return '';
  if (names.length == 1) return names.first;
  if (names.length == 2) return '${names[0]} and ${names[1]}';
  return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
}
