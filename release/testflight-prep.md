# TestFlight prep: readiness audit, observation checklist, test group, criteria

Written 22 November 2026 against version 0.1 (build 1), commit after 403632e.
Audited by reading the code, building Debug and Release, a fresh install in the iPhone 18 Pro simulator, and the engine tests (216 passing). Not run on a physical iPhone; nothing below about real-device behaviour is verified.

**The current, actionable list is `release/current-blockers.md` (23 Nov 2026).** This file is the background.

The point of this TestFlight is to learn, not to ship features. Read section 1 before inviting anyone, section 2 while watching people, and section 4 before deciding what to build next.

---

## 1. Readiness audit

### Verdict

The daily product is ready to be watched by a small group. The release scaffolding around it is not. Nothing in the core loop needs to change before testers see it. Five things outside the core loop do, and none of them is large.

### Must fix before inviting external testers

| # | Item | Why it blocks | Status |
|---|------|---------------|--------|
| B1 | ~~**No app icon.**~~ | App Store Connect rejects an upload with no icon. | **Fixed:** placeholder icon in `Assets.xcassets/AppIcon`; a Release device build compiles with it. Replace before the store. |
| B2 | **No signing team.** This Mac has 0 signing identities; exact steps in `release/distribution.md`. The App ID also needs the HealthKit and Time Sensitive Notifications capabilities, both already in `HealthKit.entitlements`. | No archive without it. Automatic signing adds both capabilities to the App ID; check they appear after the first archive. | Open. The founder, in Signing & Capabilities. |
| B3 | **No privacy policy URL, support URL or feedback email.** | External TestFlight goes through Beta App Review, which asks for test information and contact details; a HealthKit app must have a privacy policy regardless. a single static page is enough. | Text written: `release/privacy-policy.md`. Needs a contact email, then publishing. |
| B4 | **Reminder delivery never checked on a real phone** (audit D2). | Reminders are a headline feature and the most likely to fail silently: a tester who never gets one will assume ALBERT is broken. | Open. Solved by B6: install through internal TestFlight on the founder's iPhone (no cable needed) and run `release/reminder-device-checklist.md` once. |
| B5 | **Upgrade path between builds.** Once testers have real data, every new build must open the old store. Schemas are at V12 with a migration plan, but no build has ever been installed over a previous TestFlight build. | Losing a tester's record ends the test for that person and poisons the trust signal for everyone. | Process, not code. Before each upload: install the previous build, add a dose, a correction, a weigh-in and a document, then install the new build over it and check all four. |
| B6 | **Run it yourself first.** the founder, internal TestFlight, real stack, real phone, at least three dose days before external invites. | The simulator cannot show reminder delivery, Focus behaviour, one-handed reach, VoiceOver, or how it feels at 7 a.m. | Open. |

Fixed in this pass:

| # | Item | Evidence |
|---|------|----------|
| F15 | **Crash: non-Latin digits.** The document date reader and the Your Record "last N days" search matched any Unicode digit (for example Arabic-Indic ٣) and then force-unwrapped `Int(...)`, which returns nil for them. A scan or PDF with such a date, or a typed search, would crash. Patterns now match `0-9` only. | Engine test `nonLatinDigitsAreIgnoredNotFatal`. |
| F16 | **Export compliance prompt on every upload.** Added `ITSAppUsesNonExemptEncryption = NO`. The only cryptography is a SHA-256 fingerprint on backups (integrity, exempt). | Build setting, both configurations. |
| F17 | **Tester and reviewer documents described an older app.** `testflight-script.md` told testers to use per-entry "Remind me" switches, "Original start date" and "Has an end date", none of which exist now, and promised the alert text "You have a scheduled entry". `privacy-inventory.md` and `review-notes.md` said Apple Health is not built and that alerts never name an entry (they can, if the person chooses). | All three rewritten or corrected in this pass. |

### Should fix before external invites (small, would otherwise pollute what we learn)

