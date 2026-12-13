// What is this file for?
// Learns the launchable apps on this phone, caches them in app-private
// storage, searches them by spoken name (Hindi/Hinglish included, reusing
// the contact matcher's transliteration and sound scoring), and keeps the
// list fresh when packages change or the app returns to the foreground.
// Nothing here ever leaves the device.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/app_aliases.dart';
import '../core/app_categories.dart';
import '../core/constants.dart';
import '../models/installed_app.dart';
import 'name_matcher.dart';

/// Cache file names, all inside app-private support storage.
const String appInventoryCacheFileName = 'app_inventory_cache.json';
const String appAliasesFileName = 'app_aliases.json';
const String appCategoryPreferencesFileName = 'app_category_preferences.json';

/// Scores at or above this are treated as a real spoken match.
const double appMatchThreshold = 0.55;

/// Scores at or above this are confident enough to act without asking.
const double appConfidentScore = 0.80;

/// Slow-scan hint appears only after this long, per the stage plan.
const Duration appReadingHintAfter = Duration(milliseconds: 500);

/// Foreground returns rescan at most this often.
const Duration appForegroundRescanAge = Duration(seconds: 30);

/// Reads, caches and searches the installed launchable apps.
class AppInventoryService extends ChangeNotifier with WidgetsBindingObserver {
  AppInventoryService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(appInventoryChannelName);

  final MethodChannel _channel;
  final List<InstalledApp> _apps = <InstalledApp>[];
  final Map<String, Uint8List> _iconCache = <String, Uint8List>{};
  final Map<String, String> _latinLabelCache = <String, String>{};
  final Map<String, String> _userAliases = <String, String>{};
  final Map<String, String> _categoryPreferences = <String, String>{};
  Future<List<InstalledApp>>? _scanFuture;
  DateTime? _updatedAt;
  bool _initialized = false;
  bool _disposed = false;

  /// True only while a scan has already taken longer than 500 ms, so the
  /// "Reading your apps..." hint never flashes on a fast device.
  final ValueNotifier<bool> isReadingApps = ValueNotifier<bool>(false);

  /// The current inventory, newest knowledge first (unsorted copy).
  List<InstalledApp> get apps => List<InstalledApp>.unmodifiable(_apps);

  /// How many launchable apps are known right now.
  int get count => _apps.length;

  /// When the inventory was last confirmed against the phone.
  DateTime? get updatedAt => _updatedAt;

  /// True once initialize() has loaded the cache or finished a scan.
  bool get isReady => _updatedAt != null;

  /// User-taught spoken aliases: alias words to package name.
  Map<String, String> get userAliases => Map.unmodifiable(_userAliases);

  /// Scans now if nothing is known yet; otherwise returns the cache.
  Future<List<InstalledApp>> ensureApps() {
    if (_apps.isNotEmpty) return Future<List<InstalledApp>>.value(apps);
    return scanInstalledApps();
  }

  /// Rung 1 probe result, filled by [probeAppFunctions]. AppFunctions is
  /// Android 16+ and calling other apps needs a system-assistant-only
  /// permission, so on most devices this honestly stays false and the
  /// capability ladder moves straight to Rung 2.
  Map<dynamic, dynamic>? _appFunctionsProbe;

  /// True only when the probe proved AppFunctions usable on this device.
  bool get appFunctionsAvailable => _appFunctionsProbe?['available'] == true;

  /// The last probe map (available, sdkInt, androidVersion, reason).
  Map<dynamic, dynamic>? get appFunctionsProbe => _appFunctionsProbe;

  /// Probes AppFunctions support without ever throwing.
  Future<Map<dynamic, dynamic>> probeAppFunctions() async {
    final cached = _appFunctionsProbe;
    if (cached != null) return cached;
    Map<dynamic, dynamic> probe;
    try {
      probe =
          await _channel.invokeMethod<Map<dynamic, dynamic>>(
            'appFunctionsProbe',
          ) ??
          const <dynamic, dynamic>{};
    } on Object {
      probe = const <dynamic, dynamic>{'available': false};
    }
    _appFunctionsProbe = probe;
    return probe;
  }

