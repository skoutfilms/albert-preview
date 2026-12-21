# ALBERT: next milestone decision memo

22 November 2026, revised the same day for build 2 · version 0.1.
Labels: **[E]** evidence in this repo · **[A]** assumption, mostly from the founder's own routine · **[T]** proposed threshold, not yet validated · **[H]** commercial hypothesis.

## Decision

**Stop building features. Put ALBERT on ten real iPhones for four weeks and measure whether people keep answering their scheduled doses in it without being asked.** Everything in the next month either makes that pilot possible, keeps it safe, or makes it measurable. The one blocker only the founder can clear is Apple Developer enrollment and signing (see `release/distribution.md`).

## What is real today, and how we know

Three kinds of evidence, each proving something different:
- **Engine tests:** the pure Swift package (`ios/AlbertCore`, 588 tests) proves rules and calculations. They don't touch the screen, storage, notifications or iOS.
- **Simulator observation:** someone performed the steps in the iPhone 18 Pro simulator (iOS 27.2) with fictional data, and saw the result on screen or in a debug report. This proves the app wiring, but not hardware, delivery, accessibility or performance.
- **Unsigned device build:** a Release archive for a real iPhone (`generic/platform=iOS`, build 2) compiles and contains the icon and privacy manifest. This proves only that it builds for the device architecture. It has never been signed, installed or launched on a phone.

**No row below has device evidence. Nobody but the founder has used ALBERT.**

| Feature | Engine tests prove | Observed in the simulator | Still unverified (device, accessibility, real data) |
|---|---|---|---|
| Scheduling: weekly, weekdays, every N, on/off, cycles, pauses, mid-cycle start, plan revisions | Positions, statuses, end dates, DST and leap days, revisions in force on past days | Two-entry setup to a calm Today in about a minute; four-entry demo stacks; a mid-cycle start | Time-zone travel on a phone; VoiceOver in the plan editor |
| Counting against the schedule (by schedule; without a record) | Weekly = 4 chances; days off and pauses excluded; changes midway; both summaries agree | Both summaries read 5, then 4 after logging one; "written down later" appears | Real four-week use; testers reading it correctly |
| Step-up (change of usual amount) | Past days keep the planned amount; schedule and reminder queue unchanged; old plans still decode | 250 → 300 mcg: next shows 300, past log stays 250, a past missed dose opens at 250 | A real titration routine |
| Reminders: priority, modes, private lock screen, snooze, deep link | Queue contents, no duplicates, days off and end dates respected, landing states | 25 to 48 requests queued; test alert delivered; lock-screen wording; tap opens the dose; alert cleared after logging | **Delivery on a locked phone, app closed, Focus, Time Sensitive, after reboot, 60-day top-up** (`reminder-device-checklist.md`, 15 steps) |
| Site history across peptides | Latest per site; corrections and deletions recalculate | Chips with "days ago" and owner dot | Real rotation over weeks |
| Corrections, Undo, revert, correction history | Undo never overwrites a newer change; revert; history in backups | Receipts old → new; Undo in place; Edited marks | VoiceOver announcements |
| Supplements and medications | Schedules and summaries | Log, filters, Home section | — |
| Progress photos and compare | Backup round trip byte for byte | Save, replace, remove, compare | Camera roll on a phone; VoiceOver |
| Document value reading | Field parsing on fictional text; non-Latin digits safe | Fictional images: clean, blurred, tilted, sideways, dim, glare, stripes, multi-page PDF | **Any real InBody or lab document**; accuracy of the confidence badges (`document-reading-device-checklist.md`) |
| Searchable record | Query parsing and results | Search, intents, widen, CSV of a search | Speed with years of data on a phone |
| Backup and restore, CSV | Fingerprint, tamper refusal, duplicate-safe restore, truncated file refused | Export and restore through debug hooks | **The iOS file pickers (D9)**; restore on a second phone; opening a CSV in Numbers or Sheets |
| Apple Health import | Mapping and caching rules | Simulated records only | **Live HealthKit** (`health-import-device-checklist.md`) |
| Accessibility | — | Largest text sizes on Home, the plan editor and Today; dark mode | **VoiceOver anywhere**; Switch Control; contrast on a real screen |