1. ~~**Four nouns for one thing.**~~ **Fixed (F18).** A new user met "Add your first peptide" on Home, then "Dose Tracker", "My Protocol", "Nothing in your stack yet" and "Add an entry" on the Doses tab, all for the same object. Now: one item is a *peptide*, the set is the *stack*, and the tab is titled *Doses*, as the tab bar says. Across Home, Doses, the editor, the peptide screen, Reminders, Data and the backup summary. *Entry* now means only a logged record ("Edit entry", "Delete entry" on a dose), and the private lock-screen wording keeps "an entry in your plan" on purpose. The CSV column header "Entry" is unchanged so existing spreadsheets keep working.
2. ~~**The Data tab's privacy line did not mention the phone's own backup.**~~ **Fixed (F19).** It now says records stay on the iPhone, with no account, server or analytics, and that an iCloud or computer backup of the iPhone includes ALBERT's records, photos and documents, while Apple Health records are left out (true in code: the Health cache sets `isExcludedFromBackup`). The Erase footer now lists documents, supplements and check-ins, which erase already removed. Still open from audit D8: the records store uses SwiftData's default file protection, which has not been chosen deliberately. Photos and documents already use `completeUnlessOpen`.
3. ~~**Weekday buttons were 36 pt tall.**~~ **Fixed (F20).** Weekday buttons and "Add and start another" are now 44 pt with the whole cell tappable (a tap near a cell's corner selects it; observed). Selected days use the theme colours, which also fixes white-on-mint contrast in dark mode. Checking the same screen at the largest accessibility text size found three more problems, also fixed and observed: "Usual amount" broke into syllables and "mg" split across lines (the label now sits above the field); the pinned add bar covered about 60% of the screen (at accessibility sizes it is now the form's last section); and the plan read-back was cut off ("Next dose M…"; it now wraps).

Also fixed after that pass (F21): Home's search and + circles now grow with text size up to 64 pt, with the icons capped to fit, and the Records document tile's icon is capped the same way. The Repeats and Runs values ("Selected weekdays", "For a number of weeks") now wrap instead of truncating to "Sele…kdays". Observed at the default and largest sizes.

### Observe in the wild, don't fix yet

These might be problems, but guessing would mean building on opinion. Watch for them (section 2) and fix what testers actually hit.

- Setup speed on a real phone with a real stack (the simulator measured about a minute for two entries, with tool latency).
- Whether "When it started: Earlier" is found without help, and whether people trust the computed week and day.
- Whether the week grid is read or ignored.
- Whether people use the site chips' history or pick by habit.
- Reminder fatigue: who turns reminders off, and when.
- Whether anyone opens Your Record unprompted, and whether plain-word search finds what they expect.
- Reminders stop after 60 days or 48 alerts without opening the app (audit D5). Unlikely inside a test window.
- A blend's "Contains" amounts when the logged amount differs from the usual (D10).
- A paused-today entry hides that day's receipt on Home (D12, carried over, not re-checked).

### Privacy posture and App Review risk

Solid:
- No network code, no analytics, no SDKs, no account. Privacy manifest present. Notification text private by default; showing a name is an explicit choice. Apple Health is read-only, cached outside device backups, never exported.
- Debug launch arguments and "Load sample data" are compiled out of Release (`#if DEBUG`; previously confirmed absent from the Release binary).

Review risks to prepare for (Beta App Review is lighter than App Review, but uses the same guidelines):
- **The peptide context.** A reviewer seeing a syringe tab icon, "injection site" and "peptide" may ask whether the app facilitates unapproved drugs. The answer, already in `review-notes.md`: the person types every name and amount; there is no substance library, no sourcing, no dosing, no calculation. Keep screenshots and descriptions on the fictional "Sample Peptide" names. Never name a specific compound in store or TestFlight copy.
- **Health data (guidelines 5.1.1 and 5.1.3).** Needs the privacy policy (B3) and must say which Health types are read.
- **Tester messages are part of the product.** Nothing in the app suggests a dose or a change; never do it in a message to a tester either.

### Already solid (with evidence)

