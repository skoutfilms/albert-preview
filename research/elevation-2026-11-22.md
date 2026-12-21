# ALBERT: elevation pass

22 November 2026. A blunt look at where ALBERT is still ordinary, the sharper position, the intelligence layer worth building, and what was built in this pass.

## 1. Where ALBERT is still ordinary

- **It is a set of features, not one record.** Doses, weigh-ins, body measurements, supplements, check-ins and documents each live in their own screen. Nobody can answer "what happened around July 16?" or "when did I last use my left thigh?" without visiting four places. Competitors look the same here; that is the opportunity.
- **The trust work is invisible until you dig.** Correction history, provenance and fingerprinted backups are strong, but each sits one level down on a single record. Nothing shows the person, at a glance, that their record is whole and where every number came from.
- **Completeness is silent.** If a scheduled dose was never logged, ALBERT only says so for the last two days. A record people trust for years must show its own gaps, factually, without nagging.
- **"AI" is a single button.** Find values reads three numbers from one file. Useful, but it is extraction, not a librarian.
- **No retrieval.** There is no search. A record you cannot query is a filing cabinet with the drawers glued shut.

What is already better than the field, and must not be diluted: the confirmation gate, Undo that never overwrites a newer change, old → new receipts, per-dose correction history, provenance back to the source file, a verifiable backup, multi-protocol scheduling that handles mid-cycle starts, and a calm Home.

## 2. Position

> **ALBERT is where your real peptide history lives: one record, clean, correctable, provable and yours for years.**

Not a dose logger (too small), not an advisor (wrong job; that is Einstein/EDGE with a clinician). The wedge is **trust in your own data** in a market full of guesswork:

1. **One record.** Everything you logged, measured, corrected and attached, on one timeline, searchable.
2. **Every number has a source.** Typed by you, read from a document you confirmed, or imported, and it says which.
3. **Gaps are visible.** The record shows what is missing, factually, so it can be completed rather than trusted blindly.
4. **Correctable without erasure.** Every change is reversible and on the record.
5. **Provable and portable.** One file, fingerprinted, that any tool (or clinician) can read.

Kill list: anything that sounds like coaching, streaks as pressure, scores, "insights" that imply causation, generic charts with no source.

## 3. The intelligence layer

**Principle: a librarian, not an oracle.** It organises, retrieves and checks the person's own data; it never tells them what to take, never interprets a value, never infers causation. Every answer is a set of records the person can open.

| Layer | What it does | How (on device) | Status |
|---|---|---|---|
| Capture | Turn documents into candidate values | Vision text recognition, two passes, capture-quality tips; confirmation gate | Built |
| **Unified record** | One normalised stream of every fact with its kind, time and source | `RecordItem` / `RecordBuilder` (AlbertCore), built from the store | **Built this pass** |
| **Retrieval** | Plain-language queries: "left thigh", "corrected doses in July", "weight from documents", "last 30 days" | Deterministic parser `RecordQuery` that shows exactly how it understood the question; no model, so it cannot hallucinate | **Built this pass** |
| **Integrity** | Gaps (scheduled doses with no record), corrections, sources, at a glance | `RecordGaps` from the schedule engine | **Built this pass** |
| Organisation (next) | Suggest which entry/date a new document belongs to; group a scan's photo and PDF; spot duplicates on import | On-device rules first; Apple's on-device Foundation Models where available, always as a suggestion | Next |
| Recall (next) | "What was different the week of …" answered as a side-by-side of records, never as an explanation | Same query engine plus period comparison | Next |
| Never | Interpretation, ranges, dose or protocol suggestions, causal claims | — | Out of scope by design |

Why deterministic retrieval before a language model: it is instant, works offline on every supported iPhone, is fully testable, and when it is unsure it shows its reading of the question instead of inventing an answer. A model can later sit in front of it to turn messier phrasing into the same structured query, keeping the answer a list of real records.

## 4. Highest-leverage UX and data changes

1. **Your Record** (built): one screen, one search field, the whole history newest first, grouped by day, each row with its source. Tapping opens the real record.
2. **Integrity summary** (built): counts, sources, corrections, and "scheduled doses with no record in the last 30 days", each tappable.
3. **Search from Home** (built): a magnifying glass beside +, so the record is one tap from the first screen.
4. Next: period compare ("this week vs last"), document ↔ entry suggestions, an export of a filtered view ("July doses as CSV") for a clinician.

## 5. Success test

A sharp operator should be able to type "left thigh" and see every dose there across all protocols in a second, type "from documents" and see every number that came from a scan with its file, and see at a glance that their last 30 days have no unrecorded doses. No other tracker in this space does those three things without advice creeping in.

## 6. Second pass (same day): the record as the centre

Done: Home "Your record" card as the front door; month cards, type filters and compact rows with quiet provenance glyphs; correct plurals; question intents (most recent, first, how many) answered with real records; title-first ranking; "Widen it" for zero results; export of any search as CSV.

Still early, honestly:
- No period compare yet ("this month vs last" as two side-by-side lists).
- No suggestions for filing a new document to an entry or date.
- Search does not understand synonyms beyond the built-in words (e.g. "stomach" for "abdomen").
- Performance with several years of records is untested on a device; the timeline is built in memory on each change.
