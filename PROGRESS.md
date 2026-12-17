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
| 10 | Phone knowledge: app inventory and per-app skills | Implemented; device tests mostly PASS (see TEST_REPORT_STAGE_10.md); locked-screen visual rounds pending owner |
| 11 | Do tasks inside any app (capability ladder, agent, teach) | Implemented; scanner/contract/incognito and teach/replay verified live; open-ended agent live success still NOT VERIFIED — see TEST_REPORT_STAGE_11.md |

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

## Fast pause-to-send microphone (from the nlp_test reference)

- Voice commands now send as soon as the user pauses after speaking, instead
  of waiting for a VAD segment or Android's own endpoint. A pure-Dart
  endpoint detector (`lib/services/speech_endpoint_detector.dart`) is fed by
  the live PCM level (Sherpa) or the recognizer RMS and partial results
  (Android engine); speech energy and live words both reset the pause, and
  the countdown only arms after real speech, so clicks and room noise cannot
  send a command. The pause is 1 s by default and selectable in Settings
  (Fast 0.7 s, Balanced 1 s, Relaxed 1.6 s), persisted on the device.
- The Sherpa recording is trimmed to the detected speech (350 ms pre-roll,
  200 ms tail) before the final Qwen3 decode, so both the wait and the decode
  shrink. Capture now uses the raw microphone (no automatic gain), matching
  the wake-word path, which keeps the endpoint thresholds stable.
- While listening, the home screen shows a live level bar, the orb follows
  the user's voice, and a ring around the microphone button fills as the
  ending pause builds. A stalled stream feeds elapsed time as silence, so a
  backgrounded command still sends.
- Starting any command raises the microphone foreground service before the
  recorder opens, even with the wake word off, and releases it only after
  the transcript and reply finish. This keeps background recording and
  processing legal and awake; the swipe-away watchdog no longer stops a
  command-only service.
- Verified with `flutter analyze`, the full `flutter test` suite (109 tests,
  including new endpoint-detector tests), and a debug APK build. Live voice
  and background checks on the tablet are still pending.

## More reliable wake word and friendly small talk

- The wake microphone gain now attacks fast (75% of the needed lift on the
  first block that needs it, so "hey" is not left quiet while gain ramps),
  releases slowly, and can lift quiet voices up to 6x with soft limiting
  instead of hard clipping. Earlier device rounds showed 1 m attempts failed
  at every threshold, so level — not threshold — was the bottleneck. The
  keyword worker also uses 2 threads to stay ahead of real time when the
  background CPU is throttled, and a failed mic stream now restarts itself
  instead of leaving the detector silently deaf.
- Medium sensitivity is a little more eager (score 3.5, threshold 0.20; High
  5.0/0.10). New keyword pronunciations cover "hey gen"/"hay jinn" (and the
  gen forms for the other wake names), plus a bare "Jinn" line at a
  deliberately lower score and stricter threshold for when only the name
  arrives clearly. Every variant token is checked against the model
  vocabulary in `test/wake_model_test.dart`.
- Small talk is answered locally and spoken, without the 270M model:
  "how are you" variants (English and Hinglish) rotate through friendly
  replies that ask back, "I am fine" keeps the chat going, and joke requests
  rotate through eight short clean jokes. Goodnight, goodbye, thanks,
  identity, age, maker, favourites, "are you human", sing and meaning-of-
  life questions also answer locally. All patterns are anchored to the whole
  command, so real commands still reach their tools.
- Verified with `flutter analyze`, the full `flutter test` suite, and a
  debug APK build. Live wake rounds (near, 1 m, noisy room, false alarms)
  are still pending on the tablet.

## Open conversation until goodbye

- Saying the wake word now opens a conversation instead of a one-shot
  command: Jinn listens, answers out loud, and starts listening again as
  soon as the reply finishes playing, turn after turn, like a phone call.
  No wake word is needed between turns. Manual microphone taps stay
  one-shot, and tapping the orb or microphone ends a conversation at once.
- Saying "bye", "goodbye", "see you", "good night", "stop listening",
  "that's all", "never mind" and similar closers ends the session after
  Jinn's goodbye reply; wake-word listening then resumes. Longer commands
  containing those words do not close anything, and the brain-not-ready
  case also closes the session instead of looping uselessly.