## The twelve questions

**1. What recurring job makes someone return?**
On each scheduled day: see what is due across the whole stack, record it in seconds (amount, time, site), and trust that the record is right, so nothing is doubled, missed or put in the same spot. The return rhythm is set by the schedule, not by the app: a weekly person needs ALBERT about 4 times a month, a 5-on/2-off person about 20 times. [A] Secondary jobs: a weigh-in, and looking something up before an appointment. [A]

**2. What must ten real users teach us?**
Five things, in order:
- whether people can put their real schedule in without help (the cadence model fits real protocols);
- whether they answer their scheduled doses in ALBERT, unprompted, for four weeks;
- whether they trust it enough to stop keeping a second record;
- whether reminders arrive and stay on;
- whether anything would make them pay.

Each person also does the five core tasks once: set up, log, correct a mistake, find an older record, export.

**3. How do we recruit the first fifty qualified testers?**
Qualified means:
- currently running at least one injectable on a schedule;
- on an iPhone with iOS 17 or later;
- willing to use ALBERT for 4 weeks and take two short calls.

Sources, in order:
- (a) the founder's own network, for the first 10;
- (b) two referrals asked of each of those;
- (c) coaches and clinic staff who work with clients on injectable protocols;
- (d) communities (GLP-1 and peptide subreddits, Discords, Facebook groups), only with moderator permission and as a founder asking for testers, never as an advert.

The screener asks for schedule *shape* (weekly, weekdays, cycles, how many at once), never substance names. [H] It will take roughly 3 screener responses per qualified tester, so plan for 150.

**4. Which assumptions come mainly from the founder's experience?** [A] Each is tested in the pilot:
- that people commonly run more than one protocol at once;
- that site rotation across compounds is a real worry;
- that mid-cycle starts are the norm;
- that people already double-track in Notes or spreadsheets;
- that privacy on the lock screen matters;
- that weight is the main progress number;
- that documents (InBody, labs) are worth attaching;
- that supplements belong in the same app;
- that a calm, factual tone beats streaks.

One gap stands out: **titration**. Many people on GLP-1s step their dose up every 4 weeks (for example 2.5 → 5 → 7.5 mg). ALBERT keeps one usual amount per plan. The person can log a different amount, but the plan can't express the step-up. This came from reading the model, not from users. Expect it in setup feedback.

**5. Which customer and product focus has the strongest case?**
Lead with **people managing two or more injectable schedules at once**, and make sure the bridge user is excellent: someone on a weekly prescribed GLP-1 who has added one more thing.

Why:
- The multi-schedule person is where ALBERT is clearly different (overlapping cycles, off-blocks, cross-protocol sites, mid-cycle starts).
- The weekly GLP-1 market is far larger but crowded and often served free. [H]

Keep all copy, screenshots and store text compound-neutral; naming unapproved compounds is an App Review and partner risk. The pilot tests this choice directly: compare the two cohorts (see question 7).

**6. Which partner could create immediate user value?**
In the next month: **one coach or clinic with 10–20 clients on scheduled injectables.** They bring qualified testers and a reason to keep records, and they can tell us what a useful patient summary looks like.

Later: a prescriber or pharmacy that issues the schedule as a **plan file** (QR or link) that ALBERT imports exactly. That would remove setup errors and capture titration. It is hypothesis only until a partner says they would issue one. [H]

**7. What measurable improvement should users experience?**
- **More scheduled doses answered on the day.** The share of each person's scheduled doses that are logged or skipped in ALBERT that day, rather than later or never. [T] Good: a median of at least 80% by week 4.
- **Faster recall.** "When and where did I last…?" answered in under 10 seconds. [T]
- **One record instead of two.** The person stops keeping a second log. [T] Good: 5 of 10.
- **Fewer "did I already take it?" moments,** self-reported.

The first measure is now visible on each tester's own phone (see "Implemented" below).

**8. Which calculations or extracted values need stronger verification?**

