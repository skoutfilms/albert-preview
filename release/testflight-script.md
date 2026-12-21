# TestFlight script: version 0.1

Rewritten 22 November 2026 for the current build. The earlier script described per-entry "Remind me" switches and screens that no longer exist.
How the test is run, who is invited and what we are watching for is in `release/testflight-prep.md`. This file is the step list for testers.

## Before you start

- Use your real routine if you're comfortable; everything stays on your iPhone. ALBERT has no account and sends nothing anywhere. If you'd rather not, make up names and amounts.
- ALBERT records what you enter. It never suggests a dose, a site or a change. Questions about your protocol belong with your clinician.
- When something looks wrong, take a screenshot (or describe it, if the screenshot would show something private) and send it the same day with the build number (TestFlight › ALBERT).

## Day 0: set up (about 10 minutes)

1. Open ALBERT and tap **Add your first peptide**.
2. Type the name you use and your usual amount. Pick the unit.
3. Under **Repeats**, choose the schedule you follow: Weekly, Every N days, Selected weekdays, On / off blocks, or As needed.
4. Under **When it started**, choose **Earlier** if you're partway through, and pick the real first day.
5. Under **Length**, choose Ongoing, For a number of weeks, or Until a date.
6. Read the line above the Add button. It says what this plan means today, for example "Due today · Week 2 of 8 · day 3 of 5 on". Does it match what you believe? If not, note both.
7. Tap **Add and start another** for each remaining peptide; **Add to my plan** / **Add and finish** for the last one.

Expect: Home shows today correctly for every entry. Nothing before the day you added an entry shows as missed.

## Day 0: reminders

1. Data › **Reminders**. Turn them on and read the explanation before iOS asks.
2. Choose a mode: Priority peptide only, All active entries, or Choose individually. To star a priority peptide, open it from the Doses tab and tap the star.
3. Choose what the lock screen shows: **Private** (default) or the name. Tap **Send test reminder** and lock the phone.

Expect: the test arrives within a few seconds with exactly the wording shown in settings. Later reminders arrive only on scheduled days, never on planned days off, while paused, or after an end date.

## Every dose day

1. From Home, tap **Log** on the row that's due (or tap the reminder).
2. Choose a site. Each site shows how long ago it was last used across all your entries, and a dot in the colour of the entry that used it.
3. Check the button: it says exactly what will be saved ("Log 2 mg now"). Tap it.

Expect: a receipt with **Undo**. The Today line moves from "2 due" to "1 logged · 1 to go".

At least once during the week:
- **Log late:** open the log sheet, change **When** to yesterday. The button should read "Log … for <yesterday>".
- **Skip** a dose you didn't take: tap Log, then "Skip today instead" at the bottom.
- **Correct** something: tap a logged row, change the site or time, save. The receipt shows old → new, and the entry is marked Edited.

## Day 7

1. Tap the search button on Home (or Data › Your Record). Find your last dose of one peptide. Try a plain question, such as "when did I last use left thigh".
2. Fix something in the past from the result.
3. Data › **Save a backup**. Save it to Files. Note what the confirmation says it contains.

## What to tell us

- Where you hesitated, guessed or needed more than one try.
- Anything ALBERT said that wasn't true for you, especially anything shown as missed that wasn't.
- Whether reminders arrived when you expected, and whether you kept them on.
- Whether you still keep another log, and why.

## Known limits in this build

- Reminders are queued up to 60 days ahead (48 at most) and topped up when you open ALBERT.
- VoiceOver has not been tested on a device yet.
- English only. iPhone only, portrait only.
