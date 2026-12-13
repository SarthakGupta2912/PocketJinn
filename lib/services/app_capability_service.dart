// What is this file for?
// Rung 2 of the capability ladder: reads what one installed app declares
// it can do (exported activities/intent filters, static shortcuts, Jinn
// App Contract actions), caches it per package keyed by the app's
// version, and runs discovered shortcuts/actions through documented
// intents only. Non-exported targets are never run.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/constants.dart';
import '../models/app_capability.dart';
import '../models/installed_app.dart';
import 'app_inventory_service.dart';

/// Cache file for all scanned packages, app-private storage only.
const String appCapabilitiesCacheFileName = 'app_capabilities_cache.json';

/// Reads and runs discovered app capabilities (Rung 2).
class AppCapabilityService extends ChangeNotifier {
  AppCapabilityService({required this.inventory, MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(appInventoryChannelName);

  /// The Stage 10 inventory this service reads package facts from.
  final AppInventoryService inventory;

  final MethodChannel _channel;
  final Map<String, AppCapabilities> _cache = <String, AppCapabilities>{};
  final Map<String, Future<AppCapabilities?>> _scanFlights =
      <String, Future<AppCapabilities?>>{};
  bool _initialized = false;
  bool _disposed = false;

  /// Cached capabilities by package name (unmodifiable view).
  Map<String, AppCapabilities> get cachedCapabilities =>
      Map.unmodifiable(_cache);

  /// Loads the on-disk cache so the first lookups are instant.
  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _initialized = true;
    try {
      final folder = await getApplicationSupportDirectory();
      final file = File(p.join(folder.path, appCapabilitiesCacheFileName));
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            if (entry.value is Map) {
              final caps = AppCapabilities.fromJson(entry.value as Map);
              if (caps.packageName.isNotEmpty) _cache[caps.packageName] = caps;
            }
          }
        }
      }
    } on Object {
      // A damaged cache must never block the app; scans refill it.
    }
    _notify();
  }

  /// Capabilities for one app: cache when its version still matches the
  /// inventory entry, otherwise ask Android and refresh the cache.
  Future<AppCapabilities?> capabilitiesFor(InstalledApp app) async {
    final cached = _cache[app.packageName];
    if (cached != null &&
        cached.versionName == app.versionName &&
        cached.lastUpdateTimeMs == app.lastUpdateTime.millisecondsSinceEpoch) {
      return cached;
    }
    final running = _scanFlights[app.packageName];
    if (running != null) return running;
    late final Future<AppCapabilities?> future;
    future = _scan(app).whenComplete(() {
      if (identical(_scanFlights[app.packageName], future)) {
        _scanFlights.remove(app.packageName);
      }
    });
    _scanFlights[app.packageName] = future;
    return future;
  }

  Future<AppCapabilities?> _scan(InstalledApp app) async {
    try {
      final row = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'scanAppCapabilities',
        {'packageName': app.packageName},
      );
      if (row == null) return null;
      final caps = AppCapabilities.fromJson(row);
      _cache[caps.packageName] = caps;
      await _saveCache();
      _notify();
      return caps;
    } on Object catch (error) {
      if (kDebugMode) debugPrint('Capability scan failed: $error');
      return _cache[app.packageName];
    }
  }

  /// Drops one package (call after uninstall) and persists the cache.
  Future<void> forgetPackage(String packageName) async {
    if (_cache.remove(packageName) == null) return;
    await _saveCache();
    _notify();
  }

  /// Runs one discovered static shortcut through its declared intent.
  /// Throws a [CapabilityFailure] with a spoken-style message when the
  /// shortcut is disabled or its target is not exported.
  Future<String> runShortcut(
    String packageName,
    DiscoveredShortcut shortcut,
  ) async {
    if (!shortcut.enabled) {
      throw CapabilityFailure(
        '${shortcut.displayLabel} is currently turned off in that app.',
      );
    }
    if (!shortcut.exported) {
      throw CapabilityFailure(
        'That part of the app is private, so I cannot run it.',
      );
    }
    final action = shortcut.intentAction.isEmpty
        ? 'android.intent.action.MAIN'
        : shortcut.intentAction;
    return inventory.runSkillIntent(
      action: action,
      uri: shortcut.intentData.isEmpty ? null : shortcut.intentData,
      packageName: shortcut.targetPackage.isEmpty
          ? packageName
          : shortcut.targetPackage,
      componentClass: shortcut.targetClass.isEmpty
          ? null
          : shortcut.targetClass,
    );
  }

  /// Runs one Jinn App Contract action: fills the URI template and typed
  /// extras from [parameters] (values already validated by the caller).
  Future<String> runJinnAction(
    String packageName,
    JinnAction action,
    Map<String, Object?> parameters,
  ) async {
    if (!action.exported) {
      throw CapabilityFailure(
        'That action in this app is private, so I cannot run it.',
      );
    }
    final intent = action.intent;
    var uri = intent.data;
    parameters.forEach((name, value) {
      uri = uri.replaceAll('{$name}', Uri.encodeQueryComponent('$value'));
    });
    final extras = <String, Object?>{};
    for (final extra in intent.extras) {
      if (extra.value.isNotEmpty) {
        extras[extra.name] = _typedValue(extra.value, extra.type);
        continue;
      }
      final value = parameters[extra.from];
      if (value == null) continue;
      extras[extra.name] = _typedValue(value, extra.type);
    }
    return inventory.runSkillIntent(
      action: intent.action.isEmpty
          ? 'android.intent.action.VIEW'
          : intent.action,
      uri: uri.isEmpty ? null : uri,
      packageName: intent.targetPackage.isEmpty
          ? packageName
          : intent.targetPackage,
      type: intent.type.isEmpty ? null : intent.type,
      componentClass: intent.targetClass.isEmpty ? null : intent.targetClass,
      extras: extras,
    );
  }

  /// Converts a parameter value to the declared extra type.
  Object _typedValue(Object value, String type) {
    return switch (type) {
      'int' =>
        value is num
            ? value.toInt()
            : int.tryParse(value.toString()) ?? value.toString(),
      'long' =>
        value is num
            ? value.toInt()
            : int.tryParse(value.toString()) ?? value.toString(),
      'bool' =>
        value is bool ? value : value.toString().toLowerCase() == 'true',
      'double' =>
        value is num
            ? value.toDouble()
            : double.tryParse(value.toString()) ?? value.toString(),
      _ => value.toString(),
    };
  }

  Future<void> _saveCache() async {
    try {
      final folder = await getApplicationSupportDirectory();
      final file = File(p.join(folder.path, appCapabilitiesCacheFileName));
      final payload = <String, dynamic>{
        for (final entry in _cache.entries) entry.key: entry.value.toJson(),
      };
      await file.writeAsString(jsonEncode(payload), flush: true);
    } on Object {
      // Caching is best effort; the in-memory map stays correct.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}

/// A capability that cannot run, with a message safe to speak.
class CapabilityFailure implements Exception {
  const CapabilityFailure(this.message);

  /// Short spoken-style explanation.
  final String message;

  @override
  String toString() => message;
}
