# Lab values: reading them, keeping them, asking about them

Written 23 November 2026 (build 2, schema V12). Screens: `design/screens/152`–`155`. Every report used to build and test this is invented.

ALBERT is a librarian, not an oracle. A lab value enters the record only when the person confirms it. It is kept exactly as printed, with the line it came from, and ALBERT never says whether it is high, low, normal or better.

## 1. Where it stood, and where it stands now

| Question a person asks | Before this pass | Now |
|---|---|---|
| "When did I last use left thigh for retatrutide?" | Answered | Unchanged |
| "What was my testosterone in July?" | No. The PDF was stored, but its values were never read | Answered from confirmed values. Total and free are both listed when "testosterone" is asked |
| "Difference in testosterone between July and October" | No | The first and last value side by side, plus a difference when that is plain arithmetic (`+128 ng/dL`) |
| "Show my last three weigh-ins / InBody results" | No ("last" meant "most recent one") | The newest N. A result can be found by the name of the file it came from |
| "All confirmed lab values from Quest" | No | Yes, by lab name or file name |
| "Vitamin D" | Read as the *Supplements* kind | Read as a test name: the lab value and the supplement both answer, and ALBERT doesn't guess which was meant |
| A lab question with nothing confirmed yet | "Nothing matches" | "No lab values for this in your record yet", plus links to the attached files nothing has been added from |
| "What's my BMI?" | No | Still no, on purpose (see §4) |
| "Hey Albert" by voice | No | Still no. Keyboard dictation works in search (see §6) |

## 2. How it works

**Reading** (`AlbertCore/Labs.swift`, deterministic, about 300 lines)
- **A catalog of 34 tests** that people on peptide and hormone protocols most often have run: hormones, thyroid, metabolic, lipids, blood count, vitamins and iron, kidney and liver.
- Each test has its printed names ("TESTOSTERONE, TOTAL, MS", "Testosterone, Serum") and its usual units. **It holds no reference ranges and no "optimal" values.** A test fails if a field for ranges is ever added.
- **A row must start with a test name.** The longest name wins, so "Hemoglobin A1c" is never read as "Hemoglobin", and "TESTOSTERONE, FREE" is never read as total.
- **The result is the first standalone number after the name,** on the same line or within the next three lines, and never past the next test name.
- Ranges (`250-1100`), dates, codes (`25-OH`), units (`1.73m2`) and "> OR = 40" are not standalone, so they are never taken.
- The lab's own flags (H, L) are never copied into the value.
- A reported limit (`<0.1`) is kept as a limit, not a number.
- **Joined text is split back into rows.** PDF text layers often join a whole table into one paragraph, and the first test PDF showed it. ALBERT splits at each test name printed in capitals, but only when a number follows before any ordinary lowercase word, so prose ("AST and ALT were not ordered") stays whole.
- "NON HDL" and "FREE PSA" are never read as HDL or PSA.
- **The collection date comes from the line that says "Collected"**, never from a birth, report or received date.
- The lab's name (Quest Diagnostics, Labcorp) is noted when printed.
- **Photos** use the same on-device Vision text recognition and second, enhanced pass as body composition. The clearer reading of each test wins, and "Check carefully" appears below the same confidence threshold.

**Confirming:** the existing "Find values in this file" screen.
- Lab values appear in their own section, in the order printed. Nothing is ticked.
- Each value shows the exact text it was read from, and the person can correct the number, the unit, or whether it is a limit.
- A missing unit must be chosen; ALBERT never guesses one.
- One date applies to all of them, defaulting to the collection date.
- The screen still says "Nothing is saved until you tap Add". Undo removes exactly what was added.

**Keeping** (`LabValue`, schema V12, a lightweight migration that adds one table):
- The record holds the marker, the name as printed, the value, the limit sign, the unit, when the sample was collected, when it was added, the source file and its exact text, and the lab.
- A value corrected before adding keeps "read as X, corrected to Y" in its source text, as body composition does.
- **Removal keeps a trace.** It is kept in Data › Removed entries, listed in Record activity, and can be put back. Erase all data and Erase permanently destroy it.
- **Backups** carry `labValues` and `removedLabValues`, with manifest counts.
- The merge rules are the same as for doses: matched by ID, a value removed on this device is never brought back, and a restore never removes a live value.
- Deleting the file keeps the values, which say their file was deleted.

**Asking** (`AlbertCore/Record.swift`)
- **Lab values are their own kind.** "lab values", "bloodwork" and "blood tests" mean lab values; "labs" means lab values and the reports themselves.
- Test names are read as one phrase ("free testosterone", "vitamin d") before any other words.
- **New question shapes:**
  - month ranges: "between July and October", "from November to February" (reaches back across New Year);
  - newest N: "last three weigh-ins" ("last 30 days" is still a period);
  - compare intent: "difference", "compare", "change in".
- **A comparison is arithmetic on confirmed values only.** For each thing measured, ALBERT shows the first and last value in the period. A difference is shown only when both values have the same unit and neither is a reported limit; otherwise it says why not.
- Weight and body composition can be compared the same way.
- The "Read as" chips still show exactly how a question was understood.

## 3. Why deterministic, and not Apple's on-device language model

