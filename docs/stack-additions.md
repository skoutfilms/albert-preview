# Stack additions: hormones, how you felt, tape measurements, COAs, Pause tracking

Built 2026-11-28 from the "Outcomes + Measurements + Hormone support + Quiet foundations" brief. Fictional data only in tests, demo and screenshots (`-albertDemo 1 -albertDemoCase stack`).

## What was inspected first

| Area | Finding |
|---|---|
| `Compound` (Models.swift) | One model for every scheduled entry; no category. Supplements already have a "Hormone" category, but those are once-a-day items without sites. |
| Logging (`LogEntrySheet`, `PlanEditor`) | Scheduling, sites, rotation, reminders and history all key off `Compound` and its plan, so a hormone only needs a label, not a new pipeline. |
| `CheckIn` | One per day: feeling (required), energy, appetite, note. The natural home for sleep and side effects. |
| Progress / Body composition | Device estimates with strict provenance. Tape measurements are a different thing (entered by hand, no device), so they got their own screen rather than a tile among estimates. |
| `RecordAttachment` | Already links a file to an entry with a date. A COA needed only a kind and a lot. |
| Plan pauses | Each plan already has pauses that make days "paused": never due, never reminded, never counted. Pause tracking reuses them. |

## What shipped

| Goal | Where | Notes |
|---|---|---|
| Hormone support | Add sheet (Peptide / Hormone), + menus on Home and Doses, entry screen wording | `EntryKind` in AlbertCore; `EntryKindTag` beside the entry. Same flows; only the words change. |
| Outcome logging | Check-in sheet: hours slept, how the night was, anything you noticed | `OutcomeDetail` per day beside `CheckIn`. Every field optional. |
| Outcomes over time | Progress › How you felt; Check-in history link | Dose dots, feeling, energy, sleep bars, sleep words, and a list of noticed days with what was logged that day. |
| Body measurements | Progress › Tape measurements | `GirthEntry`; in/cm; tiles + per-part history chart; arithmetic change only. |
| COA | Attach sheet switch + lot; "Attach a COA for a vial" on each entry | `AttachmentTag`; shown as "COA · lot" in lists and details. |
| Quiet mode | Data › Take a break; Home card while paused | `QuietMode` in AlbertCore; adds and ends a pause on each scheduled plan. |

## Words

The scales are the person's own words, shown in their order, never scored: Broken / Usual / Sound for the night; the existing Great / Good / Okay / Rough and Low / Usual / High. The outcomes screen says "ALBERT draws no line between them". `StackAdditionsTests.outcomeWordsNeverRateADay` keeps verdict words out of the new scales, and the existing `appTextNeverJudgesOrAdvises` scan covers the new screens.

## Residual risks

- **Sleep words.** "Broken" and "Sound" describe a night rather than rate it, but a reader could still take "Broken" as negative. Easy to rename if the founder prefers other words.
- **Pause tracking and later edits.** Resume only touches the entries the pause paused. An entry added while paused is not paused. An entry edited while paused keeps its pause until resumed.
- **Hormone suggestion.** Pre-selection is by name only ("Testosterone", "TRT", "hCG"…). It never changes an existing entry and stops as soon as the person taps a kind.
- **Charts at 90 days** with daily entries get dense; readable, but a scroll or week grouping may be wanted later.

## Founder decisions

1. Keep **Broken / Usual / Sound** for the night, or other words?
2. Should **How you felt** also take **sleep from Apple Health** (read-only, opt-in, kept apart like body composition)?
3. Vials: today a COA carries a **lot label**. Is a real vial inventory (opened date, expiry, remaining) wanted next?

## Tests

`StackAdditionsTests`, 17 tests: hormone pre-selection; noted words toggle and keep typed text; sleep hours parsing; summaries repeat only what was logged; scale words never rate; in/cm conversion; one tile per part with arithmetic change, across units; history order and tidy part names; COA labels; pausing, nothing-to-pause cases, resuming; backup round trip, older files, restore never replaces, a bad number stops a restore. Engine total: **434 tests**.