| Area | Evidence |
|------|----------|
| Schedule engine: weekly, every N days, weekdays, on/off blocks, cycles, pauses, time zones, plan revisions | 216 engine tests |
| Mid-cycle starts without invented history (`trackedFrom` on Today, week grid, Your Record) | Engine tests; observed in the simulator |
| First run to a calm Today, two entries | Observed, about 60 seconds |
| Logging in three taps, receipts, Undo, corrections, correction history | Observed; engine tests |
| Backup round trip with fingerprint, duplicate-safe restore, truncated file refused | Observed; engine tests |
| Saves survive an immediate force-quit | Observed (audit F9) |
| Reminder queue: correct days, never on days off or after an end date, no duplicates, cleared on log | Observed in the simulator via the real pending queue |
| Empty states on Home, Doses, Progress | Observed on a fresh install today |
| Release build excludes debug hooks | Observed (audit F6) |

Not covered at all: VoiceOver anywhere, any device other than the iPhone 18 Pro simulator, non-English, performance with a year of real history.

---

## 2. Real-user observation checklist

Use one copy per tester, in the private Pulse sheet (see the Founder Pulse doc, section 2.5). Record counts as counts ("3 of 5"), with dates and the person's own words. Nothing is collected by the app; everything here comes from watching or asking.

**Watch, don't help.** When someone stalls, count to ten, then ask "What are you looking for?" Note the answer verbatim before helping. Every time you help, that is a finding.

Testers will be entering their real stack. It stays on their phone. Screen recordings will show real names and amounts; ask before recording, and offer to have them rename entries for the session if they prefer.

### Setup (first session, observed)

| Check | Measure | Notes to capture |
|-------|---------|------------------|
| Real stack in without help | Entries added / entries they run; number of times you helped | Which entry was hardest and why |
| Time to a calm Today | Minutes from first open to Today showing their real day | Where the time went |
| Mid-cycle starts | Did they find "Earlier"? Did the computed "Week N of M · day X" match what they believe? | Any entry where it didn't match: write down their plan exactly |
| Cadence fit | Any schedule they could not express | Their words for the schedule ("5 on 2 off", "Mon/Thu", "every 3½ days") |
| Live read-back | Did they read the line above Add? Did it change what they entered? | Did it catch a mistake? |
| Vocabulary | Did "peptide / entry / stack / protocol" cause a pause? | The words they used instead |
| Reminders | Did they turn reminders on? Which mode? Private or named? | Their reaction to the permission explainer |
| First log | Taps and seconds for their first real dose | Did they check the site history before choosing? |

### Daily use (days 2–7, check-in on day 3 and day 7)

| Check | Measure | Notes to capture |
|-------|---------|------------------|
| "What's due today" is clear | Ask: "Without opening anything, what do you have today?" Right or wrong | What they looked at to answer |
| Logging speed | Seconds and taps for a normal dose (screen recording or watched once) | Hesitations, mis-taps |
| False "missed" | Count of times ALBERT said not logged / gap when it wasn't | Exact screen and day; this is a trust bug, fix first |
| Backdating | Did they log a dose late? Did it land on the right day? | Did they notice "for Sat, Nov 21" on the button? |
| Corrections | Did they correct anything? Did they use the receipt, the row, or Undo? | Any fear of breaking the record |
| Site history | Do they trust the "days ago" and the dot? | Any time it disagreed with their memory |
| Reminders | Arrived on time? Correct days only? Wording as chosen? Tap opened the right dose? Snoozed? | Anything that arrived on a day off, or didn't arrive |
| Reminders kept on | Still on at day 7? | If off: when and why |
| Opens on non-dose days | Rough count, from them | What they came for |
| Mistakes | Count of wrong entries they made | What made it easy to get wrong |
| Unsupported attempts | Things they tried that the app didn't do cleanly | Verbatim request; no promises |

### Trust and long-term signals (day 7 call)

| Check | Measure | Notes to capture |
|-------|---------|------------------|
| Your Record understood | Ask them to find their last dose of one peptide at a given site, and the number of doses last week | Did search find it? What did they type? |
| Find and correct without fear | Ask them to fix a past entry | Hesitation, or "will this break it?" |
| Still calm after a week | "How does opening it feel now compared with day one?" | Any screen that now feels busy or nagging |
| Double-tracking | "Are you still keeping Notes, a spreadsheet or another app? Why?" | The reason is the finding |
| Would they keep it | "If it disappeared tomorrow, what would you do?" | Exact words |
| Asked for advice | Did they ask ALBERT, or you, to tell them what to do? | Positioning signal, not a feature request |

