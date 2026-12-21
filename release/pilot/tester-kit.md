# ALBERT pilot: tester kit

For the founder to run a four-week pilot with ten people. Sections 2, 3 and 7 go to testers; the rest are for the founder. The step list testers can follow on their own is `release/testflight-script.md`.

---

## 1. Screener (the founder sends; a Google Form or a plain message works)

Ask only about the *shape* of a routine, never which substances.

1. Do you currently follow a schedule for one or more injectables? (yes / no)
2. How many at the same time? (1 / 2 / 3 / 4+)
3. Which shapes? (once a week · certain weekdays · every few days · X days on, Y days off · a cycle of N weeks · as needed · a dose that steps up over time)
4. How do you keep track now? (memory · Notes · spreadsheet · another app, which · paper · a clinic portal)
5. iPhone model and iOS version (Settings › General › About)
6. Can you give it four weeks and two short calls (20 minutes at the start and end, 10 minutes on day 7)?
7. Do you use larger text, VoiceOver or other accessibility settings? (optional)
8. Best way to reach you.

**Selection:**
- 10 people in total;
- at least 3 with one weekly schedule only;
- at least 4 with two or more overlapping schedules, at least one of which is an on/off or N-week cycle;
- at least 1 who steps their dose up over time;
- at least 1 who uses larger text or is less comfortable with apps.

iPhone with iOS 17 or later only.

## 2. Installation path (testers)

1. Install **TestFlight** from the App Store.
2. Open the invitation email (or the public link the founder sends) on the iPhone and tap **Accept** or **View in TestFlight**.
3. Tap **Install**. ALBERT appears on the Home Screen with a green "A".
4. Open ALBERT. There is no account and nothing to sign in to.
5. Updates arrive in TestFlight. Install them when asked; your records stay.

If something goes wrong: in TestFlight › ALBERT › **Send Beta Feedback** (it includes a screenshot only if you choose one), or message the founder.

## 3. What we ask of you (send on day 1)

- Use ALBERT for your real routine for four weeks, the way you would if it were the only app you had. If you prefer, give entries made-up names; the schedules are what matter.
- Your records stay on your iPhone. ALBERT has no account, sends nothing anywhere and collects no analytics. We learn only from what you tell us or choose to show us.
- If anything looks wrong (especially anything shown as missed that wasn't), screenshot it or describe it and send it the same day.
- Keep your old method too if you have one. We want to know if and when you stop needing it.
- ALBERT records what you enter. It never suggests doses or changes, and neither will we. Protocol questions belong with your clinician.

### If your dose steps up during the pilot

On the day it changes, before you log: Doses › your peptide › **Edit plan** › change **Usual amount** › **Save**. Past doses keep their amounts. If you record a missed earlier dose later, it opens at the amount planned for that day. ALBERT can't yet hold the whole step-up schedule in advance, so tell the founder if that gets in your way.

## 4. Unassisted task script (the founder runs; observe, don't help)

Rules:
- Say: "Please think out loud. I won't help unless you're stuck."
- If they stall for 10 seconds, ask "What are you looking for?" and write the answer down word for word before giving a hint.
- Every hint counts as an assist.

| # | When | Task, as said to the tester | Success | Record |
|---|---|---|---|---|
| T1 | Day 0 | "Put in what you're running right now, the way you'd explain it to a friend." | Every schedule entered, and Today matches what they expect today | Minutes; assists; any schedule they couldn't express (their words); did they find Earlier; did they read the line above Add |
| T2 | Day 0 | "Log whatever is due today, or the last one you did." | Saved with the right day, amount and site | Seconds and taps; did they look at the site history |
| T3 | Day 0 | "Turn on reminders the way you'd want them." | Mode chosen; permission given or knowingly declined | Mode; private or named; Time Sensitive |
| T4 | Day 7 | "Find your last dose of [one of their entries] and where you put it." | Found in under 30 seconds | Path used (search, Doses, Home); seconds; "How sure are you that is right, 1 to 5?" |
| T5 | Day 28 | "Something in your history is wrong. Fix it: change the site or the time of one past dose." | Corrected, and they can say what changed | Assists; did they see the receipt or Undo; any fear of breaking the record |
| T6 | Day 28 | "Send yourself a copy of your whole history." | A backup or CSV saved to Files or sent, and opened elsewhere | Which export; could they open it |

## 5. Check-ins and feedback questions

**Day 3 (message):** "Anything wrong or annoying so far? Have reminders come when you expected?"

**Day 7 (call, 10 minutes):**
1. "Without opening anything, what do you have today?" Then open ALBERT: was it right?
2. Open Data › Your Record and read me the **By schedule, last 4 weeks** lines for each peptide, including the small grey line. (Or send a screenshot, only if you want to.) Then: "Does that match what you think happened?" Definitions: `measurement.md`.
3. Task T4.
4. "Has ALBERT ever said something was missed or due that wasn't?"
5. "Are reminders still on? Has one come on a day off, or not come?"

**Day 14 (message):** "Still using it? Anything that's starting to annoy you?"

**Day 28 (call, 20 minutes):**
1. Read the By schedule counts again.
2. Tasks T5 and T6.
3. "What else do you keep this record in (Notes, a spreadsheet, a clinic portal, paper, another app)? Has ALBERT replaced it, sat alongside it, or not stuck? Why?"
4. "If ALBERT disappeared tomorrow, what would you do?"
5. "Where did it get in your way? What did you try that it couldn't do?"
6. "How does opening it feel now compared with day one?"
7. Show the visit-summary mock-up: "Before an appointment, would you use this? Who would you give it to?"
8. The neutral pricing questions (decision memo, "Willingness to pay"). No offer, and no money, unless the founder has approved one.

## 6. How to read engagement fairly

Count scheduled chances, not calendar days.
- A weekly tester has 4 chances in four weeks. A tester on 5 on / 2 off has about 20.
- Planned days off, pauses, and days before the entry was added are never chances. The **By schedule** section in Your Record counts exactly this way.

**Measures per tester** (definitions: `measurement.md`):
- **On the day:** logged − "taken on a different day", out of scheduled ("4 of 4", "17 of 20"). A dose *written down* the next day but *taken* on the scheduled day counts here.
- **Answered:** (logged + skipped) out of scheduled.
- **Written down later** and **corrected since** are recorded separately. They describe how the record was kept, not whether the dose happened.
- **Week-4 active:** answered at least one chance in days 22–28. For a weekly user that is a single chance, so treat one weekly miss as a question to ask, not a churn signal.

**Below about 20 people, write counts, not percentages.**

## 7. Consent note (read at the start of the day-0 call)

"Everything you enter stays on your phone. We won't see it unless you choose to show us, by reading numbers aloud, sharing a screenshot, or sending an export. You can rename entries for any recording. You can stop at any time, and you can delete ALBERT, which deletes everything in it. We'll keep notes of what you say under a code, not your name, and delete them when the pilot ends unless you tell us we may keep a quote."

## 8. Scorecard

One row per tester in `scorecard.csv`; open it in Numbers or Sheets. Keep it private, outside this public repo, once real data goes in.
