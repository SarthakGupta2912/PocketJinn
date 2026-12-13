// What is this file for?
// One launchable app as learned from the phone itself. Labels are untrusted
// text from other apps, so they are stored as data only and never treated
// as instructions. Icons are not stored here; the UI loads them lazily.

/// One installed, launchable app in the on-device inventory.
class InstalledApp {
  const InstalledApp({
    required this.label,
    required this.packageName,
    this.versionName = '',
    required this.firstInstallTime,
    required this.lastUpdateTime,
    this.isSystemApp = false,
    this.nativeCategory = -1,
    this.categoryKey = 'other',
    this.isEnabled = true,
    this.sizeBytes = 0,
    this.profileSerial = 0,
  });

  /// Name shown by the phone launcher (untrusted third-party text).
  final String label;

  /// Android package name, such as com.spotify.music.
  final String packageName;

  /// Version name from the package, empty when unreadable.
  final String versionName;

  /// When this package was first installed on the device.
  final DateTime firstInstallTime;

  /// When this package was last updated.
  final DateTime lastUpdateTime;

  /// True for pre-installed system apps.
  final bool isSystemApp;

  /// Raw ApplicationInfo.category value, -1 when undefined.
  final int nativeCategory;

  /// Friendly category key from app_categories.dart (music, maps, …).
  final String categoryKey;

  /// Whether the app is currently enabled.
  final bool isEnabled;

  /// APK size in bytes when readable, else 0.
  final int sizeBytes;

  /// Profile serial (0 for the personal profile, others for work/clones).
  final int profileSerial;

  /// True for apps the user installed themselves.
  bool get isUserApp => !isSystemApp;

  /// Stable identity inside one inventory (clones share a package name).
  String get inventoryKey => '$packageName#$profileSerial';

  /// Returns a copy with selected fields replaced.
  InstalledApp copyWith({
    String? label,
    String? versionName,
    DateTime? firstInstallTime,
    DateTime? lastUpdateTime,
    bool? isSystemApp,
    int? nativeCategory,
    String? categoryKey,
    bool? isEnabled,
    int? sizeBytes,
  }) {
    return InstalledApp(
      label: label ?? this.label,
      packageName: packageName,
      versionName: versionName ?? this.versionName,
      firstInstallTime: firstInstallTime ?? this.firstInstallTime,
      lastUpdateTime: lastUpdateTime ?? this.lastUpdateTime,
      isSystemApp: isSystemApp ?? this.isSystemApp,
      nativeCategory: nativeCategory ?? this.nativeCategory,
      categoryKey: categoryKey ?? this.categoryKey,
      isEnabled: isEnabled ?? this.isEnabled,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      profileSerial: profileSerial,
    );
  }

  /// JSON shape used by the on-device cache file.
  Map<String, dynamic> toJson() => {
    'label': label,
    'packageName': packageName,
    'versionName': versionName,
    'firstInstallTime': firstInstallTime.millisecondsSinceEpoch,
    'lastUpdateTime': lastUpdateTime.millisecondsSinceEpoch,
    'isSystemApp': isSystemApp,
    'nativeCategory': nativeCategory,
    'categoryKey': categoryKey,
    'isEnabled': isEnabled,
    'sizeBytes': sizeBytes,
    'profileSerial': profileSerial,
  };

  /// Tolerant reader for cache rows written by older builds.
  factory InstalledApp.fromJson(Map<dynamic, dynamic> json) {
    DateTime timeOf(String key) {
      final value = json[key];
      final millis = value is num ? value.toInt() : 0;
      return DateTime.fromMillisecondsSinceEpoch(millis);
    }

    return InstalledApp(
      label: json['label']?.toString() ?? '',
      packageName: json['packageName']?.toString() ?? '',
      versionName: json['versionName']?.toString() ?? '',
      firstInstallTime: timeOf('firstInstallTime'),
      lastUpdateTime: timeOf('lastUpdateTime'),
      isSystemApp: json['isSystemApp'] == true,
      nativeCategory: json['nativeCategory'] is num
          ? (json['nativeCategory'] as num).toInt()
          : -1,
      categoryKey: json['categoryKey']?.toString() ?? 'other',
      isEnabled: json['isEnabled'] != false,
      sizeBytes: json['sizeBytes'] is num
          ? (json['sizeBytes'] as num).toInt()
          : 0,
      profileSerial: json['profileSerial'] is num
          ? (json['profileSerial'] as num).toInt()
          : 0,
    );
  }
}

/// One possible app match with how sure the matcher is about it.
class AppCandidate {
  const AppCandidate({
    required this.app,
    required this.score,
    required this.matchedName,
  });

  /// The installed app that may have been meant.
  final InstalledApp app;

  /// Higher means a better match, from 0 to 1.
  final double score;

  /// The label or alias that produced this score.
  final String matchedName;
}
