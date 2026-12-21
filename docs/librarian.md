# ALBERT as a personal librarian: where it stands and where it goes

Written 23 November 2026, the same day as `docs/lab-values.md`, which covers the lab-value slice in detail. Screens: `design/screens/152`–`158`.

**The aim, six months out:** someone with body scans, DXA reports, several lab panels, blood pressure readings, progress photos and years of doses asks plain questions and gets fast, exact answers. Every answer comes only from what they confirmed. ALBERT finds, lines up and compares; it never interprets, judges or recommends.

## 1. The gap, honestly

| The six-month question | Today | What's missing |
|---|---|---|
| "When did I last inject retatrutide in my left thigh?" | ✅ | Nothing |
| "What was my testosterone in July vs October?" | ✅ First and last value, and a difference only in one unit | Lab values must first be confirmed from the report. A report that isn't read well yet needs hand entry (✅ now) |
| "All confirmed lab values from 2026" | ✅ | — |
| "How has my body fat changed since the March DXA?" | ✅ "Since March 2026": first and last body fat % from any scan, and body fat mass | **Not tried on a real DXA or InBody report yet** |
| "Show my last three InBody results" | ⚠️ Gives the newest three *values* found by "InBody", not three *scans* | Answers grouped by document (phase 2) |
| "Summarize the 30 days after I started retatrutide" | ✅ Counts by kind and name for the window that starts at the first retatrutide dose | — |
| Blood pressure history | ✅ By hand or from a printed "128/82", kept as two values | **Not shown as one reading** ("128/82") yet |
| Documents as first-class | ⚠️ Files are searchable by title, values link back to their file, and unread files are offered | **No search inside a document's text** |
| Progress photos | ⚠️ One per weigh-in, never read | **Not searchable by date range or side by side** |
| Voice | ❌ Keyboard dictation only | **App Shortcut into the same search** |
| Questions phrased freely | ⚠️ A deterministic parser; it shows how it read every question | **Unusual phrasings fall back to plain word search** |

The trust model is complete:
- every number is confirmed by the person;
- every number has a source;
- every removal leaves a trace;
- every answer shows how the question was read.

What's thin is coverage (which tests and layouts are read), presentation (readings and scans as units), and phrasing.

## 1a. Foundation pass (same day, later)

This was measured against the questions in the 2027 Personal Intelligence Layer dossier (kept outside this repo).
- **"Testosterone and free testosterone across 2026"** and **"testosterone and estradiol"** now mean either one. Before, they meant both at once, which matched nothing.
- **Doses and confirmed values in one question:** "retatrutide doses and testosterone since July". Each subject keeps its own kind.
- **"In the 30 days after I started retatrutide"**, "since I started …" and "before I started …" are measured from the first record of that subject. When there is none, the answer says so.
- **"Summarize …" / "everything I logged …"** counts what the period holds, by kind and by name.
- **"Compare my March and October InBody scans"** compares the values from the scans.
- **"When did I last use my left thigh for anything?"**, "last time I logged zinc" and "when did I last inject …" all work.
- **Every confirmed value shows its source on its row:** the file's name, "entered by hand", or "file deleted".
- **"Not confirmed in your record yet"** lists the files that could hold the value, including ones read before, with a one-tap **Find values in …** straight into the review.

## 2. Architecture: four layers, one gate

```
 Capture            Propose                    Gate                 Record                    Ask
 ───────            ───────                    ────                 ──────                    ───
 PDF / photo   →    text (PDFKit, Vision)  →   person ticks,   →    typed values with     ←   question → RecordQuery
 hand entry         → catalog reader           corrects, adds       provenance (source        (parser now; on-device
                    (future: model proposer)                        file, printed line,        model later), shown
                                                                     method, time)             as "Read as" chips
```

1. **Propose, never write.** Anything that turns text into numbers only *proposes*: today's deterministic catalog reader, and later an optional on-device model. Proposals carry the line they came from.
2. **The gate is the only door.** A value enters the record only through a person's tick (or their own typing). No background extraction and no auto-add, whatever the confidence.
3. **The record is typed and self-describing.** Each value has a stable test ID, value, limit sign, unit, time, source file, exact source text and lab or scan name. That is what makes search, comparison, backup and later sharing exact.
4. **Questions become visible queries.** A question is turned into a `RecordQuery` (kinds, period, terms, intent, limit) and shown as chips. The answer is computed from records, never generated. A smarter question reader may replace the parser; it can't replace the query.

