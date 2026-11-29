// What is this file for?
// Remembers whether the user turned the wake word on, so it can start again
// the next time Pocket Jinn opens.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/wake_constants.dart';
import '../core/wake_keywords.dart';

/// Name of the small file that remembers the first-run help was shown.
const String wakeOnboardingFileName = 'wake_onboarding_done.txt';

/// Files for the chosen wake name and sensitivity.
const String wakeNameFileName = 'wake_name.txt';
const String wakeSensitivityFileName = 'wake_sensitivity.txt';

/// Reads and writes the one-line wake-word setting file.
class WakeSettingsStore {
  /// True when the user left the wake word switched on.
  Future<bool> isEnabled() async {
    return await _readFlag(wakeSettingsFileName);
  }

  /// Saves the switch position.
  Future<void> setEnabled(bool value) async {
    await _writeFlag(wakeSettingsFileName, value);
  }

  /// True when the always-on help was shown once already.
  Future<bool> isOnboardingDone() async {
    return await _readFlag(wakeOnboardingFileName);
  }

  /// Remembers that the always-on help was shown.
  Future<void> setOnboardingDone() async {
    await _writeFlag(wakeOnboardingFileName, true);
  }

  /// Reads the saved wake name, defaulting to "Hey Jinn".
  Future<String> wakeName() async {
    final file = await _settingsFile(wakeNameFileName);
    if (!await file.exists()) return 'Hey Jinn';
    return wakeNameFromValue((await file.readAsString()).trim());
  }

  /// Saves the chosen wake name as a short file value.
  Future<void> setWakeName(String name) async {
    final file = await _settingsFile(wakeNameFileName);
    await file.writeAsString(
      wakeNameValues[name] ?? wakeNameValues['Hey Jinn']!,
      flush: true,
    );
  }

  /// Reads the saved sensitivity, defaulting to Medium.
  Future<WakeSensitivity> sensitivity() async {
    final file = await _settingsFile(wakeSensitivityFileName);
    if (!await file.exists()) return WakeSensitivity.medium;
    final value = (await file.readAsString()).trim();
    return WakeSensitivity.values.firstWhere(
      (level) => level.name == value,
      orElse: () => WakeSensitivity.medium,
    );
  }

  /// Saves the chosen sensitivity.
  Future<void> setSensitivity(WakeSensitivity value) async {
    final file = await _settingsFile(wakeSensitivityFileName);
    await file.writeAsString(value.name, flush: true);
  }

  /// Reads one true/false file, treating a missing file as false.
  Future<bool> _readFlag(String fileName) async {
    final file = await _settingsFile(fileName);
    if (!await file.exists()) return false;
    return (await file.readAsString()).trim() == 'true';
  }

  /// Writes one true/false file.
  Future<void> _writeFlag(String fileName, bool value) async {
    final file = await _settingsFile(fileName);
    await file.writeAsString(value ? 'true' : 'false', flush: true);
  }

  /// Returns the private setting file path.
  Future<File> _settingsFile(String fileName) async {
    final folder = await getApplicationSupportDirectory();
    return File(p.join(folder.path, fileName));
  }
}