  /// Loads the cache and aliases, hooks package-change events, and starts
  /// the first native scan in the background.
  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler(_handleNativeCall);
    await _loadJsonFiles();
    _notify();
    unawaited(scanInstalledApps());
  }

  /// Reads every launchable app from Android, refreshes the cache file,
  /// and keeps the in-memory list. Concurrent calls share one scan.
  Future<List<InstalledApp>> scanInstalledApps() {
    final running = _scanFuture;
    if (running != null) return running;
    late final Future<List<InstalledApp>> future;
    future = _scan().whenComplete(() {
      if (identical(_scanFuture, future)) _scanFuture = null;
    });
    _scanFuture = future;
    return future;
  }

  Future<List<InstalledApp>> _scan() async {
    final hintTimer = Timer(appReadingHintAfter, () {
      if (!_disposed) isReadingApps.value = true;
    });
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('scanApps');
      final scanned = <InstalledApp>[];
      for (final row in raw ?? const <dynamic>[]) {
        if (row is! Map) continue;
        scanned.add(_withCategory(InstalledApp.fromJson(row)));
      }
      scanned.sort(
        (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
      );
      _apps
        ..clear()
        ..addAll(scanned);
      _updatedAt = DateTime.now();
      _latinLabelCache.clear();
      await _saveCache();
    } on Object catch (error) {
      // Keep showing the cached list; a failed rescan must not blank it.
      if (kDebugMode) debugPrint('App scan failed: $error');
    } finally {
      hintTimer.cancel();
      if (!_disposed) isReadingApps.value = false;
      _notify();
    }
    return apps;
  }

  /// Top-five fuzzy matches for spoken words, best score first. Reuses the
  /// contact matcher's transliteration and sound scoring, plus the alias
  /// tables, so "व्हाट्सएप", "insta", "yt" and "gpay" all work.
  Future<List<AppCandidate>> findAppsByName(String spokenText) async {
    if (_apps.isEmpty) return <AppCandidate>[];
    final spoken = await NameMatcher.toLatinText(spokenText);
    if (spoken.isEmpty) return <AppCandidate>[];
    final spokenWords = spoken.split(' ').where((w) => w.isNotEmpty).toList();

    final results = <AppCandidate>[];
    for (final app in _apps) {
      var best = 0.0;
      var matched = app.label;
      final latinLabel = await _latinLabel(app);
      final byLabel = NameMatcher.scoreLatinText(spoken, latinLabel);
      if (byLabel > best) {
        best = byLabel;
        matched = app.label;
      }
      // Last package segment (whatsapp, spotify…) as a spoken synonym.
      final segment = app.packageName.split('.').last;
      final bySegment = NameMatcher.scoreLatinText(spoken, segment);
      if (bySegment > best) {
        best = bySegment;
        matched = segment;
      }
      for (final alias in _aliasesFor(app)) {
        final latinAlias = await NameMatcher.toLatinText(alias);
        final score = NameMatcher.scoreLatinText(spoken, latinAlias);
        if (score > best) {
          best = score;
          matched = alias;
        }
      }
      final aliasBoost = _aliasBoost(spoken, spokenWords, app, latinLabel);
      if (aliasBoost > best) {
        best = aliasBoost;
        matched = app.label;
      }
      if (best >= appMatchThreshold) {
        results.add(AppCandidate(app: app, score: best, matchedName: matched));
      }
    }
    results.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      if (a.app.isSystemApp != b.app.isSystemApp) {
        return a.app.isSystemApp ? 1 : -1;
      }
      return a.app.label.toLowerCase().compareTo(b.app.label.toLowerCase());
    });
    return results.take(5).toList();
  }

  /// Every user app, newest installed first (then newest updated).
  List<InstalledApp> get userAppsSorted =>
      sortedApps(_apps.where((app) => app.isUserApp).toList(), sort: 'recent');

  /// Filters by category key and sorts by name, recent, or oldest.
  List<InstalledApp> sortedApps(
    List<InstalledApp> source, {
    String? category,
    required String sort,
  }) {
    final filtered = category == null
        ? List<InstalledApp>.of(source)
        : source.where((app) => app.categoryKey == category).toList();
    switch (sort) {
      case 'recent':
        filtered.sort((a, b) {
          final byInstall = b.firstInstallTime.compareTo(a.firstInstallTime);
          if (byInstall != 0) return byInstall;
          return b.lastUpdateTime.compareTo(a.lastUpdateTime);
        });
      case 'oldest':
        filtered.sort(
          (a, b) => a.firstInstallTime.compareTo(b.firstInstallTime),
        );
      default:
        filtered.sort(
          (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
        );
    }
    return filtered;
  }

  /// Apps in one category key.
  List<InstalledApp> appsInCategory(String categoryKey) =>
      _apps.where((app) => app.categoryKey == categoryKey).toList();

  /// The user's saved preferred package for a category, if still installed.
  String? preferredPackageForCategory(String categoryKey) {
    final packageName = _categoryPreferences[categoryKey];
    if (packageName == null) return null;
    return _apps.any((app) => app.packageName == packageName)
        ? packageName
        : null;
  }

  /// Remembers the user's preferred app for a category on this device.
  Future<void> setCategoryPreference(
    String categoryKey,
    String packageName,
  ) async {
    if (categoryKey.isEmpty || packageName.isEmpty) return;
    _categoryPreferences[categoryKey] = packageName;
    await _writeJson(appCategoryPreferencesFileName, _categoryPreferences);
    _notify();
  }

  /// Saves one user-taught spoken alias for a package.
  Future<void> addUserAlias(String alias, String packageName) async {
    final clean = alias.trim().toLowerCase();
    if (clean.isEmpty || clean.length > 40 || packageName.isEmpty) return;
    _userAliases[clean] = packageName;
    await _writeJson(appAliasesFileName, _userAliases);
    _notify();
  }

  /// Lazily loads (and caches) one app icon as PNG bytes.
  Future<Uint8List?> appIcon(InstalledApp app) async {
    final cached = _iconCache[app.inventoryKey];
    if (cached != null) return cached;
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('getAppIcon', {
        'packageName': app.packageName,
        'profileSerial': app.profileSerial,
      });
      if (bytes != null && bytes.isNotEmpty) {
        _iconCache[app.inventoryKey] = bytes;
      }
      return bytes;
    } on Object {
      return null;
    }
  }

  /// Opens one app, throwing PlatformException with a spoken-style text.
  /// [freshStart] clears the app's task first (recipe replay).
  Future<String> openApp(InstalledApp app, {bool freshStart = false}) async {
    final reply = await _channel.invokeMethod<String>('openAppPackage', {
      'packageName': app.packageName,
      'profileSerial': app.profileSerial,
      'freshStart': freshStart,
    });
    return reply ?? 'Opening ${app.label}.';
  }

  /// Opens the system settings page for one app.
  Future<String> openAppSettings(InstalledApp app) async {
    final reply = await _channel.invokeMethod<String>('openAppSettings', {
      'packageName': app.packageName,
    });
    return reply ?? 'Opening app settings.';
  }

  /// Opens the system uninstall dialog; the user stays in control there.
  Future<String> uninstallApp(InstalledApp app) async {
    final reply = await _channel.invokeMethod<String>('uninstallApp', {
      'packageName': app.packageName,
    });
    return reply ?? 'Opening the uninstall confirmation.';
  }

  /// Opens a Play Store details page (by package) or search (by query),
  /// using the official https links from the Play linking docs.
  Future<String> openPlayStore({String? packageName, String? query}) async {
    final reply = await _channel.invokeMethod<String>('openPlayStore', {
      'packageName': packageName ?? '',
      'query': query ?? '',
    });
    return reply ?? 'Opening the Play Store.';
  }

  /// Runs one documented skill intent built by the Dart skill definitions.
  /// [componentClass] targets one exported activity directly (for example
  /// Chrome's incognito launcher); extras may carry typed values.
  Future<String> runSkillIntent({
    required String action,
    String? uri,
    String? packageName,
    String? type,
    String? componentClass,
    Map<String, Object?> extras = const {},
  }) async {
    final reply = await _channel.invokeMethod<String>('runSkillIntent', {
      'action': action,
      'uri': uri ?? '',
      'packageName': packageName ?? '',
      'type': type ?? '',
      'componentClass': componentClass ?? '',
      'targetPackage': packageName ?? '',
      'extras': extras,
    });
    return reply ?? 'Opening that for you.';
  }

  /// Basic device facts from the native side (battery is re-read live).
  Future<Map<dynamic, dynamic>> deviceInfo() async {
    final info = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'deviceInfo',
    );
    return info ?? const <dynamic, dynamic>{};
  }

  /// Releases observers and the native handler.
  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _channel.setMethodCallHandler(null);
    isReadingApps.dispose();
    super.dispose();
  }

  /// Rescans when the app returns to the foreground after a while away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _disposed) return;
    final updated = _updatedAt;
    if (updated == null ||
        DateTime.now().difference(updated) >= appForegroundRescanAge) {
      unawaited(scanInstalledApps());
    }
  }

  /// Package added/removed/replaced events from the foreground service:
  /// update just that one app instead of rescanning everything.
  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method != 'onPackageChanged') return;
    final arguments = call.arguments as Map<dynamic, dynamic>?;
    final packageName = arguments?['packageName']?.toString() ?? '';
    if (packageName.isEmpty) return;
    final removed = arguments?['removed'] == true;
    final serial = arguments?['profileSerial'] is num
        ? (arguments!['profileSerial'] as num).toInt()
        : 0;
    final key = '$packageName#$serial';
    if (removed) {
      _apps.removeWhere((app) => app.inventoryKey == key);
    } else {
      InstalledApp? refreshed;
      try {
        final row = await _channel.invokeMethod<Map<dynamic, dynamic>>(
          'getApp',
          {'packageName': packageName, 'profileSerial': serial},
        );
        if (row != null) refreshed = _withCategory(InstalledApp.fromJson(row));
      } on Object {
        refreshed = null;
      }
      _apps.removeWhere((app) => app.inventoryKey == key);
      final fresh = refreshed;
      if (fresh != null) _apps.add(fresh);
    }
    _updatedAt = DateTime.now();
    await _saveCache();
    _notify();
  }

  /// Latin form of a label, cached per inventory entry.
  Future<String> _latinLabel(InstalledApp app) async {
    final cached = _latinLabelCache[app.inventoryKey];
    if (cached != null) return cached;
    final latin = await NameMatcher.toLatinText(app.label);
    _latinLabelCache[app.inventoryKey] = latin;
    return latin;
  }

  /// User aliases taught for this app's package.
  List<String> _aliasesFor(InstalledApp app) {
    return _userAliases.entries
        .where((entry) => entry.value == app.packageName)
        .map((entry) => entry.key)
        .toList();
  }

  /// Score boost when the spoken words contain a known alias for this app.
  double _aliasBoost(
    String spoken,
    List<String> spokenWords,
    InstalledApp app,
    String latinLabel,
  ) {
    var best = 0.0;
    void consider(String aliasWords, String hint) {
      final heard =
          spoken.contains(aliasWords) || spokenWords.contains(aliasWords);
      if (!heard) return;
      final isPackageHint = hint.contains('.') && !hint.contains(' ');
      if (isPackageHint) {
        if (app.packageName == hint) best = 0.98;
        return;
      }
      final latinHint = hint.toLowerCase();
      if (latinLabel.contains(latinHint) ||
          app.packageName.toLowerCase().contains(latinHint)) {
        best = 0.97;
      }
    }

    builtInAppAliases.forEach(consider);
    _userAliases.forEach((alias, packageName) {
      if (packageName == app.packageName && spoken.contains(alias)) {
        best = 0.99;
      }
    });
    return best;
  }

  /// Recomputes the friendly category (rules may have been edited since
  /// the row was cached).
  InstalledApp _withCategory(InstalledApp app) {
    return app.copyWith(
      categoryKey: appCategoryKeyFor(
        label: app.label,
        packageName: app.packageName,
        nativeCategory: app.nativeCategory,
      ),
    );
  }

  /// Loads cache, aliases and preferences written by earlier runs.
  Future<void> _loadJsonFiles() async {
    try {
      final folder = await _supportFolder();
      final cache = File(p.join(folder.path, appInventoryCacheFileName));
      if (await cache.exists()) {
        final decoded = jsonDecode(await cache.readAsString());
        if (decoded is Map && decoded['apps'] is List) {
          final loaded = <InstalledApp>[];
          for (final row in decoded['apps'] as List) {
            if (row is Map) {
              loaded.add(_withCategory(InstalledApp.fromJson(row)));
            }
          }
          _apps
            ..clear()
            ..addAll(loaded);
          final updated = decoded['updatedAt'];
          if (updated is num) {
            _updatedAt = DateTime.fromMillisecondsSinceEpoch(updated.toInt());
          }
        }
      }
      _userAliases.addAll(await _readStringMap(appAliasesFileName));
      _categoryPreferences.addAll(
        await _readStringMap(appCategoryPreferencesFileName),
      );
    } on Object {
      // A damaged cache must never block startup; the scan refills it.
    }
  }

  /// Writes the whole inventory cache (small: labels and facts only).
  Future<void> _saveCache() async {
    try {
      final payload = <String, dynamic>{
        'updatedAt': _updatedAt?.millisecondsSinceEpoch ?? 0,
        'apps': _apps.map((app) => app.toJson()).toList(),
      };
      await _writeJson(appInventoryCacheFileName, payload);
    } on Object {
      // Caching is best effort; the in-memory list stays correct.
    }
  }

  Future<Map<String, String>> _readStringMap(String fileName) async {
    final folder = await _supportFolder();
    final file = File(p.join(folder.path, fileName));
    if (!await file.exists()) return <String, String>{};
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map) return <String, String>{};
    return <String, String>{
      for (final entry in decoded.entries)
        entry.key.toString(): entry.value.toString(),
    };
  }

  Future<void> _writeJson(String fileName, Object? value) async {
    final folder = await _supportFolder();
    final file = File(p.join(folder.path, fileName));
    await file.writeAsString(jsonEncode(value), flush: true);
  }

  Future<Directory> _supportFolder() async {
    return getApplicationSupportDirectory();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}