| Value | Today's evidence | What would make it trustworthy |
|---|---|---|
| Week N of M, day X of an on-block, across DST and travel | Engine tests | A device run across a time-zone change; a tester who travels |
| Reminder fire times across DST and zone changes | Simulator only | Device checklist steps 11–13 |
| Site "N days ago" (calendar days) | Tests | Testers comparing it against their own log on day 7 |
| 7-day weight average and change, mixed lb/kg, Health plus manual | Trend tests | One tester with Apple Health weight and manual entries |
| Gap line and by-schedule tally after a plan edit | **Fixed today for the tally**: it now uses the plan in force on each day (test added). The older 30-day gap line still uses today's plan. | Change one tester's schedule mid-pilot and check both |
| Values read from InBody or lab documents | Fictional images only; the "Clear / Check carefully" badge is uncalibrated | A consented, de-identified set of 20 or more real documents; per-field accuracy; zero wrong values added without the person seeing the source text |
| Blend component amounts when the logged amount differs (D10) | Code reading | Product decision, then a test |

**9. Where does onboarding lose people?** (hypotheses, ranked)
1. Schedules the model can't express: titration, "every 3.5 days", a changed dose mid-cycle.
2. Finding "Earlier" for a protocol they started weeks ago. The footer explains it, but it is untested.
3. The notification permission moment.
4. An empty-feeling app after the first entry, if nothing is due today.
5. Mixed nouns (fixed this week).

The pilot's observed first session measures each of these.

**10. Who would pay, for what, and why?** [H]
The person managing several schedules, for continuity and convenience, not for logging. Candidate paid features:
- encrypted cross-device sync (not losing years of history when a phone is lost or replaced);
- a clinician-ready visit summary;
- Apple Watch and widget logging;
- unlimited document reading.

Logging stays free. Price hypothesis: withheld from this copy. A clinic or coach might later pay per client for summaries the client chooses to share; that needs consented sharing first.

**11. Which record-sharing workflow would save users effort?**
**The visit summary.** Before an appointment, the person makes a one-page PDF or CSV of the last N weeks:
- each schedule;
- the by-schedule counts;
- every dose with amount, date and site;
- weight;
- corrections marked as corrected.

They send it themselves. Today people reconstruct this from memory or Notes. [A] ALBERT already exports a filtered CSV, so the next step is to test a mock-up summary in pilot interviews before building it.

**12. What should we ship and learn over the next four weeks?** See `four-week-plan.md`; how everything is counted is in `measurement.md`. In short:
- **Week 0:** enroll, sign, run it ourselves on a device, recruit.
- **Week 1:** onboard 10 people, with each setup observed.
- **Weeks 2–4:** independent use, with check-ins on days 3, 7, 14 and 28.
- **Week 4:** neutral pricing questions (no money collected).
- **Day 28:** the decision.

## Prioritised tasks

| # | User problem | Evidence | Smallest useful step | Success measure | Decision it informs |
|---|---|---|---|---|---|
| 1 | Nobody but the founder can install ALBERT | 0 signing identities on this Mac; no icon until today [E] | The founder enrols ($99/yr), signs in to Xcode, archives, uploads (`release/distribution.md`) | Build in TestFlight; the founder installs it on his iPhone | Whether the pilot can start this week |
| 2 | Reminders and upgrades unproven on hardware | Device checklist never run [E] | The founder runs `reminder-device-checklist.md` and one install-over-previous-build test | All 15 steps pass; no record lost on upgrade | Go or no-go for external invites |
| 3 | Engagement can't be judged fairly for weekly and cycling plans | Calendar-day metrics would read weekly users as 25% active [E: by design] | **Built:** by-schedule tally in Your Record | Testers can read their own counts on calls | Whether repeat use is real, per cohort |
| 4 | Ten qualified testers | None recruited [E] | Screener plus network outreach (tester kit) | 10 enrolled: at least 3 weekly-only and at least 4 with overlapping cycles [T] | Whether the segment is reachable |
| 5 | Unknown whether the loop holds | No outside users [E] | 4-week pilot with scorecard | See the criteria below | Keep going, change focus, or rethink setup |
| 6 | Unknown willingness to pay | No pricing evidence [E] | Neutral pricing questions in week 4; a refundable offer only if the founder approves it | At least 3 of 10 independently name an extra they would pay for [T] | Whether a paid tier could fund the free app, and which extra first |
| 7 | Visit prep effort | Assumption [A] | Paper or PDF mock-up shown in the day-28 interview; not built | At least 5 of 10 say they would use it before their next appointment [T] | Whether visit summary is expansion #1 |

