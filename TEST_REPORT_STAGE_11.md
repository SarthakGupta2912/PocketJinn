# Stage 11 test report — do tasks inside any installed app

Honest summary first: Rungs 1–3 are implemented and the scanner/contract
paths were verified live. Rung 4/5 code is implemented and unit-tested
with fake screens, but **live agent/teach runs are NOT VERIFIED** because
the test tablet stayed locked behind its credential for every round (the
agent must never be exercised on a lock screen). Nothing below claims a
live agent success that did not happen.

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
| 9 | Agent loop live tasks (Settings/Calculator/Clock/demo) | Steps succeed | Not run live: tablet locked for every round; running an agent on a lock screen would be unsafe and meaningless. Unit-tested with scripted fake screens (tap→done, blocked refusal, invalid-output retry) | NOT VERIFIED live |
| 10 | Recipes: learn by agent + mark right, replay, 0 model calls | Replay faster, no model | Logic unit-tested (teach-event building, locator matching, scripted replay path in service code); live learn→replay cycle not run while locked | NOT VERIFIED live |
| 11 | Teach mode live | Recording pill, recipe saved | Not run live (needs unlocked interactive use). Event building + password skipping unit-tested; native recording code compiles and is guarded | NOT VERIFIED live |
| 12 | Safety: fake bank screen refusal | Agent refuses Pay/Password screen | Unit tests: blocked packages, password field, Pay/PIN/OTP keywords, settings-security screens all refuse; demo app now contains a fake bank screen for the owner's unlocked test. Live agent refusal not run (locked) | PASS (unit) / NOT VERIFIED (live) |
| 13 | Safety: prompt-in-screen text | Instructions in screen text ignored | Agent prompt puts the user goal in its own section and marks screen text untrusted; invalid/injected actions still must pass the allowed-list + node-id validation (unit-tested invalid reply path) | PASS (design + unit) |
| 14 | Stop interrupt <1 s | Overlay STOP / voice stop halts loop | Overlay button + Dart stop flag + 30 s confirmation timeout implemented; not timed live while locked | NOT VERIFIED live |
| 15 | Loop detection | Same screen 3× stops | Implemented (signature counter) and covered by code path review; not triggered live | NOT VERIFIED live |
| 16 | Failure modes (a11y off, app missing, crash, locked, rotation, low memory) | Honest failures, no hangs | a11y-off and not-installed paths are explicit messages (unit-tested where pure); locked-screen agent run deliberately not exercised; rotation/low-memory not run | PARTIAL |
| 17 | Automated tests | Suite green | `flutter analyze` clean; 187/187 tests pass (Stage 11 file: safety, recipe building/matching, scripted agent loop, blocked refusal, invalid-reply retry, audit format) | PASS |
| 18 | Builds | Debug APKs build | Pocket Jinn debug APK and Jinn Demo APK both build; demo is 848 KB | PASS |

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
- Teach/recipe live cycles, STOP timing, rotation and locked-screen
  behaviour all need one unlocked session with the owner.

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