### On-device intelligence: where it helps, and the guard on it

- **Reading documents.** Apple Vision already reads text on the device. A Foundation Models proposer could read tests outside the catalog and odd layouts.
  - **The guard:** a model proposal is dropped unless its number and test name appear in one source line. It is shown with that line, like any other.
  - **Availability:** it needs Apple Intelligence hardware. The founder's iPhone 14 Pro Max doesn't have it, so the catalog reader stays the floor everywhere.
- **Understanding questions.** A model may map a free-form question to the same `RecordQuery` structure, using structured output. The chips show what it understood, and the answer is still computed. If the model is unavailable or unsure, the parser answers.
- **Not used for:** answering, summarising health, explaining results, or anything that produces sentences about a person's body.

### Ready for later without breaking privacy

- **External or cloud help (optional, later).** It would plug in only at the *Propose* layer, per document, after an explicit "send this file to …" choice. It would return proposals that pass the same gate and the same verbatim-line guard. The record, search and backups never depend on it. Nothing in the core needs a network, and that stays true.
- **Voice.** An App Shortcut ("Ask ALBERT …") opens Your Record with the question filled in. The answer is the same screen.
- **Comparing many documents.** Values already carry their source file, so a "by document" view (scan A vs scan B) is a grouping, not a new model.

## 3. Data model

**Now (no schema change in this pass):**
- The V12 `LabValue` table holds every catalog reading: lab tests, extra body-composition values from scans, and vitals.
- Its group decides where it appears: lab values, body measurements or vitals.
- Values typed by hand have no source file and the source text "Entered by hand".
- Weight, body fat % and skeletal muscle mass keep their existing tables (`WeightEntry`, `BodyMeasurement`).

**Next (V13, when the first item below needs it):**
- Rename `LabValue` to `Reading`, keeping the stored table through a mapped migration, so the name matches what it holds.
- Add `method`: catalog reader, on-device model, by hand, or another source. "Where did this come from?" then also answers "how was it read".
- Add `readingGroupID`, so 128/82 with pulse 64 is one reading on screen while each number stays its own value for search and comparison.
- Add the `page` a value was read from.
- Move `BodyMeasurement` into `Reading`, kept with a trace like everything else. That also closes the gap where removing a body measurement destroys it.

## 4. Phases

| Phase | What | Why now |
|---|---|---|
| **1 (this pass, done)** | 48 tests and readings: 34 lab tests, 10 body-composition values, 4 vitals. Blood pressure "128/82" is read as two values. DXA "Total Body % Fat" is read. Hand entry for any of them. Search learned "since the March DXA", "how has … changed", "blood pressure" and "vitals" | Widest gain in what the record can hold and answer, with no schema change |
| **2** | Real-document pass: the founder's own Quest PDF, then a DXA and an InBody printout. Each miss becomes an invented test. Then V13: one reading on screen for blood pressure, a by-document view ("last three InBody scans"), and search inside a document's text | Coverage is the biggest risk, and only real layouts reveal it |
| **3** | Per-test history (a plain table, then a simple chart with no target lines). Tests the person names outside the catalog | Long histories need a home per test |
| **4** | Optional on-device model proposer, behind the verbatim-line guard, on supported phones. App Shortcut for voice | Coverage beyond the catalog, without trading away trust |
| **Later, only if chosen** | An opt-in external reader at the Propose layer | Never needed for the core |

## 5. Verified in this pass

- **297 engine tests pass.** New ones cover invented InBody and DXA printouts, blood pressure parsing, "since the March DXA", "since 2025", "blood pressure" and "vitals" searches, and the newest-N for InBody.
- **In the simulator:**
  - "Add a reading" with blood pressure 128/82 and pulse 64, then found by searching "blood pressure";
  - the filled "Log it" on weigh-ins.
- **Not tried:** a real DXA, InBody or lab report, or a photo of one.
