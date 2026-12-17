// What is this file for?
// The hard safety rules for the accessibility agent (Stage 11): apps and
// screens it must refuse, the user-editable deny list, and the local
// audit log. Keep this file boring and strict — every agent action goes
// through these checks first. Nothing here ever leaves the device.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Packages the agent must never touch: banking, UPI/payment, password
/// managers and authenticator apps. Keep in sync with the native list in
/// JinnAccessibilityService.kt.
const Set<String> blockedAppPackages = {
  'com.google.android.apps.nbu.paisa.user', // Google Pay (India)
  'com.google.android.apps.walletnfcrel', // Google Wallet
  'com.phonepe.app',
  'net.one97.paytm',
  'in.npci.bhim',
  'com.keepassdroid',
  'com.x8bit.bitwarden',
  'com.onepassword.android',
  'com.google.android.apps.authenticator2',
  'com.azure.authenticator',
};

/// Settings window classes that mean a security, lock-screen or privacy
/// page. Matching visible text alone is not safe: on tablets the main
/// Settings list keeps "Lock screen" and "Biometrics and security" in its
/// left pane on every page, so text matching would block all of Settings.
const List<String> settingsSecurityActivityWords = [
  'security',
  'privacy',
  'lockscreen',
  'lock_screen',
  'lock-screen',
  'biometric',
  'fingerprint',
  'password',
  'credential',
  'encrypt',
  'simlock',
  'sim_lock',
  'deviceadmin',
  'device_admin',
  'device-admin',
];

/// Screen words that mean payment, PIN or password territory.
const List<String> blockedScreenKeywords = [
  'enter pin',
  'enter otp',
  'password',
  'pay now',
  'buy now',
  'purchase',
  'upi pin',
  'cvv',
];

/// File for the user-editable extra deny list.
const String agentDenyListFileName = 'agent_denied_packages.json';

/// File for the local audit log.
const String auditLogFileName = 'audit_log.json';

/// Stores the user's extra blocked packages (Settings → Learned skills).
class AgentDenyListStore {
  List<String> _denied = const <String>[];

  /// Extra packages the user blocked, on top of [blockedAppPackages].
  List<String> get denied => List.unmodifiable(_denied);

  /// True when [packageName] is blocked by rules or by the user.
  bool isBlocked(String packageName) =>
      blockedAppPackages.contains(packageName) || _denied.contains(packageName);

  /// Loads the saved deny list.
  Future<void> load() async {
    try {
      final folder = await getApplicationSupportDirectory();
      final file = File(p.join(folder.path, agentDenyListFileName));
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is List) {
        _denied = decoded.map((entry) => entry.toString()).toList();
      }
    } on Object {
      // A damaged deny list falls back to the built-in rules only.
    }
  }

  /// Saves the whole deny list (Settings edits it as one text field).
  Future<void> save(List<String> packages) async {
    _denied = packages
        .map((entry) => entry.trim())
        .where((entry) => entry.isNotEmpty)
        .toSet()
        .toList();
    final folder = await getApplicationSupportDirectory();
    final file = File(p.join(folder.path, agentDenyListFileName));
    await file.writeAsString(jsonEncode(_denied), flush: true);
  }
}

/// Why a screen is refused, or null when it may be used. [texts] are the
/// visible screen texts (password field contents are never included by
/// the native side — only the "[password field]" marker).
String? blockedScreenReason({
  required String packageName,
  required String activity,
  required List<String> texts,
  required bool hasPasswordField,
  required AgentDenyListStore denyList,
  List<String> selectedTexts = const [],
}) {
  if (denyList.isBlocked(packageName)) {
    return 'That looks like a banking, payment or credential app, so I will not touch it.';
  }
  if (packageName == 'com.android.settings') {
    // The window class is the reliable signal. On a tablet the left pane
    // also shows these rows on safe pages, so visible text is not enough.
    final activityLower = activity.toLowerCase();
    final selectedSecurity = selectedTexts.any((text) {
      final lower = text.toLowerCase();
      return lower.contains('security') ||
          lower.contains('lock screen') ||
          lower.contains('lockscreen');
    });
    if (selectedSecurity ||
        settingsSecurityActivityWords.any(activityLower.contains)) {
      return 'That is a security or lock-screen settings screen, so I stopped.';
    }
  }
  final haystack = '${activity.toLowerCase()} ${texts.join(' ').toLowerCase()}';
  if (hasPasswordField) {
    return 'That screen has a password field, so I stopped.';
  }
  for (final keyword in blockedScreenKeywords) {
    if (haystack.contains(keyword)) {
      return 'That screen mentions a password, PIN or payment, so I stopped.';
    }
  }
  return null;
}