**What success means.** Each part is measured per person against their own schedule, with thresholds marked [T]:

1. **Useful repeat use.** People answer their scheduled doses in ALBERT without prompting. Count on-the-day logs against scheduled doses in the last 4 weeks (`measurement.md`).
   - [T] Good: 7 of 10 still answering in week 4, each with on-the-day ≥ 3 of every 4 scheduled.
   - One missed weekly dose is a question to ask, not churn.
2. **Correct records.**
   - Zero lost or altered records, zero wrong "due today", zero false "missed" (each one stops the test).
   - [T] At least 8 of 10 say their week-4 counts match what they believe happened.
3. **Confidence finding information.** Task T4: find the last dose of a peptide and its site. [T] At least 8 of 10 in under 30 seconds, rating their confidence 4 or 5 out of 5.
4. **How ALBERT fits alongside existing records.** Not a pass/fail. Note what else each person keeps (Notes, a spreadsheet, a clinic portal, paper, another app), whether ALBERT replaced it, sits alongside it, or was dropped, and why.

**Decisions at day 28:**
- **Continue:** 1 to 3 met.
- **Narrow to multi-schedule:** weekly-only users drop away but multi-schedule users stay.
- **Fix setup first:** 3 or more can't express their schedule. Expect twice-daily and step-up ladders.
- **Stop and fix:** any correctness failure.

## Learning from the pilot, with consent

ALBERT has no analytics and won't gain any for this pilot. We learn by:
- watching the first session, with permission to screen-record;
- check-ins on days 3, 7, 14 and 28;
- the tester reading their own **By schedule, last 4 weeks** counts and the Data tab's record counts aloud, or sending a screenshot they choose to send;
- an optional CSV export the tester may share, renaming entries first if they like.

Nothing is collected automatically.

**Proposed, not implemented:** a "Share a pilot summary" button that builds a plain-text note with only the counts on that screen (no names, amounts, sites or dates of doses). The person sees exactly what it contains and sends it through the iOS share sheet. It would save testers reading numbers aloud. It needs the founder's approval, a `docs/decisions.md` entry and a privacy inventory update before it is built. Recommendation: don't build it unless reading the counts aloud proves to be a burden in week 1.

## Willingness to pay: an experiment, not a launch [H]

**The founder's position:** ALBERT stays free for as long as possible. Nothing is charged during the pilot. The pricing work below exists only to learn whether a paid tier could one day fund the free app. **No money is collected unless the founder approves the specific offer first.**

**Neutral interview questions** (day-28 call, after the tasks; no prices mentioned until question 5):
1. "What do you use today to keep this record, and what does it cost you, in money or time?"
2. "What would you lose if ALBERT disappeared tomorrow?"
3. "Have you ever paid for an app that keeps health or routine records? What made it worth it, or not?"
4. "Which of these would matter to you, if any?" Show the three possible extras with no prices: keeping your record safe across devices, a summary to bring to appointments, logging from the Watch or a widget.
5. "At what price per year would that be too expensive to consider? At what price would it seem too cheap to trust?" Ask open-ended, then record both numbers.
6. "If it stayed free, would you want it to stay free with no extras, or pay for extras?"

Record answers verbatim. Don't defend a price, and don't count a polite "maybe" as a yes.

**The founding-member offer, drafted for the founder's decision (not approved, not to be shown yet):**

