# How the pilot counts: definitions

Written 22 November 2026 for build 2. Every count here is computed on the tester's iPhone and shown to them in Data › Your Record. Nothing is sent anywhere. Engine: `Opportunities`, `PlanHistory` and `RecordGaps` in AlbertCore, covered by `OpportunitiesTests` and `StepUpTests`.

## Four facts about every dose, kept apart

| Fact | Stored as | Example |
|---|---|---|
| **Which scheduled dose it answers** | `occurrenceID` ("plan ID \| 2026-11-15") | Sunday's weekly dose |
| **When it happened** | `eventTime`, which the person sets in the log sheet's *When* | Sunday 9:00 AM |
| **When it was entered** | `recordedAt`, set once when first saved and never changed by an edit | Monday 8:00 PM |
| **Whether it was corrected** | a correction note (`LogRevision`) for each change after saving | Site changed on Tuesday |

Each peptide's screen shows the first three as "Happened", "Entered" and "Corrected" under *About this record*.

**Which scheduled dose a log answers:**
- A log answers the scheduled dose on the day it happened.
- **Started from a scheduled dose** (a reminder, a Today row, Next up, or "Record it" in Your Record) and taken a day or two late or early, it still answers that dose, unless another scheduled day of the same peptide lies between the two. So "Sunday's dose, taken Monday" answers Sunday, and Sunday is not shown as missed. *(New in build 2. Before this, a Monday entry for a Sunday weekly dose answered nothing, and Sunday stayed "without a record".)*
- A log never answers a dose that already has a record.
- **Logged from scratch** (Log from the + menu, not from a scheduled dose) on a day with nothing scheduled, it answers nothing. It still appears in the record and in site history.

**Several doses on one day:**
- Each peptide has at most one scheduled dose per day, so two peptides due on the same day are two chances (tested).
- ALBERT has no "twice daily" schedule. A second dose of the same peptide on the same day is recorded but answers nothing.
- **Unsupported:** ask testers whether they follow a twice-daily schedule.

## The "By schedule, last 4 weeks" line, in tester words

> **Sample Peptide 2**
> 15 scheduled · 11 logged · 4 without a record
> 1 written down a day or more later · 5 days off · since Tue, Nov 3

| Words on screen | What it means | Computed as |
|---|---|---|
| **scheduled** | Days your plan said to take it, in the last 4 weeks, up to today | Scheduled days under the plan in force *on each day*, from the latest of: 4 weeks ago, the plan's start, the day you added it. Today counts only once it's logged or skipped |
| **logged** | Scheduled doses with a log | Occurrences answered by a non-skip log |
| **skipped** | You marked it skipped | Occurrences answered only by a skip |
| **without a record** | Nothing logged or skipped for it | Scheduled minus logged minus skipped |
| **taken on a different day** | Logged, but the time you gave is not the scheduled day | Event day ≠ occurrence day (only possible when started from that dose) |
| **written down a day or more later** | You took it on time but entered it afterwards | Entered day > happened day. **It still counts as logged.** |
| **corrected since** | You changed it after saving | Has a correction note |
| **days off** | Planned rest days of an on/off cycle, and paused days | Never counted as scheduled |
| **since …** | Counting starts later than 4 weeks ago | The day you added it, or its start |

**On the day,** for the scorecard, means logged − taken on a different day. It is the doses taken on the scheduled day, however late they were written down.

**The two summaries agree.** "N scheduled doses without a record in the last 4 weeks" (top of Your Record) and the sum of "without a record" across peptides cover the same days (4 weeks ago to yesterday) with the same definition. They differ only on today: the top line never includes today, and the by-schedule line includes today only once it's answered, which can't add a "without a record". The fixture `gapsAndTheTallyAgreeOnTheSameDates` proves it with a schedule that changes midway, and in the simulator both read 5, then both read 4 after one was recorded (`design/screens/139-summaries-agree-entered-later.png`). Home's "Your record" card covers the same window minus the last two days, because Today already shows those as "not logged".

## Changing a plan

**What happens:**
- Every save of a plan is kept as a revision, effective from the local day it was saved.
- Each past day is judged by the revision in force that day.

| Change | Effect on earlier days | Tested by |
|---|---|---|
| Schedule (daily → weekly) | Earlier days keep the old schedule | `aScheduleChangedMidwayKeepsEarlierDaysAsTheyWere` |
| Start date moved later | Days already counted under the old start stay counted | `movingTheStartLaterNeverErasesDaysAlreadyCounted` |
| Pause added | Only paused days from then on are days off | `aPauseAddedLaterOnlyAffectsDaysFromThen` |
| Cycle shortened | Days before the change keep the old length | `shorteningACycleStopsCountingOnlyAfterTheNewEnd` |
| Usual amount (step-up) | Past logs keep their amounts; schedule and reminders unchanged; a past dose logged later pre-fills the amount planned that day | `StepUpTests`; simulator screens 137–138 |

**Where the result is uncertain, and what the screen says:**
1. **A correction looks like a change.** If someone entered the wrong schedule and fixes it a week later, the first week is still judged by the wrong one; ALBERT can't tell a fix from a real change. Mitigation: the footer says "A change to a plan applies from the day you save it; earlier days keep the plan you had then." In the pilot, ask whether anyone fixed a wrongly entered plan.
2. **Two edits on the same day:** the last one governs that whole day.
3. **Records from before plan history.** Plan revisions have been kept since the first build, so every install has full schedule history. A peptide with only one revision is judged entirely by it; that is correct, because it never changed. Amounts were not versioned before build 2, so for those revisions a past dose pre-fills today's usual amount. Logged amounts are never affected.
4. **Changing time zone:** days are counted in the plan's own zone (the zone of the revision in force). A tester who travels is the only real check.
5. **The week grid on Home** shows past days under the plan in force (build 2); its cells don't distinguish "written down later".

## Step-up (titration): the workflow that works today

**The routine:** weekly, 2.5 mg for 4 weeks, then 5 mg.
1. On the day of the step-up, before logging: Doses › the peptide › **Edit plan** › Usual amount **5** › Save.
2. From then on, the Log button, Next up and the log sheet show 5 mg. Reminders are unchanged; they never show amounts.
3. Doses already logged keep 2.5 mg. A missed earlier dose, recorded later from Your Record or Home, opens at 2.5 mg, the amount planned that day.

Observed in the simulator with 250 → 300 mcg: `design/screens/137-step-up-next-and-past.png` and `138-step-up-past-dose-prefill.png`.

**Still unsupported:** writing the whole step-up ladder in advance (for example, 2.5 mg weeks 1–4, then 5 mg weeks 5–8). The person must remember to edit the plan on the step-up day. **Decision pending pilot evidence:** if 2 or more testers step up during the pilot and forget, or ask for it, build a ladder into the plan.

## Removing a dose

Removing a dose (entry editor › *Remove from record…*, or a swipe in Dose History) takes it out of every count: its scheduled day becomes "without a record" again. *Put back* restores it exactly, including the scheduled dose it answered, unless another entry has answered that dose since. Removed doses are kept in Data › Removed entries and listed in Record activity, so a tester who says "I deleted it by mistake" can show it. Ask on day 28 whether anyone removed or put back a dose.

## Scorecard columns this feeds

`d7_*` and `d28_*` in `scorecard.csv`: scheduled, logged, on_day (= logged − taken on a different day), entered_later, skipped, no_record, corrected. The tester reads them from the screen; the founder copies the counts. Write counts, not percentages.
