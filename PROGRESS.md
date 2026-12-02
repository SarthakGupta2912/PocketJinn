# Pocket Jinn progress

Pocket Jinn is an offline, on-device voice assistant for Android. The Flutter
app sends a spoken command to a small local language model, the model answers
with a JSON tool call, and the app runs the matching Android action.

This file is updated at the start and end of every stage.

## How to run

1. Open a terminal in this folder.
2. Run `flutter pub get`.
3. Connect the phone with wireless debugging, then check `adb devices`.
4. Run `flutter run -d <device-id>`.

The current application id is `com.Sarthak.pocket_jinn`.

## Stage status

| Stage | What it adds | Status |
| --- | --- | --- |
| 0 | Audit, theme, responsive helpers, common widgets, home screen | Done, tests passed |
| 1 | Local LLM brain and JSON tool calls | Done, tests passed |
| 2 | Real Android tools through Kotlin | Done, tests passed |
| 3 | Offline push-to-talk voice input | Implemented, device tested; wake word moved to Stage 4 |
| 3B | Multilingual speech engines and Indian name matching | Implemented, file/name tests done; user voice tests pending |
| 4 | Background listening service | Done, device tested |
| 5 | Accessibility actions in other apps | Not started |
| 6 | History, speech output and polish | Not started |
| 7 | Optional smart fallback agent | Not started |
| 8 | Always-on assistant and broad tool abilities | Parts 1–3 implemented, device tested; screen-off/reboot checks pending |
| 9 | Wake word, weather, maps and human-like voice | Implemented; wake retry and positive voice fixed; live wake rounds pending owner |

## What exists now

- A Flutter project that already existed in this folder, now with a complete
  Stage 0 shell and a working Stage 1 offline model.
- The app has a shared theme (light and dark), responsive helpers, common
  widgets and a real home screen.
- A pinned FunctionGemma model runs fully on the tablet and calls four app
  tools: current time, clear recent commands, call the test contact and send an
  SMS to the test contact.
- An offline English speech model turns microphone audio into text. The mic
  button now records, shows live status and sends finished transcripts to the
  same brain. Android only. The `ios` folder is left untouched.

## Done in stage 0

- Started a git repository and connected the GitHub remote.
- Added `.gitignore` rules for build files, keys and AI model downloads.
- Added `lib/core/constants.dart`, `app_theme.dart`, `app_theme_component_themes.dart`
  and `responsive.dart`.
- Added shared widgets for text, buttons, cards, fields, dialogs, chips and
  the big microphone button.
- Added the first home screen, built only from shared widgets.
- Fixed the light mode status bar colors after seeing the first screenshot.
- Tested on the real tablet in tablet, phone, landscape, light and dark sizes.
  The full table is in `TEST_REPORT_STAGE_0.md`.

## Done in stage 1

- Replaced the discontinued `flutter_gemma` plan with `flutter_edge_ai` and
  `flutter_edge_ai_litertlm`, after reading their real API and example.
- Added the pinned FunctionGemma 270M `.litertlm` catalog model, loaded fully
  on the device, with download progress and automatic loading on later starts.
- Added the tool base class, registry and two tools: the safe current-time tool
  and the risky clear-history tool that needs a confirmation dialog.
- Added the assistant controller, tool-call model, typed command box, brain
  status card, latest result card and in-memory recent commands card.
- Added automated tests for the safe tool-call JSON reader.
- Kept all model calls inside `lib/services/llm_service.dart`.
- Tested on the real tablet: download, load, safe tool, risky cancel/approve,
  unknown command, rotation, light/dark, phone width and app restarts. The full
  table is in `TEST_REPORT_STAGE_1.md`.

## Done in stage 2

- Added one Kotlin method channel in `MainActivity.kt` for the call and SMS
  actions, with runtime `CALL_PHONE` and `SEND_SMS` permission handling.
- Locked both actions to the one approved test contact, sarthak at 9023850632.
  The number is fixed in Kotlin, and the Dart tool schemas take no recipient,
  so the model cannot choose anyone else.
- Added `AndroidToolService`, `CallTestContactTool` and `SendSmsTool`, and
  registered them next to the Stage 1 tools.
- Extended the shared confirmation dialog with a per-tool confirm label and a
  scrollable body, so `Call`, `Send` and `Delete` read correctly and long SMS
  previews do not overflow.
- Added `CALL_PHONE`, `SEND_SMS` and an optional telephony feature to the
  manifest.
- Tested on the real tablet: call and SMS confirmation, cancel paths, Android
  permission boxes, the call and SMS handoff to Android, safe-tool regression,
  three-time repeat, rotation, light/dark, phone width and app restarts. The
  full table is in `TEST_REPORT_STAGE_2.md`.

## Done in stage 3