| Term | Draft |
|---|---|
| What it includes | First year of "ALBERT Plus" when it exists: encrypted sync across the person's devices, the visit summary, Watch and widget logging. Logging, reminders, records, export and backup stay free forever |
| When it would be available | No date promised. "When Plus ships." If Plus isn't released within 12 months, the money is refunded in full automatically |
| The commitment asked | [amount withheld], once, refundable on request at any time before Plus ships. No subscription. Paid outside the app (TestFlight can't take payments) |
| What the participant gets regardless | Everything in the free app; nothing is withheld from people who say no |

**Two options to put to the founder:**
- (a) Ask only the interview questions (no money).
- (b) Also show the refundable offer.

My recommendation is (a) for this pilot. Ten interviews already give a usable read on willingness to pay, and collecting money needs a payment method, refund handling and terms that a free app doesn't yet need. Use (b) in a later pilot if 3 or more of 10 independently name an extra they'd pay for.

**What we would learn:** which extra people value, the price range they consider fair, and whether "free forever for the core" is a reason they trust ALBERT. Prices, conversion rates, market size and any acquisition interest stay hypotheses until real people pay real money.

## Three expansions

| Expansion | Customer benefit | Capability needed | Evidence needed | Investment condition [T] |
|---|---|---|---|---|
| **A. Visit summary and record sharing** | Walk into an appointment with an exact, sourced history in one tap | On-device PDF and CSV; later an open, documented export format others can read | Pilot: at least 5 of 10 would use it; 2 or more clinicians say they would ask patients for it | Both of those are true |
| **B. Encrypted continuity (paid)** | Years of record survive a lost or replaced phone, on iPhone, iPad and Watch, still private | End-to-end encrypted sync (CloudKit private database or a user-held key), conflict handling, migration | Willingness to pay, and fear of loss voiced unprompted | 3 or more of 10 independently name it in the pricing questions, and the founder approves a paid tier |
| **C. Plan intake from prescribers, plus titration** | Setup with zero errors; dose step-ups shown correctly | An open plan-file format (JSON, versioned) with import and export, titration in the engine, a partner issuing files | Setup failures in the pilot caused by titration; one partner willing | One partner commits to issuing plan files to 50 or more patients |

**How usefulness compounds without lock-in:**
- Every log, correction and attached document makes the record more complete.
- Each year makes "what happened around July 16?" more valuable.
- Visit summaries make the record useful to other people; plan files make setup automatic.
- The record stays in documented, versioned, fingerprinted files the person can take anywhere. Being easy to leave is part of why people will trust ALBERT with years of history.

**The five-to-ten-year hypothesis:** ALBERT becomes the personal record layer for self-managed treatment schedules:
- first peptides;
- then any scheduled injectable or medication, with the biomarkers and documents around it;
- an open format that clinics, pharmacies and other tools read *with the person's consent*.

That is a much larger company than a peptide logger, but only if the four-week loop holds first.

## What a partner from each firm would push for next

Each line is the emphasis that firm is publicly known for, applied to ALBERT. None is a quote.

| Firm | What they would want next |
|---|---|
| Y Combinator | Ten users who would be upset if ALBERT disappeared. Talk to them weekly; ship weekly; charge earlier than feels comfortable. |
| Andreessen Horowitz | The path from logger to system of record: why this record compounds, and who else (clinics, pharmacies) would plug into it. |
| Techstars | A clear, measured weekly metric and mentor intros to telehealth and clinic operators. |
| 500 Global | Distribution: a repeatable, low-cost channel to the first 1,000 users and the cost to acquire one. |
| Antler | Founder-market fit and the team: who joins the founder, and what a mobile or health co-founder would own. |
| South Park Commons | Whether the "trusted personal record" idea is the right problem, before optimising this version of it. |
| Plug and Play | A corporate pilot: one pharmacy, telehealth or device partner willing to test plan files or summaries. |
| MassChallenge | Impact and safety: the evidence that ALBERT helps people take their treatment as their clinician intended, with no harm. |
| SOSV | Health and regulatory rigour: a written boundary for when ALBERT would become a medical device, and how it stays out. |
| AngelPad | Focus: one segment, one job, one metric. Cut anything the pilot doesn't use. |
| Alchemist | Whether there is a B2B customer (clinic or coach) with a budget, and an enterprise path. |
| Startupbootcamp | Market entry: which country and channel first, and the partners in it. |
| LAUNCH | Traction you can show: a retention curve and quotes from testers, then a crisp investor update. |

**Where they agree:** prove that strangers keep using it, show a number that measures that fairly, and find out early who pays. That is this memo's plan.

## The single most important thing to learn next

**Will people managing real schedules keep answering their scheduled doses in ALBERT, unprompted, for four weeks, and stop keeping a second record?**
