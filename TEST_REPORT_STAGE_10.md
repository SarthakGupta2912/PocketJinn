# Stage 10 test report — phone knowledge: app inventory and per-app skills

Everything stays on the device. Real app lists, screenshots of the owner's
apps and logs containing them are not committed. This report shows counts
and three example names only.

## Environment and notes

- Device: SM T865 (test tablet), Android 12, debug build installed over the
  previous build (app data kept).
- The tablet stayed locked (it has a lock credential) during the live
  rounds. Engine-level tests (debug broadcasts) work while locked; visual
  checks that need an unlocked screen are marked NOT VERIFIED below. No
  lock bypass was attempted.
- There is no `AGENTS.md` in this repository (checked at the root and in
  subfolders). The stage was built to the rules stated in the task itself.
- `adb` was run from `D:\Android\Sdk\platform-tools\adb.exe`.

## APIs and links verified from official docs before use

| API / URI | Official source | Verdict |
| --- | --- | --- |
| Package visibility, `<queries>`, no `QUERY_ALL_PACKAGES` | developer.android.com/training/package-visibility | Used: MAIN+LAUNCHER query plus per-skill intent queries |
| Play Store details/search links + `setPackage("com.android.vending")` | developer.android.com/distribute/marketing-tools/linking-to-google-play | Used https links (not market://) |
| Calendar event insert intent | developer.android.com/guide/topics/providers/calendar-provider and .../intents-common | Used ACTION_INSERT + Events.CONTENT_URI |
| WhatsApp click-to-chat `wa.me/<number>?text=` | WhatsApp Help Center (faq.whatsapp.com "How to use click to chat") | Used, text is pre-filled only |
| Telegram phone/username links `t.me/+<number>?text=`, `t.me/<username>?text=` | core.telegram.org/api/links | Used, text is a draft only |
| Spotify open URLs | developer.spotify.com "Spotify URIs and IDs" (open.spotify.com URL forms) | Used `/search/<query>` |
| YouTube search-results URL | youtube.com/results?search_query= (fetched live) | Used |
| YouTube Music search URL | music.youtube.com/search?q= (fetched live) | Used |
| SENDTO mailto, DIAL tel:, geo:, SHOW_ALARMS, still-image camera | developer.android.com/guide/components/intents-common | Used |
| LauncherApps profiles | developer.android.com/reference/android/content/pm/LauncherApps | Used for work/cloned profiles |

Usage-access (most-used apps / screen time) was **skipped**: it is optional,
needs a user grant through the official settings flow, and is recorded here
as NOT VERIFIED rather than half-built.

## Results

| # | Check | Result | Evidence |
| --- | --- | --- | --- |
| 1 | Inventory count vs ground truth | PASS | Ours 45 launchable packages; `cmd package query-activities` MAIN+LAUNCHER distinct packages 45; missing 0, extra 0 |
| 2 | 20-app sample comparison | PASS | First 20 launchable packages (sorted): 20/20 present in inventory |
| 3 | User packages without launcher icons | PASS (expected) | `pm list packages -3` = 23; inventory is launchable-only by design, so non-launchable packages are correctly absent |
| 4 | Newest apps vs dumpsys dates | PASS | Reply named the newest by update; top-3 `lastUpdateTime` values from the cache matched `dumpsys package` exactly (3/3). Examples of real names (allowed three): Pocket Jinn (just reinstalled), and two system apps updated recently |
| 5 | "which apps do I have?" | PASS | Debug broadcast: "You have 45 apps… The full list is on screen." |
| 6 | Exists (installed) | PASS | "do I have YouTube" → "Yes, YouTube is installed, version 21.47.483." |
| 7 | Exists (not installed) + store offer | PASS | "do I have Spotify" → "No… Want me to open the Play Store page?"; answering "yes" produced the Play Store notification handoff |
| 8 | Install date question | PASS | "when did I install YouTube" → 31 Dec 2008, last updated 26 Nov 2026 — identical to `dumpsys package` firstInstallTime/lastUpdateTime |
| 9 | Hinglish questions | PASS | "kya mere paas YouTube hai" → correct yes with version |
| 10 | Count by category | PASS | "how many music apps do I have" → 0 (truthful on this tablet) |
| 11 | Device info | PASS | Model, Android 12, battery 23%, 91.3 GB free of 110.0 GB, 1.1 GB RAM available, Wi-Fi (never the network name) |
| 12 | Alias by voice | PASS | "call YouTube 'yt'" → remembered; "open yt" → YouTube notification handoff |
| 13 | Live refresh: install | PASS | Tiny throwaway APK (8.5 KB, built for this test) installed with `adb install`; within ~5 s "do I have JinnTestApp" → Yes, count 45 → 46, newest named it |
| 14 | Live refresh: uninstall | PASS | Same APK uninstalled with `adb uninstall`; seconds later the same question → No |
| 15 | "play music" with zero music apps | PASS | Honest "No music app is installed…" + Play Store offer |
| 16 | "play Arijit Singh on YouTube" skill | PASS (handoff) | Reply "Opening that search for you."; intent handed off by notification because the tablet was locked |
| 17 | Direct foreground open of other apps | NOT VERIFIED | Device locked; opens went through the notification handoff by design. Owner to confirm unlocked |
| 18 | WhatsApp / Telegram live sends | NOT VERIFIED | Neither app is installed on the test tablet. Link formats are doc-verified and unit-tested; sends stop at a pre-filled draft by design; only the test contact is accepted (unit-tested) |
| 19 | Spotify skill live | NOT VERIFIED | Spotify is not installed on the test tablet; URL form doc-verified, intent builder unit-tested |
| 20 | Maps / Chrome / Gmail / Phone / Messages / Camera / Calendar / Clock skills live | NOT VERIFIED | Intents doc-verified and unit-tested only; not run live this round |
| 21 | Uninstall live | NOT VERIFIED | Not performed on the owner's apps. Tool is risky-confirmed and opens the system dialog (unit-tested) |
| 22 | Usage access (most used / screen time) | NOT VERIFIED (skipped) | Optional feature, needs the user's Usage access grant; not requested |
| 23 | `QUERY_ALL_PACKAGES` absent | PASS | `aapt2 dump permissions` on the built APK: not requested |
| 24 | Cold start with inventory | PASS | After force-stop, `am start -W` WaitTime 3026 ms; private cache file (12 KB, mode 600) present within ~6 s; scan runs on a background thread and the cache loads first, so startup is not blocked |
| 25 | RAM | PASS (recorded) | `dumpsys meminfo` TOTAL PSS ≈ 2.0 GB for the whole app (speech/wake/LLM models dominate; the inventory cache file is 12 KB) |
| 26 | Background / locked answers | PASS | Questions answered by debug broadcast while locked and after HOME |
| 27 | Exact swipe-away then ask | NOT VERIFIED | The lock screen blocks the recents gesture; owner to confirm unlocked |
| 28 | "My apps" screenshots: phone/tablet, rotation, dark mode | NOT VERIFIED | Blocked by the lock credential this round; layout uses the existing responsive helpers and common widgets |
| 29 | Privacy: labels to the LLM | PASS (code-inspected) | Labels are sanitized (one line, quotes/control chars stripped, 40 chars, package only when it matches a strict pattern) and only the top-5 matched apps are included in the prompt context |
| 30 | Automated tests | PASS | `flutter analyze` clean; full suite 148/148 tests (Stage 10 file adds inventory scan/search, router phrases incl. Hinglish, every inventory tool, ambiguity, category resolution incl. saved preference, test-contact guard, and skill intent builders) |

## What the owner should try by voice

1. Unlock the tablet, open Pocket Jinn, then say: "Hey Jinn, which apps do I have?"
2. "Do I have Spotify?" — then say "yes" and check the Play Store page opens.
3. "When did I install YouTube?"
4. "Kya mere paas YouTube hai?" and "Mere phone mein kaun kaun se apps hain?"
5. Open Settings → Your apps: check the count and time, tap Refresh, then
   "See all my apps" — search "insta" (if installed), tap a category chip
   such as Music, switch Sort to Newest, tap an app to open it, long-press
   for its info.
6. Install any small new app, then ask "Open the app I installed yesterday"
   (or "today"), and "Newest apps".
7. Install two music apps (for example Spotify and YouTube Music), then:
   "Play music" → answer with one name (Jinn asks once, then remembers);
   ask "play music" again on another day to feel the saved choice.
8. "Play Arijit Singh on Spotify" (or on YouTube).
9. With WhatsApp or Telegram installed: "Send hi to Sarthak on WhatsApp" —
   the chat opens with the text ready; check it, then press send yourself.
   (In this build only the test contact can be messaged this way.)
10. "Call YouTube 'yt'", then "Open yt".
11. "What can you do in WhatsApp?"
12. "Uninstall [a throwaway app you just installed]" — confirm, then use
    Android's own uninstall dialog.
13. Start a conversation, ask two or three things in a row without the wake
    word, then say "bye" and check Jinn stops listening and answers goodbye.
14. Swipe Pocket Jinn away from Recents, then ask (by voice after unlocking
    with the wake word, or by debug broadcast) "Do I have YouTube?" and
    confirm it still answers.
