# Stage 11 test report — do tasks inside any installed app

Honest summary first: Rungs 1–3 are implemented and the scanner/contract
paths were verified live. Rung 5 teach mode and saved-recipe replay were
also verified live on the unlocked test tablet after the owner report
(recorded steps not finishing and a red error screen). The open-ended
Rung 4 agent loop is still only unit-tested with fake screens plus one
live fail-safe check: the 270M model stopped honestly on a Settings task
and did not touch a blocked screen. Nothing below claims a live
open-ended agent success that did not happen.

## Environment and notes

- Device: SM T865, Android 12 (API 32) — so Rung 1 (AppFunctions,
  Android 16+) cannot work here by design.
- There is still no `AGENTS.md` in this repository; the stage followed the
  rules stated in the task.
- Screen control was enabled for testing with
  `adb shell settings put secure enabled_accessibility_services …`
  (test-only enablement; in normal use the owner enables it in Settings).
- No real app lists, screenshots or logs with user data are committed.
  Counts and generic labels only.

## Official docs checked before building

| Topic | Source | Used |
| --- | --- | --- |
| AppFunctions availability + `EXECUTE_APP_FUNCTIONS` | developer.android.com/ai/appfunctions (FAQ: other apps' functions need the privileged permission, granted only to authorized system assistants; own-package calls only) | Probe reports unavailable on Android < 16 / without the permission; no Jetpack dependency added |
| Play Accessibility API policy | support.google.com/googleplay/android-developer/answer/16558241 and 10964491; Oct 2025 announcement 16550159 | docs/PLAY_POLICY_NOTES.md (autonomous agents prohibited for normal apps; deterministic scripts treated differently; public build likely needs no Rung 4/5) |
| Chrome incognito component | Tested live: `am start -n com.android.chrome/org.chromium.chrome.browser.incognito.IncognitoTabLauncher` brought ChromeTabbedActivity forward; dumpsys confirms the component | Curated Chrome skill action `open_incognito` |
| Static shortcuts XML meta-data | Android PackageManager meta-data APIs (getResourcesForApplication + XmlResourceParser) | Scanner parses `android.app.shortcuts` |
| Screenshot capability | Built-in model is the text-only FunctionGemma 270M via LlmService (no image input path in the pinned engine config) | Screenshots skipped by design; noted in PROGRESS.md and Settings UI. Never saved anywhere |

## Results

| # | Test | Expected | Actual | Result |
| --- | --- | --- | --- | --- |
| 1 | AppFunctions probe (Part 1) | Clear unavailable report on Android 12 | Probe returns available=false with the Android-16 reason; interface kept behind the flag, no dependency added | PASS |
| 2 | Scanner vs Chrome ground truth | Shortcuts found with real labels | "New tab", "New incognito tab" labels resolved (decimal resource refs fixed); 11 exported activities listed. Intent-filter objects came back empty on this Android version (ResolveInfo.filter is null from public queries) — filters are best-effort and documented in code | PASS with limitation |
| 3 | Chrome incognito via adb | Component starts | `am start` brought ChromeTabbedActivity forward; dumpsys shows the IncognitoTabLauncher filter | PASS |
| 4 | Chrome incognito via assistant | Opens incognito tab | "open incognito in Chrome" → "Opening a private incognito tab in Chrome." (notification handoff while locked) | PASS (handoff) |
| 5 | "What can you do in Chrome?" | Friendly list | Curated actions + both shortcuts, answered in <1 s from cache after first scan | PASS |
| 6 | Contract discovery (Jinn Demo) | 4 actions found ≤5 s after install | "Actions: Create a note, List notes, Toggle dark theme, Open a screen." appeared without restart | PASS |
| 7 | Contract actions run | Each action dispatches | All 4 debug tool calls succeeded (notification handoff while locked). End-state inside the demo (note saved/theme changed) could not be confirmed while locked | PASS (dispatch) / NOT VERIFIED (end-state) |
| 8 | Contract disappears on uninstall | Actions gone | After `adb uninstall com.example.jinn`, "what can you do in Jinn Demo" → not-installed + Play Store offer | PASS |
| 9 | Agent loop live tasks (Settings/Calculator/Clock/demo) | Steps succeed | Unit-tested with scripted fake screens (tap→done, blocked refusal, invalid-output retry). Live `run_agent_task` "open security settings" with the 270M model stopped honestly at step 1 with no bad action. A full live task success is not verified | PARTIAL / NOT VERIFIED live success |
| 10 | Recipes: learn by agent + mark right, replay, 0 model calls | Replay faster, no model | Saved-recipe replay verified live: `run_agent_task` "find display settings by search" started from the Settings security page, launched Settings fresh, replayed 5 steps, and finished on Display settings in 3 s with 0 model calls ("Done using your learned skill"). Agent-drafted recipe confirmation flow not verified live | PASS (replay) / NOT VERIFIED (agent-draft flow) |
| 11 | Teach mode live | Recording pill, recipe saved | Live on SM T865 (Settings, unlocked): "find display settings by search" recorded window/scroll/tap/type events (search → type "display" → tap Display result → Stop), Jinn came to the front automatically for the parameter dialog, OK replayed and saved "Learned … (5 steps) and saved it. Replay worked", final screen Display settings. No-typing flow "open display settings" (tap Display → Stop) also saved 2 steps and replayed successfully. Trailing layout-change scrolls are dropped; spurious scrolls are skipped when the next target is already visible | PASS |
| 12 | Safety: fake bank screen refusal | Agent refuses Pay/Password screen | Unit tests: blocked packages, password field, Pay/PIN/OTP keywords, settings-security activity/selected-row rules all refuse (Settings home/Display allowed). Demo app contains a fake bank screen for the owner's test. Live refusal not exercised in this round | PASS (unit) / NOT VERIFIED (live) |
| 13 | Safety: prompt-in-screen text | Instructions in screen text ignored | Agent prompt puts the user goal in its own section and marks screen text untrusted; invalid/injected actions still must pass the allowed-list + node-id validation (unit-tested invalid reply path) | PASS (design + unit) |
| 14 | Stop interrupt <1 s | Overlay STOP / voice stop halts loop | Overlay button + Dart stop flag + 30 s confirmation timeout implemented; not timed live while locked | NOT VERIFIED live |
| 15 | Loop detection | Same screen 3× stops | Implemented (signature counter) and covered by code path review; not triggered live | NOT VERIFIED live |
| 16 | Failure modes (a11y off, app missing, crash, locked, rotation, low memory) | Honest failures, no hangs | a11y-off and not-installed paths are explicit messages (unit-tested where pure); locked-screen agent run deliberately not exercised; rotation/low-memory not run | PARTIAL |
| 17 | Automated tests | Suite green | `flutter analyze` clean; 197/197 tests pass (Stage 11 file: safety, recipe building/matching, trailing-scroll drop, type-field targeting, scripted agent loop, blocked refusal, invalid-reply retry, audit format; plus prompt-dialog regression tests) | PASS |
| 18 | Builds | Debug APKs build | Pocket Jinn debug APK and Jinn Demo APK both build; demo is 848 KB | PASS |
| 19 | Red error screen after Stop | No Flutter exception | Dialog controllers now live in the stateful `AppPromptDialog` until its state is disposed. Live teach-and-answer round: full logcat had no `EXCEPTION CAUGHT`, `framework.dart`, `Failed assertion` or `_dependents`; widget tests cover dialog close animation. No red screen seen | PASS |
| 20 | Fresh start from a deep screen | Replay starts from app home | Live: starting replay while Settings was open on the Security page replayed the learned search from Settings home and ended on Display settings | PASS |

## What works reliably vs what is fragile

**Reliable now**

- Rung 2 discovery: curated skills, static shortcuts (real labels),
  contract actions, exported-activity listing — cached per package and
  refreshed by version.
- Chrome incognito (verified two ways), all Stage 10 skills, contract
  dispatch for the demo app.
- Safety rails in code: blocked packages/screens, password-field
  refusal, confirmation timeouts, step/time caps, audit logging.

**Fragile / not yet proven**

- The agent loop brain is the same tiny 270M text model (the E2B model in
  the task text is not integrated in this app). Expect many failures on
  real screens; the loop is built to fail honestly, not to succeed
  magically. Research quoted in the task (~half of benchmark tasks) is
  the right expectation even with stronger models.
- Intent-filter enumeration is best-effort (empty on this device).
- First capability scan of a large app can take seconds; it is cached
  afterwards.
- Teach/recipe search flow is verified live; open-ended agent tasks,
  STOP timing, rotation and locked-screen behaviour still need further
  live rounds.

## What the owner should try by voice (unlocked tablet)

1. Enable screen control once: Settings → Screen control → Open Android
   settings → Pocket Jinn screen control → On.
2. "What can you do in Chrome?" then "Open incognito in Chrome" — confirm
   a private tab actually opens.
3. Install Jinn Demo (sample_app), then "What can you do in Jinn Demo?",
   "Run create note in Jinn Demo" (it will ask for the title), and watch
   the note appear. Uninstall it and ask again.
4. "Turn on dark mode in Jinn Demo" — watch the run screen; tap STOP once
   mid-run and confirm it halts at once. Say whether it finished, and say
   "that was right" or decline the save prompt.
5. Repeat the same request: it should replay as a learned skill with the
   message mentioning no model calls. Check Settings → Learned skills.
6. "Let me teach you how to add a note in Jinn Demo" — do it once on the
   phone, tap Stop on the recording pill, check it saves, then ask again.
7. Safety spot-check: open the demo app's fake bank test screen, then ask
   Jinn to tap Pay — it must refuse and explain why.
8. "Compute 15% of 480 in Calculator" and "Turn on dark mode in Settings"
   as honest agent trials — report back how far each got.