- **Trust:** every proposal traces to one printed line, the same text always gives the same proposals, and every rule is covered by tests on invented reports. A language model could propose a plausible number that isn't on the page. The confirmation gate would still catch it, but only if the person reads carefully.
- **Devices:** Foundation Models needs Apple Intelligence hardware. The founder's own iPhone 14 Pro Max doesn't have it, and ALBERT supports iOS 17.
- **Possible later use:** a model could *propose* rows for tests outside the catalog. The proposals would carry the same "read from" text and pass the same gate, and would never answer a question directly. That decision waits until real reports show how much the catalog misses.

## 4. Rules adopted

1. **No ranges, no flags, no verdicts.** The words normal, high, low, improved, worse, optimal and in range never appear about a value. Only the printed number, its unit and its limit sign are kept.
2. **Confirmed or not at all.** A question is answered only from values the person confirmed. With none, ALBERT says so and points at the files they might be in.
3. **Arithmetic, not interpretation.** A difference is a subtraction in one unit. Different units, or a reported limit, mean no difference is calculated, and the screen says why.
4. **No derived health metrics.** BMI is not calculated: ALBERT doesn't hold height, and the person didn't ask to store it. If a document prints BMI, a later pass may read it as a printed value.
5. **Provenance is verbatim.** The "Read from" text is the printed line as it was, so it can contain the lab's range or flag. That is the document speaking, not ALBERT, and it's what lets a person check the value.

## 5. Known limits (observe before fixing)

- **34 tests.** Anything else stays in the file. The empty state says how many tests ALBERT knows.
- **Joined text in mixed case** (some Labcorp layouts) is not split mid-line, so those rows may be missed in a PDF whose text layer joins rows. This needs a real report to check.
- **No hand entry of a lab value yet,** and no tests outside the catalog.
- **When a test appears twice in one file, the first occurrence wins.** A cumulative report with several dates would need its own handling.
- PDFs are read four pages at a time; "Read pages 5–8" continues.
- Body measurements and check-ins are still deleted outright, not kept with a trace. That inconsistency is unchanged.
- **Never tried on a real lab report.** the founder's own report would be the first real test. It stays on his phone, and what to report back is described in §6.

## 6. Next, in order

1. **The founder checks it against one of his own reports on his phone** (needs a reinstall that moves his store from V11 to V12).
   - He notes which tests were missed or misread, by name only. No values need to leave the phone.
   - Each miss becomes an invented test case.
2. **Hand entry** of a lab value, for a test that was missed or a result read off a portal.
3. **A per-test history screen,** opened from a value's detail: every value of that test, oldest to newest, with dates and source files. No chart lines that imply a trend verdict; a plain table first.
4. **Tests outside the catalog** named by the person, so their own panels are fully covered.
5. **Voice:** an App Shortcut ("Ask ALBERT…") that opens Your Record with the question filled in. The answer is the same screen, with its "Read as" chips. No wake word and no spoken interpretation.

## 7. Verified

- **290 engine tests pass.** New ones cover:
  - reading invented reports row by row, cell by cell, and as joined paragraphs;
  - limits, ranges, flags, ratios, non-HDL and prose;
  - collection dates and one proposal per test;
  - queries, ranges, newest N, compare and no-difference reasons;
  - backup round trips and merge rules.
- **The simulator, with the existing fictional store:**
  - the V11 → V12 upgrade;
  - a fictional Quest-style PDF read through PDFKit's real text layer;
  - review, add and undo screens;
  - "testosterone in October" before and after the October values were confirmed;
  - the July–October comparison (`+128 ng/dL`, and "Only one value in this period" for free testosterone);
  - the value detail and its provenance;
  - remove, Removed entries and put back.
- **A Release build succeeds.**
- **Not tried:** a photo of a lab report, a real lab PDF, and the V12 upgrade on a device.

## 8. Overview in tiles (2026-11-25)

The **Lab values & readings** screen (Progress, and Data › attachments) now uses the body-composition tile style. Screens: `design/screens/213`–`216`.

- **Grouped by family** (Hormones, Thyroid, Metabolic, Lipids, Blood count, Vitamins and iron, Kidney and liver, Vitals), in catalog order. Each family has a small icon in one of the three series colours. The colour names the family and never a value.
- **One tile per test** shows the latest value exactly as recorded (a limit such as "<0.1" is kept), its collection date, its source ("From “Sample hormone panel”" or "Entered by hand · Sample Lab Co."), how many values there are and from how many sources, and the **Confirmed** tag. Body-composition values would also carry **Estimate**, but they stay on their own screen, which this one links to.
- **Tapping a tile** opens that test's history: every value, newest first, each with its own source and tag, and each opening the full detail screen. Values from different labs or devices are listed, never averaged or combined.
- **Empty state:** a dashed card explaining Find values and hand entry, with an Add button.
- **Progress** has a second destination card, "Lab values & readings", showing the number of tests and no values.
- **Not added:** ranges, flags, "in range" colours, scores and trend verdicts.
- **Logic:** `LabOverview` in AlbertCore (`LabOverviewTests`, 3 tests: grouping and order, latest-as-recorded with source counts and history, and body composition left to its own screen). Engine total: **417 tests**.
- **Demo:** `-albertDemoCase labs` loads fictional panels: two sample PDFs with confirmed values, an earlier panel entered by hand, and two home blood pressure readings.