---

## 3. Test group and script

### Who, in order

1. **The founder, internal, days 0–4.** Real stack, real phone. Clears B4 and B6, and is the only tester who can file "this is wrong" against the code the same day.
2. **Three multi-protocol users** (three or more peptides, at least one on/off cycle or weekday schedule, at least one started before the test). This is the user ALBERT is built for; most of the signal comes from them.
3. **One meticulous tracker** who currently keeps a spreadsheet or Notes log and will check ALBERT's numbers against it. The best detector of false "missed" states and wrong week counts.
4. **One single-weekly user.** The simplest case. If ALBERT feels heavy for them, Home is not calm enough.
5. **One person who uses large text or is less comfortable with apps.** Catches layout and wording issues the rest of the group will push through.

Six external testers in total. Not yet: colleagues who don't run a protocol (they can only react to the look), clinicians or coaches (they pull toward advice), and anyone recruited from a public post (no relationship for the day-7 call).

Invite in two waves: the founder first, then all six on the same day so their days line up.

### Script (for testers; the full step list is `release/testflight-script.md`)

Keep it short. The aim is to force the important paths once, then get out of the way.

**Day 0, 20 minutes, on a call or in person, think aloud:**
1. Install from TestFlight and open ALBERT. "Put in what you're running right now, the way you'd explain it to a friend." (Don't mention "Earlier" or the read-back.)
2. "Is today right?" Let them check every row.
3. "Turn on reminders however you'd want them."
4. "Log whatever is due today, or the last one you did."

**Days 1–7, on their own.** Three asks, sent on day 1:
- Use ALBERT for your normal routine. Log late at least once if it happens naturally.
- If anything looks wrong, take a screenshot (or describe it if the screenshot would show something private) and send it the same day.
- Keep your old method too if you have one; we want to know when you stop needing it.

**Day 3, two-minute message:** "Anything wrong or annoying so far? Have reminders arrived when expected?"

**Day 7, 15-minute call:** the trust and long-term questions above, then:
1. "Find your last dose of [one of their entries]."
2. "Fix something in the past: change a site or a time."
3. "Save a backup to Files." (Checks the export path on a real phone.)

---

## 4. Success and kill criteria

Six people is not a statistic. These are thresholds for a conversation with yourself, not a dashboard.

### Stop the test and fix first (any single occurrence)

- Any lost or altered record, including after a build upgrade.
- Today shows the wrong thing due on a real day (not a tester mistake).
- A false "missed" or gap that the tester did not cause.
- A crash on launch or while logging.
- A reminder on a planned day off, while paused, or after an end date.

### Good enough to keep going

- At least 5 of 6 get their real stack in without help, or with one hint at most.
- Setup under 5 minutes for a three-entry stack on a real phone.
- All 6 can answer "what's due today" correctly from Home on day 7.
- A normal log under 10 seconds once learned.
- At least 4 of 6 still have reminders on at day 7.
- At least 3 of 6 say they stopped or would stop double-tracking, for reasons other than "laziness".
- No tester describes ALBERT as stressful, nagging or judging.

### Signals that something fundamental needs to change

| Signal | What it would mean |
|--------|--------------------|
| 3 or more need help expressing a schedule | The cadence model doesn't match how people describe their protocols. Rethink setup, not copy. |
| Testers distrust the computed week/day and re-check it elsewhere | The mid-cycle promise isn't landing. Show the working, or let people state "I'm in week 3" directly. |
| Most never open Your Record, and don't miss it | The record is a back-office feature, not the product. Reconsider how much Home points at it. |
| Reminders turned off by half or more | Too many, wrong time, or wrong wording. Look at which mode they had. |
| Repeated requests for "what should I take" or "is this amount right" | Positioning: people expect an oracle. Decide how firmly to say "librarian", in onboarding and store copy, before scaling. |
| People keep double-tracking because they don't trust it | Trust, the core promise, is failing. Find the specific moment it broke for each person. |
| Single-weekly user finds it heavy | Home scales up but not down. |

Everything else that comes back is a list of improvements, ranked by how many of the six hit it.