/// Words that mean an agent action needs the user to confirm first.
bool isRiskyActionText(String text) {
  final lower = text.toLowerCase();
  const riskyWords = [
    'send',
    'post',
    'delete',
    'pay',
    'buy',
    'purchase',
    'allow',
    'install',
    'uninstall',
    'confirm',
    'ok',
  ];
  return riskyWords.any((word) => lower.contains(word));
}

/// One local audit record. Typed secrets are never stored here.
class AuditEntry {
  const AuditEntry({
    required this.timeMs,
    required this.app,
    required this.rung,
    required this.actions,
    required this.result,
  });

  /// When it happened (epoch millis).
  final int timeMs;

  /// App label or package acted in.
  final String app;

  /// Capability-ladder rung used (2, 3, 4 or 5).
  final int rung;

  /// Short action summaries (no typed secrets).
  final List<String> actions;

  /// Outcome, for example success, failed, blocked, stopped.
  final String result;

  factory AuditEntry.fromJson(Map<dynamic, dynamic> json) {
    final actions = <String>[];
    final raw = json['actions'];
    if (raw is List) actions.addAll(raw.map((e) => e.toString()));
    return AuditEntry(
      timeMs: json['timeMs'] is num ? (json['timeMs'] as num).toInt() : 0,
      app: json['app']?.toString() ?? '',
      rung: json['rung'] is num ? (json['rung'] as num).toInt() : 0,
      actions: actions,
      result: json['result']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'timeMs': timeMs,
    'app': app,
    'rung': rung,
    'actions': actions,
    'result': result,
  };

  /// One readable line for the Settings audit view.
  String describe() {
    final when = DateTime.fromMillisecondsSinceEpoch(timeMs);
    final hh = when.hour.toString().padLeft(2, '0');
    final mm = when.minute.toString().padLeft(2, '0');
    final date = '${when.day}/${when.month} $hh:$mm';
    return '$date • $app • rung $rung • $result'
        '${actions.isEmpty ? '' : ' • ${actions.join(', ')}'}';
  }
}

/// Append-only local audit log (capped), viewable and clearable.
class AuditLogService {
  final List<AuditEntry> _entries = <AuditEntry>[];
  bool _loaded = false;

  /// All entries, newest first.
  List<AuditEntry> get entries => List.unmodifiable(_entries.reversed);

  /// Loads the saved log once.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final folder = await getApplicationSupportDirectory();
      final file = File(p.join(folder.path, auditLogFileName));
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is List) {
        for (final row in decoded) {
          if (row is Map) _entries.add(AuditEntry.fromJson(row));
        }
      }
    } on Object {
      // A damaged log starts empty rather than blocking the app.
    }
  }

  /// Appends one entry and persists (keeping the newest 200).
  Future<void> append(AuditEntry entry) async {
    _entries.add(entry);
    while (_entries.length > 200) {
      _entries.removeAt(0);
    }
    await _save();
  }

  /// Deletes the whole log.
  Future<void> clear() async {
    _entries.clear();
    await _save();
  }

  Future<void> _save() async {
    try {
      final folder = await getApplicationSupportDirectory();
      final file = File(p.join(folder.path, auditLogFileName));
      await file.writeAsString(
        jsonEncode(_entries.map((entry) => entry.toJson()).toList()),
        flush: true,
      );
    } on Object {
      // Logging is best effort; the run already happened.
    }
  }
}
