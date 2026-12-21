# ALBERT's category: the personal dose record

Written 22 November 2026 (build 2). This assumes the daily experience already works well enough that people prefer it, and asks what would make ALBERT the obvious place for a serious peptide user's history to live for years.

## The answer in one paragraph

People keep a history for years only if it is still **true** years later. Today's trackers optimise the day: remind, tick, streak. None of them can show that the history is complete and unaltered. So people keep a second copy in Notes or a spreadsheet, "just in case", and the tracker stays disposable. ALBERT wins the category by being the only place where the history can **prove itself**. Every dose carries four facts kept apart:
- when it happened;
- when it was written down;
- every correction since;
- which scheduled dose it answers.

Nothing leaves the record without a trace. The record can show its own history and say what has changed since it was last backed up. It describes the person's own patterns back to them in plain facts and never turns them into a verdict. The category is **a personal dose record**, not a tracker and not a clinical tool. Think of it as a ledger you keep for yourself.

## What "one coherent, provable record" means, concretely

| Property | What it means for the person | Where it lives | Status |
|---|---|---|---|
| **One record** | Doses, skips, weigh-ins, measurements, supplements, check-ins and documents on one searchable timeline | Data › Your Record | Shipped |
| **Four facts per dose** | Happened, written down, corrected, and which scheduled dose it answers | Entry detail › About this record | Shipped (build 2) |
| **Corrections keep the original** | Each correction keeps what the dose said before it, and the latest can be reverted | Correction history | Shipped |
| **Nothing leaves without a trace** | Removing a dose keeps it exactly as it was, puts a "Removed" line in the record's history and lets it be put back unchanged. Only an explicit *Erase permanently* destroys it | Data › Removed entries | **New in this pass** |
| **The record shows its own history** | Every write, correction, removal, put-back and plan save, newest first, from timestamps written when each happened | Data › Record activity | **New in this pass** |
| **Knows what isn't safe yet** | "Since your last backup: 3 entries written down · 1 correction. These are on this iPhone only until you save another backup." | Record activity | **New in this pass** |
| **A portable copy that checks itself** | The backup has a SHA-256 fingerprint and per-type counts; a restore refuses a file that doesn't match. Removed doses travel too | Data › Save a backup | Shipped; removals new |
| **Plans are versioned** | Each past day is judged by the plan in force that day | By schedule, last 4 weeks | Shipped (build 2) |

## Small intelligence: describe, never judge

A **"What your record shows"** card on each peptide shows facts computed from the person's own entries (engine: `RecordFacts`):
- the number of doses logged and skipped, and the first date;
- **typically N days between doses** (the median gap; needs 3 doses);
- **half your doses were taken between 7 and 10 AM** (the middle half of dose times; needs 5 doses, and is left out if that spread is wider than 6 hours);
- **amounts, as you logged them**: a step-up ladder as it was actually followed ("2.5 mg · 3 doses · Nov 1 – Nov 15", then "5 mg · 3 doses · Nov 22 – Dec 6"). It appears only when the amount has changed;
- **sites** among the last 12 doses with a site.

**Rules for anything in this card, now or later:**
1. It must be something the person could count from their own entries by hand.
2. It needs enough entries to be worth stating; otherwise it is left out, never guessed.
3. No comparison with a norm, a target, a protocol or other people.
4. No adjective that grades: not "good", "consistent", "on track" or "behind".
5. No "should", "try" or "consider".
6. Its footer always says what it is: "Counted from your own entries. ALBERT describes what you recorded; it never judges it or suggests a change."

## Positioning and language

**Category line (App Store subtitle, README, pitch):** *Your peptide record. Kept as it happened.*

**The one-sentence claim:** ALBERT keeps one record of every dose, showing when it happened, when you wrote it down and every correction since. Nothing leaves it without a trace, and it stays on your iPhone.

**Words we own:**

| Use | Instead of |
|---|---|
| record, entry | log, data |
| written down / entered | synced, captured |
| corrected (with what it said before) | edited, updated |
| removed (kept, can be put back) | deleted |
| erase permanently | delete forever |
| what your record shows | insights, stats, analytics |
| full record | journey |
| without a record | missed, non-compliant |
| put back | restore (for a single dose) |

**Never in the app:**
- streaks, scores, badges or grades;
- "adherence" or "compliance";
- "on track" or "behind";
- verdicts on the record;
- "insight" for something that is only a count;
- clinical vocabulary that suggests interpretation (normal, optimal, range).

## What this pass cut, and why

- **"Full Journey" → "Full record".** "Journey" is wellness-app language and says nothing about trust.
- **Three greeting lines no longer rotate:** "Consistency looks good", "Progress looks good on you" and "Keep stacking wins". Each is a verdict the record may not support. A record that says "consistency looks good" over a week with gaps teaches people not to believe it. They stay pickable on purpose, like the streak and instruction lines already held back.
- **Silent deletion.** "Delete entry" erased a dose immediately, with no confirmation and no trace, and left its correction notes orphaned. It is now *Remove from record…*, with a confirmation that says where the dose goes. The swipe in Dose History removes in the same way.
- **Erasing a peptide** now also erases its removed doses and correction notes. Before, those notes were left behind with nothing pointing at them. The confirmation now says exactly what is erased.

**Kept deliberately:** Undo on a receipt immediately after saving still takes the save back as if it never happened. That is the person reversing their own action within seconds, not removing history. Erase all data and Delete peptide stay true erasure, because a record you can't erase isn't yours.

**Considered and not cut:** the opt-in Hype and Drill greeting styles. They are opt-in and the default is plain. Cutting them is a taste call for the founder, not a trust problem.

## Not built yet, in priority order

1. **A visit summary as a document.** Choose a period, see exactly what will be shared, and get a PDF whose footer carries the backup-style fingerprint and the record's dates ("written down vs happened"). This is the outward-facing form of a provable record, and the mock-up is already in the pilot's day-28 call.
2. **A step-up ladder held in the plan.** The plan would hold the ladder in advance ("2.5 mg weeks 1–4, then 5 mg"). Decision pending pilot evidence (`release/pilot/measurement.md`).
3. **Record activity per peptide**, linked from each entry's detail, plus a tap-through from an activity line to its dose.
4. ~~Removed supplement entries and weigh-ins.~~ Done the same day: they are kept, with a weigh-in's photo, in Data › Removed entries, listed in Record activity and carried in backups. Body measurements and check-ins are still deleted outright.
5. **An encrypted local archive**, so years of history survive a lost phone without a server: the person keeps the key, and ALBERT never sees it.

## Pilot impact

The pilot has not started, so nothing it measures has a baseline yet.
- Task T5 ("fix a past dose") is unchanged.
- The tester kit's "Something looks wrong" route now has a safe "remove" that can be undone.
- A removed dose leaves the counts. Its scheduled day becomes "without a record" again, and putting it back restores it. `release/pilot/measurement.md` says so.