- Added `sherpa_onnx`, `record`, `path` and `path_provider` after reading the
  official Flutter example and the installed package APIs.
- Added `VoiceModelStore`, which downloads the four files of the offline
  English streaming Zipformer model once and keeps them in app-private storage.
- Upgraded to the larger English Zipformer after a direct accuracy comparison:
  the stored test phrase went from "T TIME IS IT" to "WHAT TIME IS IT".
- Added `SpeechService`, which captures 16 kHz mono PCM with `record` and decodes
  it with `sherpa_onnx`, with no network after the one-time download.
- Added `VoiceController` for permission, preparation progress, listening,
  live transcript, 15-second safety stop, wake-name stripping and handoff to the
  assistant controller.
- Replaced the "voice input is not ready yet" placeholder with the working mic
  flow and a live status line under the button.
- Added `RECORD_AUDIO` to the manifest.
- Tested on the real tablet: permission dialog, model download, listening,
  tap-to-stop, timeout, three-time repeat, rotation, light/dark, phone width and
  crash scan. The full table is in `TEST_REPORT_STAGE_3.md`.

## Done in stage 3B

- Replaced the single speech service with a `SpeechEngine` interface and two
  implementations, `SherpaSpeechEngine` and `AndroidSpeechEngine`, all kept in
  `lib/services/speech_service.dart` and its part files.
- Verified the real `sherpa_onnx` 2.0.3 pub.dev package and the Qwen3-ASR 0.6B
  int8 model docs and file list before downloading anything.
- Downloaded the verified Qwen3-ASR files and Silero VAD once with a progress
  bar; they stay in app-private storage, outside git.
- Added Silero VAD end-of-speech detection so recording can stop when the user
  stops talking.
- Added a Settings screen for engine choice, language hint and "Teach a name",
  plus a contact starter list ready for the user's Indian test contacts.
- Added `NameMatcher`: Android ICU transliteration, a simple sound key, edit
  distance, taught aliases checked first, and the top three scored guesses.
- Passed the name guesses to the LLM prompt and added an extra dialog when the
  best match is weak or two guesses are close.
- Added the `DEBUG_COMMAND` audio path, text and name hooks for adb tests.
- Added fast live words with a multilingual Whisper base int8 model running in a
  background isolate, so updates never pause the screen. VAD gates the audio,
  a 1.2 s pre-roll keeps the first word, and a level gate stops room noise from
  ending the recording or inventing words. Qwen3 still makes the accurate final
  transcript. Hindi preview is only romanised; the final transcript is correct.
- Tested on the tablet: model download, settings, pushed English WAV through the
  real engine, Devanagari and misspelled name matching, load/decode timings and
  RAM. The full table is in `TEST_REPORT_STAGE_3B.md`.

## Done in stage 4

- Bundled the verified official sherpa-onnx GigaSpeech keyword-spotting model
  in `assets/wake_model` and copy it into app-private storage on first use.
- Added a separate `KeywordSpotter` worker isolate for "Hey Jinn", with the
  keyword tokens generated by the official `text2token` tool.
- Added a microphone-type foreground service with a persistent notification,
  started only while the app is visible.
- Added a Settings card that turns background listening on and off, remembers
  the setting, and shows preparing / listening / paused / error states.
- The wake listener pauses while a normal voice command owns the microphone
  and starts again when that command ends. A fresh stream is created after each
  wake so a second wake can be detected.
- A foreground wake returns to the home screen and starts listening. A
  background wake shows a tap-to-speak notification, because Android blocks
  automatic activity launches from the background; tapping it opens the app
  and starts listening.
- Verified the model and tuned `keywordsScore` / `keywordsThreshold` with
  sherpa-onnx 2.0.3 on the dev machine, then tested the service, detection,
  handoff, pause/resume, notification and switch-off on the real tablet. Full
  results are in `TEST_REPORT_STAGE_4.md`.

## Done in stage 8

- Part 1: made name matching script-independent and testable with fake
  contacts; measured TOP-1 and TOP-3 accuracy of 24/24 on the 24 spoken forms.
- Part 2: moved the wake detector onto one shared Flutter engine so it survives
  an activity swipe-away; added a context-only wake bridge, sticky foreground
  service, wake lock, heartbeat, status line, watchdog, boot reminder and
  onboarding deep links. Verified swipe-away survival, background wake, alert
  tap, battery exemption and notification access on the real tablet.
- Part 3: added Tier 1 safe tools (current time, battery, calculator, alarm,
  global stop), Tier 2 confirmed tools (temporary file cleanup, wake switch
  off) and a Tier 3 hard safety guard that blocks payments, banking, passwords
  and instructions hidden in text from another app. Each tool has a unit test
  and a debug-broadcast device test. Full results are in
  `TEST_REPORT_STAGE_8.md`.

## Done in stage 9

