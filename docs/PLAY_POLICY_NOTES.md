# Play policy notes for the accessibility agent (Stage 11, Rung 4/5)

Written in simple words from the official Google Play policy pages
(checked December 2026):

- Developer Program Policy, "Accessibility API" section:
  <https://support.google.com/googleplay/android-developer/answer/16558241>
- "Use of the AccessibilityService API" page:
  <https://support.google.com/googleplay/android-developer/answer/10964491>
- October 2025 policy announcement (autonomous agents):
  <https://support.google.com/googleplay/android-developer/answer/16550159>

## What the policy says, in short

1. The Accessibility API is for helping people with disabilities use the
   phone. Only those apps may set `isAccessibilityTool=true` and behave
   like autonomous agents.
2. An app that **autonomously initiates, plans and executes actions** on the
   user's behalf is prohibited for normal apps. That includes changing
   settings, bypassing privacy controls, or acting without the user's
   knowledge or consent.
3. "Deterministic, rule-based automation" — a fixed script the human
   defined, like learned recipes from teach mode — is treated differently
   from an autonomous agent that plans its own steps.
4. Other apps that use the Accessibility API at all must document it in the
   Play listing, show a prominent in-app disclosure, get clear user consent,
   provide a demo video in Play Console, and prefer narrower APIs whenever
   possible.
5. The API can never be used to record calls, bypass security/privacy
   controls, or read passwords/payment screens.

## What it means for Pocket Jinn

- The personal/sideloaded build can keep Rung 4 (agent loop) and Rung 5
  (teach mode), with the on-screen STOP button, blocked-app list, confirm-
  before-risky-action, and a local audit log already in the app.
- **A public Play release will very likely need a build without Rung 4/5**
  (no accessibility service entry in the manifest), keeping Rungs 1–3:
  AppFunctions where available, discovered intents/shortcuts/skills, and
  deterministic learned recipes the user taught and confirmed. That build
  should differ only by omitting the accessibility service declaration, so
  plan the manifest entry as the single switch.
- Even Rung 3 replay must stay deterministic and user-visible: the user
  teaches it, confirms it, and can stop it any time.

This file is a summary for planning, not legal advice. Re-check the linked
policy pages before any public release.