- Silence inside a conversation reopens the listen; the second silent
  turn says "Are you still there?" and the third closes the session with
  a spoken goodbye. A ten-minute cap closes a forgotten session the same
  way. The wake microphone stays paused for the whole session.
- To make turn-taking exact, the native TTS bridge now holds each speak
  call until the utterance (or WAV) actually finishes playing instead of
  returning when the sound starts, and releases held calls as failures on
  stop. Dart's sentence pump can no longer chop sentences with
  QUEUE_FLUSH or fall through to the fallback voice after a stop.
- Verified with `flutter analyze`, the full `flutter test` suite
  (including stop-phrase tests), and a debug APK build. Live conversation
  rounds on the tablet are still pending.

## Stage 10: phone knowledge (app inventory and per-app skills)

- Pocket Jinn now reads the phone's launchable apps at startup (personal
  profile through the manifest `<queries>` MAIN+LAUNCHER declaration — no
  `QUERY_ALL_PACKAGES` — plus work/cloned profiles through LauncherApps),
  caches label, package, version, install/update times, system flag,
  category and enabled state in app-private storage, and updates single
  entries live when packages are added, replaced or removed (dynamic
  receiver and LauncherApps callback in the foreground service, plus a
  rescan on foreground return). Icons load lazily for the UI only.
- Phone questions are answered by code through ten small tools (list,
  has, info, recent, count, settings, uninstall, device info, Play Store,
  skills info) plus a named-app open that asks when two matches are close.
  A local English/Hinglish router handles the common phrasings before the
  model; the model otherwise gets only the top-5 matched apps, with
  labels sanitized because they are untrusted text.
- Per-app skills use only documented intents/links (WhatsApp wa.me,
  Telegram t.me drafts, YouTube/YouTube Music/Spotify search, Maps,
  Chrome, Gmail SENDTO, dialer, smsto, camera, Play Store https links,
  calendar insert, clock alarms), each checked in the official docs
  listed in TEST_REPORT_STAGE_10.md. "Play music" resolves named app →
  saved favourite → only category app → asks once (and remembers) → none.
  Message sends stop at a pre-filled draft for the user to send, and in
  this build only the test contact may be messaged. Apps without a skill
  open with an honest spoken explanation. Usage-access features were
  skipped as optional and are NOT VERIFIED.
- "My apps" screen (search, category chips, sort, count, tap to open,
  long-press for info, teach a short name) and a Settings inventory card
  were added with the common widgets; lists adapt to a tablet grid.
- Device-tested on the SM T865: inventory 45/45 vs ground truth, live
  install/uninstall refresh, counts/dates/device info, alias teaching,
  Play Store offer flow, YouTube skill handoff, `QUERY_ALL_PACKAGES`
  absent. Locked-screen visual rounds, WhatsApp/Telegram/Spotify live
  sends (apps absent) and a live uninstall remain NOT VERIFIED — see
  TEST_REPORT_STAGE_10.md for the full table and the owner's try list.
- Fix after owner report: declaring the Stage 10 tools to the 270M model
  overflowed its 1024-token window, so open-app (and other) commands that
  fell through to the model failed with a context-limit exception, and a
  calculator lone-dot leaked "Invalid double". The Stage 10 tools are now
  code-routed only (the model keeps its original verified tool set — even
  one extra declaration tipped it over), open phrasings with fillers
  ("please/hey Jinn/can you open…", bare app names) route by code,
  shortcuts match the raw command only, context-limit and invalid-double
  failures retry fresh once and then answer friendly text, and the
  calculator rejects a lone dot itself. Verified on the SM T865:
  "please open YouTube", bare "YouTube", "play a video on YouTube" and
  "battery level" (23%, charging) all answer correctly.
- Follow-up fix: compound requests such as "open Chrome and search for
  cars" now run as one in-app search in the named app (previously they
  were truncated to a plain open, and a bare follow-up "search for cars"
  could land on the maps nearby tool). Bare web searches default to the
  browser category (asking once and remembering when several browsers
  exist), place searches still go to maps, and "YouTube par ... chalao"
  plays in YouTube. Verified on the SM T865: the compound phrase searches
  in Chrome, "search for cars" asks Chrome vs Samsung Internet then
  remembers Chrome, and "search for a petrol pump near me" still uses
  the map nearby search.

