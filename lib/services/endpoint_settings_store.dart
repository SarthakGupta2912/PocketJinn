// What is this file for?
// Remembers how long a pause Pocket Jinn waits after speech before sending a
// command, so the choice survives the next launch.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/voice_constants.dart';

/// Name of the small file that remembers the pause choice.
const String endpointSettingsFileName = 'endpoint_pause_ms.txt';

/// Reads and writes the chosen automatic-send pause.
class EndpointSettingsStore {
  /// The saved pause, or the balanced default when nothing valid is saved.
  Future<Duration> silenceDuration() async {
    try {
      final file = await _settingsFile();
      if (!await file.exists()) return voiceEndpointSilenceDefault;
      final millis = int.tryParse((await file.readAsString()).trim());
      for (final option in voiceEndpointSilenceOptions) {
        if (option.inMilliseconds == millis) return option;
      }
    } on Object {
      // A damaged setting must never block the microphone.
    }
    return voiceEndpointSilenceDefault;
  }

  /// Saves one of the offered pause choices.
  Future<void> save(Duration duration) async {
    if (!voiceEndpointSilenceOptions.contains(duration)) return;
    final file = await _settingsFile();
    await file.writeAsString('${duration.inMilliseconds}', flush: true);
  }

  /// Returns the private setting file path.
  Future<File> _settingsFile() async {
    final folder = await getApplicationSupportDirectory();
    return File(p.join(folder.path, endpointSettingsFileName));
  }
}
