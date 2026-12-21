# What blocks real testers, as of 23 November 2026

This is the one list to act on. The background is in `release/testflight-prep.md`, and the account steps, with exact screens, are in `release/distribution.md`.

**The blunt version:**
- The code is not what's stopping you. Nothing has run on a real iPhone yet, and three of the riskiest things (reminders on a locked phone, Apple Health, real document photos) can't be proven in the simulator.
- Until you have used ALBERT on your own phone for a few days, inviting anyone else means testing on them.

## Must be true before any external tester

| # | What | Who | Status | Done when |
|---|---|---|---|---|
| 1 | **Join the Apple Developer Program** ($99/yr). Nothing else on this list can start without it. | The founder | Open | The welcome email arrives, and Account › Membership details shows a Team ID |
| 2 | **Sign, archive and upload build 2** | Claude, once the Team ID exists; the upload needs the founder's go-ahead | Ready. `release/archive.sh` is tested, and an unsigned Release build succeeds | Build 2 shows in App Store Connect › TestFlight |
| 3 | **Publish the privacy policy** | The founder supplies a contact email; Claude fills it in and pushes | Text written (`release/privacy-policy.md`, about 385 words). **Missing the contact email** | A public URL that opens without signing in. The file's GitHub page works, because the repo is public |
| 4 | **The founder uses it on his own phone for at least 3 dose days** (internal TestFlight, real stack) | The founder | Open | Today was correct every day; nothing looked wrong that he didn't report |
| 5 | **Reminders on a locked phone**: `release/reminder-device-checklist.md`, 15 steps | The founder, during #4 | Never run | All 15 pass. A tester who never gets a reminder will assume ALBERT is broken |
| 6 | **Apple Health once on a real phone**: `release/health-import-device-checklist.md` | The founder, during #4 | Never run | The permission sheet appears, refusing it breaks nothing, and weight, steps and workouts appear when allowed. Beta App Review may try it |
| 7 | **Install a build over a build** with real-shaped data, before any second build reaches testers | The founder + Claude | Process. The store has gone V9 → V10 → V11 → V12 in this round; the simulator upgrade passed, but a device upgrade has never been tried | A dose, a correction, a removed entry, a weigh-in with a photo and a document all survive the update |
| 8 | **Beta App Review test information**: description, feedback email, contact phone, review notes | The founder, in App Store Connect | Notes drafted (`release/review-notes.md`) | Submitted for review |
| 9 | **Screen out shapes ALBERT can't hold yet** (see the list below) | The founder, in the screener | Screener written (`release/pilot/tester-kit.md` §1) | No tester's main schedule is one ALBERT can't express, or they've been told plainly |

**Schedules ALBERT cannot express today.** These are first-run blockers for anyone who runs them:
- **Twice a day** for the same peptide. The second dose is recorded but answers nothing.
- **A step-up ladder written in advance.** The person edits the amount on the step-up day instead.

## Should fix soon, not blocking

- **The placeholder icon** (cream "A" on spruce). It's fine for TestFlight; replace it before the App Store.
- **No in-app camera for documents.** Testers take the photo in Camera, then attach it from Photos. That's one extra step; watch whether anyone gives up.
- **Swiping away a weigh-in in a document's "Added from this file" list** keeps it in Removed entries but shows no receipt.
- **VoiceOver has never been run.** Run a 10-minute pass on the founder's phone during #4.
- **Backups and CSVs are plain text.** The app and the privacy policy say so. Encryption is a later decision.

## Observe in the wild; don't fix in advance

- **Real document photos**: glare, angle, InBody layouts, multi-page lab PDFs. The confirmation gate means a bad read can waste a tester's time but can never change the record. Count how often people give up.
- **Stacks of five or more**, and reading the week grid at a glance with that many.
- **Fixing a wrongly entered plan versus changing it**: ALBERT can't tell the difference (see `release/pilot/measurement.md`).
- **Travel across time zones.**
- **Reminders when the app isn't opened for weeks.** At most 48 are queued, up to 60 days ahead, and they're refreshed every time the app opens.
- **Speed and battery on an iPhone 14** (iOS 17 is the minimum).

## Checked in this pass and found sound

- **Release builds** contain no debug hooks: sample data, the pinned clock, the Health fixture and the receipt timer override are all debug-only.
- **Removing or putting back** a dose re-syncs the reminder queue.
- **Document photos** have their orientation corrected before text recognition.
- **Attachments, photos and the Health cache** are written with file protection.
- **The store** migrated V9 → V10 → V11 → V12 in the simulator with data intact.
- **588 engine tests pass.**
