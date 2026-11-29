// What is this file for?
// Wraps the Android method channel used by the four map tools. It only passes
// text to Kotlin; the actual map app is chosen on the device.
//
// The Kotlin side lives in android/app/src/main/kotlin/com/Sarthak/pocket_jinn/
// MapsBridge.kt, and its method cases must be added to MainActivity by hand.

import 'package:flutter/services.dart';

import '../core/constants.dart';

/// Used when Kotlin opens directions but sends no reply text.
const String navigateFallbackMessage = 'Opening directions.';

/// Used when Kotlin opens a nearby search but sends no reply text.
const String searchFallbackMessage = 'Searching on the map.';

/// Used when Kotlin shows a place but sends no reply text.
const String showFallbackMessage = 'Opening the map.';

/// Used when Kotlin opens the share sheet but sends no reply text.
const String shareFallbackMessage = 'Opening location sharing.';

/// Sends map requests to Kotlin over the shared Android method channel.
class MapsService {
  const MapsService();

  static const MethodChannel _channel = MethodChannel(androidToolsChannelName);

  /// Asks Android for directions to [destination].
  ///
  /// [mode] is the short code Kotlin expects: d, w, r or b. [latin] is an
  /// optional spelling for a place written in a non-Latin script.
  Future<String> navigateTo(
    String destination,
    String mode, {
    String? latin,
  }) async {
    final reply = await _channel.invokeMethod<String>('navigateTo', {
      'destination': destination,
      'mode': mode,
      'latin': latin,
    });
    return reply ?? navigateFallbackMessage;
  }

  /// Asks Android to search for [query] near the current place.
  Future<String> searchNearby(String query, {String? latin}) async {
    final reply = await _channel.invokeMethod<String>('searchNearby', {
      'query': query,
      'latin': latin,
    });
    return reply ?? searchFallbackMessage;
  }

  /// Asks Android to show [place] on a map.
  Future<String> showOnMap(String place, {String? latin}) async {
    final reply = await _channel.invokeMethod<String>('showOnMap', {
      'place': place,
      'latin': latin,
    });
    return reply ?? showFallbackMessage;
  }

  /// Asks Android to open the share sheet for the current location.
  Future<String> shareMyLocation() async {
    final reply = await _channel.invokeMethod<String>('shareLocation');
    return reply ?? shareFallbackMessage;
  }
}

/// True when [text] has a character outside the Latin alphabet.
///
/// Devanagari place names are non-Latin, so a transliteration from the model
/// is useful. Plain English or Hinglish typed in Latin letters is already
/// readable by maps and does not need one.
bool isNonLatinText(String text) {
  for (final rune in text.runes) {
    // ASCII punctuation, spaces and digits are below 0x00C0. Latin letters
    // with accents end at 0x024F. Anything above that is another script.
    if (rune >= 0x00C0 && rune <= 0x024F) continue;
    if (rune >= 0x0250) return true;
  }
  return false;
}
