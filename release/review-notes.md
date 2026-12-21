# App Review notes and store copy — DRAFT

Drafted 21 November 2026 against version 0.1 (build 1); claims about reminders, Apple Health and documents corrected 22 November 2026. Nothing here has been submitted. The step-by-step reviewer walkthrough below predates the current first-run screens; refresh it from `release/testflight-script.md` before submitting.
Before submitting: remove any claim the shipping build does not support, and re-read the current App Review Guidelines for health-related apps.

## Review notes (paste into App Store Connect)

ALBERT is a personal record-keeping app. A user enters a schedule they already follow and logs entries against it. The app displays that schedule and history back to them.

What the app does not do:
- It does not recommend, calculate or adjust any dose or amount. Every number shown was typed by the user.
- It contains no library of substances and no health, medical or treatment information.
- It does not diagnose, treat or interpret results.
- It has no account, no network access, no analytics and no third-party SDKs. All data stays on the device unless the user exports a file.

No login is required. To review the main workflow with made-up data:

1. Open Doses and tap +. Create an entry named "Sample", amount 1, unit mg.
2. Set "Original start date" to 16 days ago. Set Repeats to "On / off blocks", 5 days on and 2 days off. Save.
3. Open Home. The entry shows which week and day of the plan it is, and a Log entry button on scheduled days.
4. Tap Log entry, choose a site, and Save. The row shows a receipt with Undo.
5. Add a second entry and log it at the same site. The site list shows when each site was last used across both entries.
6. Open History, tap an entry, change its date, and Save.
7. Open Progress, tap +, enter a weight and Save. The summary shows the latest reading; a 7-day average and change appear once there are enough entries. The app does not relate weight to any entry.
8. Open Data and tap "Export history (CSV)".

Notifications are optional and requested only when the user turns reminders on in Data › Reminders. Alert text is private by default and names an entry only if the user chooses that; it never includes an amount or site. Time Sensitive delivery is off unless the user turns it on.

Apple Health access is read-only (weight, steps, workouts), requested only when the user connects a category, and never written to or exported. Documents the user attaches are read on the device only when they ask, and values are added only when they confirm each one.

## Store listing — draft

**Name:** to be chosen and checked for availability.

**Subtitle (30 characters max):** Schedules, sites and history

**Promotional text:** Keep your existing schedules in one place, on your phone.

**Description:**

Track your existing schedules in one place. See what is due today, record the site you used, and keep a history you can export.

- Enter a plan you are already partway through. ALBERT counts from the date it really started.
- Weekly, every few days, chosen weekdays, repeating on/off blocks, or as needed.
- Planned days off are shown as days off, never as missed.
- One site history across everything you track, so you can see where you last logged.
- Correct or backdate any entry. Your history updates to match.
- Blends are logged once, at one site.
- Optional reminders, private on the lock screen unless you choose otherwise.
- Record your weight with a note and see the latest reading and the 7-day trend side by side.
- Export to CSV, save a backup, and restore it on a new phone.
- No account. No ads. Nothing leaves your phone unless you export it.

ALBERT is a record-keeping tool. It does not give medical advice and does not recommend or calculate amounts.

**Keywords:** to be researched. Do not add terms for features the build lacks.

**Category:** Health & Fitness (confirm; Productivity or Medical carry different expectations).

**Age rating, price, territories:** to be decided.

**Support URL / Privacy Policy URL:** required, not yet created.

## Screenshots

Use the debug "Load fictional demo" data or the TestFlight script's made-up entries. Suggested set: Today showing "Week 3 of 8", the log sheet with site history, History, Doses with a blend, and the Data tab.

## Claims to keep out unless they become true

- Anything about results, effectiveness or what is "working".
- Sync between devices (not built).
- Apple Health beyond reading weight, steps and workouts (no writing, no other types).
- Any interpretation of lab results or body-scan values (the app reads numbers only when asked and never judges them).
- "Encrypted" (exports are plain files; on-device protection is the system default).