- Kept the official sherpa-onnx open-vocabulary KWS model and generated the
  keyword file at runtime from the chosen wake name, its five mishearing
  variants and one Low/Medium/High sensitivity slider.
- Uses the default Android microphone with hardware auto gain off, a 0.10 RMS
  target and a 3.0x software cap so quiet speech reaches the keyword model.
  The uneven recorder buffers are re-cut into exact 100 ms blocks. A silent
  follow-up now closes after 4 s instead of 30 s, so the wake word is ready
  again quickly. A debug Wake Word Lab, silent-microphone warning, chime/haptic
  and "Talk now" notification action are in place. Three fed WAVs in a row all
  detected, and a quiet room produced 0 false triggers in 10 minutes.
- The speech recognition model is warmed up at app launch, so a wake word no
  longer waits for a cold 5.7 s model load: measured wake-to-listening is now
  407 ms. A debug log records that delay for future device checks.
- Added live Open-Meteo weather with coarse location, JSON cache and age
  wording, and four map/navigation tools with a background-safe notification
  fallback.
- Added an offline TTS service using the verified sherpa-onnx API, personality
  phrases, a responsive Jinn orb and a voice/personality settings page. The
  Android TTS fallback queues the first sentence until the engine is ready and
  stays alive after the activity is destroyed, so wake replies are spoken.
- Help, greetings, thanks and identity now answer locally with positive,
  unique lines, including Hinglish "aap kya kar sakte ho". A model refusal is
  replaced by a helpful fallback. The model prompt is a compact 3-line block so
  a plain command no longer overflows the 1024 token window, and the chat is
  fully reopened after every tool turn. Debug builds print each final reply.
- Added a "Talk to Jinn" Quick Settings tile and a floating Jinn button as
  fallbacks when the wake word is not heard.
- The listening state is now visible in two places: the home app bar changes to
  "Pocket Jinn is listening" beside the green orb, and the ongoing microphone
  notification changes to a red "Listening to you now" while a command records.
  Both return to the normal wake-word state when recording stops.

## Next

- Ask the owner to repeat "Hey Jinn" at 30 cm and 1 m, in the foreground and
  with the app swiped away, after the new gain and 4 s retry gap. The detector
  still works on a fed WAV, but the owner's 120 s capture contained no
  intelligible wake phrase, so no new live spoken round has been done.
- Ask the owner to say the time, a sum, an alarm and "open Google Maps" aloud
  to confirm the typed-command fixes also work through speech recognition, and
  to hear whether the spoken reply is clear and natural.
- Ask the owner to swipe the app away and say a question after the wake word,
  to confirm the kept-alive TTS engine speaks in the background case, and to
  check that "Pocket Jinn is listening" and the red "Listening to you now"
  notification are easy to notice on the lock screen and with the app hidden.
- Finish the live wake tuning with the owner: the 1 m attempts failed at both
  Medium and High, so the 8/10 target is not met yet.
- Ask the owner to unlock the tablet (or temporarily set Screen lock to None)
  and finish the screen-off listening, real reboot and silent-stop reminder
  rows in `TEST_REPORT_STAGE_8.md`.
- Ask the user for the Indian contact list plus their own Hindi/English WAV
  files. Complete the NOT VERIFIED rows in `TEST_REPORT_STAGE_3B.md`.
- Ask the user to say "Hey Jinn" aloud near the tablet to verify the live
  microphone path and noise behaviour. Complete the NOT VERIFIED rows in
  `TEST_REPORT_STAGE_4.md`.

## Known issues

- No real human voice or noisy-room wake test has been done since the new gain
  and retry gap; the owner must repeat the live rounds. The saved 120 s capture
  produced no keyword hit at any gain and every ASR segment was empty, so it
  cannot be used as a wake sample.
- The 270M model can still refuse plain questions. Exact time, sum, alarm and
  open-app phrases use small local rules; all other commands still go to the
  model.
- Playing a WAV through the tablet speaker did not trigger the wake listener;
  the live microphone path therefore still needs a spoken test.
- The test tablet has no SIM and no mobile network, so a real connected call
  and a delivered SMS could not be verified. Only the permission flow and the
  Android handoff were checked.
- Real voice accuracy for Stage 3B is still unverified. The user needs to speak
  Hindi, English and Indian names on the tablet.
- The Qwen3-ASR model uses about 982 MB of app storage and about 2.7 GB RAM after
  loading; the live preview adds about 103 MB of storage. An 18-second clip took
  about 25 seconds to decode on this tablet.
- The live preview is approximate by design. When the language hint is Auto,
  background noise can briefly show words in an unexpected script.
- The Android offline speech engine needs offline language data installed on
  the device; it is not installed on the test tablet.
- History is in memory only, so a cold start has an empty list.
- Testing needs the tablet connected over wireless debugging.
