# Pocket Jinn

An offline-first Android voice assistant. The small language model, wake word
and most speech models run on the device. Weather is the one feature that needs
the internet.

## Weather data

Live weather uses the [Open-Meteo](https://open-meteo.com/) forecast and
geocoding APIs. No API key is sent and only the requested place name or coarse
coordinates leave the device. Open-Meteo's free tier is for **non-commercial
use**; a commercial deployment needs a paid plan. When the device is offline,
Pocket Jinn offers the last cached answer and says how old it is.

## Privacy notes

- No real contact names, numbers or recordings are stored in this repository.
- Model downloads are kept in app-private storage and are ignored by git.
- Wake word and tool tests are described in `TEST_REPORT_STAGE_9.md`.

## Running

1. Run `flutter pub get`.
2. Connect the Android device and check `adb devices`.
3. Run `flutter run -d <device-id>`.