## Stage 11: do tasks inside any app (capability ladder)

- Rung 1 (AppFunctions): probed honestly and kept behind a flag. Official
  docs: Android 16+ only, and calling other apps' functions needs the
  privileged `EXECUTE_APP_FUNCTIONS` permission reserved for authorized
  system assistants. The test tablet is Android 12, so the probe reports
  unavailable and the ladder proceeds at Rung 2. No experimental Jetpack
  dependency was added.
- Rung 2 (scanner): per-app exported activities, static shortcuts
  (android.app.shortcuts XML, labels resolved) and Jinn App Contract
  actions are scanned natively, cached per package keyed by version, and
  exposed through list/run capability tools. Chrome incognito was
  verified live two ways (adb component start, then the assistant) and
  is a curated skill; intent-filter objects are best-effort (empty from
  public queries on the Android 12 tablet, documented in code).
  docs/JINN_APP_CONTRACT.md defines the contract (signature-permission
  security rules included), and sample_app/ is a tiny Java demo app
  ("Jinn Demo", 4 actions, same debug signing key) used to verify
  discovery, dispatch and disappearance on uninstall. The owner still
  needs to share their real custom app's package name for a private test.
- Rung 3–5: an accessibility service with compact screen observation,
  deterministic learned recipes (teach events and successful agent runs,
  saved only after user confirmation + verified replay), and an agent
  loop (15 steps / 90 seconds, loop detection, STOP overlay, risky-step
  confirmations with timeouts, blocked banking/password/payment
  screens, user deny list, local audit log). Teach mode records taps/
  typing behind a pill with Stop/Cancel and never records password
  fields. The agent brain is the existing 270M text model (fresh chat
  per step via askRaw), not a larger multimodal model: screenshots are
  therefore skipped entirely (documented here as required, never saved).
- Safety/UI: capabilities screen (Actions/Shortcuts/Declared actions/
  Learned skills with Run buttons), agent run screen with live log and
  big Stop, Settings agent card (screen-control status, learned skills,
  deny list, audit log). docs/PLAY_POLICY_NOTES.md records that a public
  Play build will likely need to ship without Rung 4/5.
- Verified live on the SM T865: scanner labels for Chrome, incognito,
  contract discovery/dispatch/disappearance for Jinn Demo. Teach mode
  and saved-recipe replay were verified live after the owner report
  (Settings "find display settings by search" with typing, and a
  tap-only "open display settings" flow). Open-ended agent loop live
  success and STOP timing are still NOT VERIFIED — see
  TEST_REPORT_STAGE_11.md for the full table and the owner's try list.
- Teach/replay robustness fix (owner report: teach recorded steps but
  replay-verification did not finish them, plus a red error screen after
  Stop): native teach locators are enriched from ancestors/descendants
  with the parent-child index path, and clicks that arrive without a
  source node still record when they carry a label; scrolls during
  teaching are recorded, layout-change trailing scrolls are dropped, and
  replay scrolls for below-fold targets only for tap steps while skipping
  scrolls whose next target is already visible; keystroke bursts merge
  into one type step and duplicate taps dedupe; the typed value is not
  used as the field's locator, and replay typing only targets editable
  non-password fields (locator match first, then focused/only field);
  description-only matches count as a strong locator (child TextView
  clicks resolve to the clickable parent); the expected final screen
  comes from the real final observation and needs 2 of up to 3 expected
  texts when 2+ exist; replay starts the app fresh even from a deep
  screen using a launch that works from the overlay, waits until the
  taught app is the active window, and screen-change waiting settles
  after 250 ms with a 1.8 s cap; Settings security safety uses the
  window class plus selected-row text so normal Settings pages are not
  falsely blocked; teach brings Jinn to the front before the parameter
  dialog; both dialogs now use the stateful `AppPromptDialog` so text
  controllers are not disposed during the close animation (fixes the
  `_dependents.isEmpty` red screen); risky-step confirmations time out
  after 30 s so a locked screen can never wedge the loop. Verified live
  on the SM T865 with no Flutter exceptions in logcat; 197/197 tests
  pass and `flutter analyze` is clean.
