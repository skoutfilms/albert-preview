# What ALBERT can stand behind

For founder review. Written 21 November 2026 against the build committed that day.
Each promise lists the exact behaviour, the evidence, and who answers if it breaks.
"Owner to confirm" means nobody has been assigned. Evidence types: **test** (automated engine test), **observed** (seen in the simulator with fictional data), **not verified**.

## 1. "My saved entry is where ALBERT says it is."

**Behaviour**
- A receipt appears only after the record has been written to the device. If the write fails, the sheet stays open with "Not saved" and nothing changes.
- The receipt names the entry, amount, unit, site, time, and the day it was saved under when that is not today.
- View opens that exact record, held by its ID, not by its position in a list.
- Every change is saved immediately, so it survives the app being closed a moment later.
- Today, Dose History, Full record, the dose timeline and site history are all computed from the same saved records. None keeps its own copy.

**Evidence**
- Test: occurrence resolution, dose numbering by actual time, site history from confirmed entries (`RecordsTests`, `DosesTests`).
- Observed: a past save showed "Saved under Fri, Nov 20"; a moved entry appeared in Dose History under its new date with a Backdated tag, in the dose timeline, and as Dose #52 through View; Full record showed the same values after an edit and after its undo; records were still there after a relaunch.
- Not verified: the "Not saved" failure path (a write failure could not be provoked); behaviour on a real iPhone.

**Owner if it breaks:** owner to confirm.

## 2. "I can correct a mistake and see the result."

**Behaviour**
- Any logged entry can be reopened from its row on Today, from Dose History, or from its detail screen, at any time.
- Every receipt offers Undo. Undo on a new entry removes only that entry. Undo on an edit restores the original amount, unit, date, time and site.
- Undo acts only if the record is still exactly as that save left it. If it has been changed again, the newer change is kept and the app says so.
- A correction is noted on the record: when it was corrected, and what it said immediately before.
- A second tap on Save is ignored.
- An edit's receipt lists only the fields that changed, old → new (amount, with the unit on both sides when the unit changed; date and time when it moved day; site, with "Site not recorded" for none). Revert and Undo receipts do the same.
- Corrected entries carry an "Edited" tag in Dose History and Full record, derived from their correction notes. It opens that record's detail at "Before that". "Backdated" (logged after the day it happened) is a separate tag.
- After the receipt has gone, an entry's detail screen offers "Revert last correction". It asks first, showing the values it will restore. The revert is noted as a correction of its own, gets a receipt with Undo, and erases nothing.

**Evidence**
- Test: six tests in `UndoTests` (remove only the new record; restore every value; both site histories correct after edit and after undo; stale undo protected; deleted record; skip).
- Observed: undo of a past save returned yesterday to "Not logged" and the site to its prior history; undo of a day-and-site move restored the original and both sites; a stale Undo reported "Not undone… the newer change was kept"; two rapid Save taps produced one record.
- Observed: the same receipt, Undo and View from every screen that saves a dose. A move made in Dose History, an edit on an entry's detail screen and an edit in Full record were each undone in place; a save from the Dose Tracker's Next Up gave the full receipt with next due.
- Observed (Doses tab, Dose History): an older dose was moved from Wed, Nov 18 / Left upper arm (Dose #8) to Sat, Nov 14 / Left glute; View opened the same record, now Dose #6. A second edit set it to 300 mcg. The first receipt's Undo was refused with "Can't undo that earlier change" and the reason, and 300 mcg survived. Undoing in order (second, then first) restored the original exactly. This ran through the debug fixture `-albertStaleUndoTest`, which drives the app's own save and Undo code on the real store, because two receipts are never on screen at once.
- Observed (Dose History, by hand): one record changed in all four fields at once (250 mcg → 300 IU, Nov 18 → Nov 16, Left upper arm → Right abdomen). Undo put back 250 mcg, Nov 18, 9:15 PM, Left upper arm. In the site picker, Right abdomen went back to "14 days ago · Sample Peptide 1"; Left upper arm showed "3 days ago · Sample Peptide 2", which is the restored dose. Both were the same after a force-quit and relaunch.
- Observed (Revert, entry detail, receipt closed): a dose corrected from 2 mg / no site to 3 mg / Left abdomen was reverted to 2 mg / no site. The record then read "Corrected 2 times", with the 3 mg version kept under "Before that". Undo on the revert's receipt put back 3 mg / Left abdomen and withdrew the revert's note (`design/screens/55`, `56`).
- Observed (trust layer, 22 Nov, `design/screens/100`–`101`): two corrections to Dose #10 (250 → 225 mcg with Left thigh → Right abdomen, then 225 → 275 mcg) appear in Correction history as two steps, before → after, with "As first recorded: 250 mcg · Left thigh". Export carried both notes with counts and fingerprint D5B5·7F2F; the same file with one amount altered was refused twice with nothing changed; the real file restored onto an empty install as "verified D5B5·7F2F, 81 doses, 2 corrections", a second restore added nothing, and a fresh export had identical counts. CSV gained a per-dose corrections column. The weight "How is this calculated?" screen listed the 5 and the previous-week weigh-ins behind the averages.
- Test: `CorrectionChainTests` (2), `FingerprintTests` (4: create → edit → export → restore keeps the trail and verifies; altered file refused; file without manifest still reads; weekday plans export identically), `TrendSourceTests` (1).
- Not verified: the site "How is this counted?" screen was built and compiles but was not opened by hand.
- Observed (old → new receipts and Edited, 21 Nov, `design/screens/57`–`69`):
  - In Dose History, the Nov 18 dose (250 mcg · Left upper arm) was changed to 300 mcg · Nov 16 · Right abdomen. The receipt listed exactly those three changes, old → new.
  - After the receipt expired (normal 10 seconds), the row showed "Backdated" and "Edited" as separate tags. Tapping Edited opened the same record, now Dose #6 instead of #8, scrolled to "Before that".
  - Revert gave "Reverted to Wed, Nov 18" with the reverse three changes; Undo of the revert restored 300 mcg · Nov 16 · Right abdomen, "Corrected" back to once, still Edited.
  - After a force-quit and relaunch: the record was unchanged; Right abdomen read "5 days ago · Sample Peptide 2" and Left upper arm "9 days ago" (Nov 12), so the move counted at the new site and no longer at the old one.
  - A Save with nothing changed showed no receipt and added no Edited tag.
  - A unit-only change read "Amount: 250 mcg → 250 mg"; undoing that only correction removed the Edited tag.
  - Dark mode at accessibility text size: tags drop to their own line; the receipt keeps the change line, Undo and View on screen.
- Test: `LogChangeTests` (5): a no-op is no change, "250" equals "250.0", unit-only change, same-day time vs move, clearing a site.
- Observed (correction notes in backups, 21 Nov, `design/screens/70`–`72`):
  - Installing this build over the existing store migrated it from V4 to V5 with all 81 doses and both earlier notes intact.
  - A new correction (Dose #10, 250 → 225 mcg) made 3 notes in total, and the export carried all 3. The new note holds the site's ID as well as its name.
  - After uninstalling the app (all data gone), reinstalling and restoring: 81 doses and 3 notes were added. Restoring the same file again added nothing (121 records already present).
  - A fresh export matched the original exactly once site IDs are read as names (the new install's sites matched by name get local IDs).
  - Dose #10 showed "Edited", "Corrected" and "Before that: 250 mcg · Nov 20 · Left thigh". Revert from the restored note set it back to 250 mcg and noted the revert.
- Test: `CorrectionBackupTests` (7): exact round trip; restore adds every note with its dose; a second restore adds none; notes join a dose already on the device; a backup without notes still reads; a note with no dose, or at a site the file does not include, is rejected.
- Observed: View from the receipt on an entry's detail screen stays on that screen and brings the dose card into view.
- Observed: Dose History keeps its filter ("Sample Peptide 2 · 10 of 80 records") and returns to the last record touched when you leave and come back. A force-quit resets the filter.

**Limits to state plainly**
- Only the most recent correction's "before" values are shown on the record. Earlier ones are stored but not listed.
- Corrections made before this build have no note. The record says "No corrections recorded", which for older records means "none known", not "none happened".
- Backups made before 21 Nov 2026 (this build) carry no correction notes. Restoring one gives "No corrections recorded" for those doses, which means "none known".
- Notes created before schema V5 hold only the site's name, so Revert finds that site by name; a site renamed since then cannot be matched, and Revert refuses and says why.
- The CSV export lists current values only. The correction history travels in the JSON backup.

**Owner if it breaks:** owner to confirm.

## 2a. "The receipt never hides what I need."

**Behaviour**
- The receipt sits above the tab bar and below the content. Every list and detail screen scrolls its last row and its primary action fully clear of it.
- It reads in order: what happened, which entry, amount · unit · site · time, next due, then Undo and View. At accessibility text sizes it stacks and drops next due, keeping Undo and View.

**Evidence**
- Observed: before the fix, "View Full record" sat behind the tab bar on the detail screen and the receipt covered rows in Dose History (`design/screens/38`, `39`). After, with the receipt showing, "View Full record" and "Delete entry" scroll fully clear and stay tappable (`43`, `52`), and Dose History's rows scroll clear (`41`, `54`).
- Observed in dark mode at accessibility text size: Next Up, the receipt on Doses, entry detail, Full record, Dose History (`50`–`54`).
- Not verified: on a real iPhone; with VoiceOver running.
- Known cost: at accessibility text sizes the receipt takes about a third of the screen until it is closed or times out.

**Owner if it breaks:** owner to confirm.

## 3. "I can tell which data came from me and which came from Apple Health."

**Behaviour**
- Imported records are stored apart from the person's own records and always carry a source label ("Apple Health · Apple Watch").
- An imported weight is drawn with a different marker and never replaces a manual weigh-in, its photo or its note.
- Every imported number states its date range and coverage, and opens the records behind it. The steps list marks which days were counted.
- Stop importing and Clear imported data remove only imported records.
- In debug builds using sample records, every such card says "sample data".

**Evidence**
- Test: `HealthTests` (overlap, duplicates, refresh, deleted samples, coverage, same-reading rule).
- Observed: Weight and Workouts each enabled on their own; the insight switched between Steps average, Latest weight and Hidden; clearing imports left weigh-ins, photos, doses and check-ins untouched.
- **Not verified: any of this against real Apple Health.** Live import has never run. The HealthKit entitlement is now in the Xcode target (21 Nov 2026), but no signing team is set, so it has not run on a device. Checklist: `release/health-import-device-checklist.md`.

**Owner if it breaks:** owner to confirm.

## 4. "ALBERT greets me the way I chose, and the plan stays factual."

**Behaviour**
- Data → Profile → Home Greeting, or tap the greeting on Home. Styles, Write my own, Time of day, Hide greeting; Just for today, Keep this greeting, Rotate daily. Nothing changes until Save Greeting; Cancel leaves it as it was.
- Just for today ends at local midnight and the everyday greeting returns. Rotation gives one line per local day.
- The greeting never states plan facts; the Today line reports only what is recorded.

**Evidence**
- Test: `GreetingTests` (12) and `TodayStatusTests` (2): upgrade default, just-for-today lapse and repeat changes, keep clears override, hidden, rotation stability and no-repeat over 400 days for every style, held-out lines, custom text kept exactly with emoji, missing names, time-of-day boundaries, preference encoding, status wording, backdated entries not "just taken".
- Observed (simulator, 21 Nov, `design/screens/73`–`86`): Hey, the founder → tap → Hype → Just for today → "LFG, the founder!" above the plan; still there after a relaunch at 11:55 PM; "Hey, the founder" at 12:05 AM. Supportive rotate: same line across four launches on Nov 21, a different line on Nov 22. Custom "Today is your day, {name}!" with the founder, a long hyphenated name, and no name ("Today is your day!"). On Nov 23 with two due: one logged gave "1 logged today · 1 still scheduled · 1 not logged"; a backdated save landed under Sat, Nov 21 without changing today; Undo restored "not logged". Dark mode at accessibility XL and an iPhone 17e checked; Log stays on the first screen.
- Observed (22 Nov, `design/screens/95`–`99`): with Adapt on, "One on today's plan, Alex." while a dose was due, "All set for today, Alex." right after logging it, and back to the plan line after Undo; first-run screen on a fresh install; receipt with a draining Undo bar; with Reduce Motion and large text, "Undo available for 20 seconds" in place of the bar. Test: `AdaptiveGreetingTests` (5).
- Not verified: VoiceOver spoken output (label, hint and "Change Home greeting" action are set in code); haptics (the simulator has none); emoji typed through the simulator keyboard (covered by tests only); the minute timer turning over at midnight with the app left open (relaunches were used); a real iPhone.

**Owner if it breaks:** owner to confirm.

## 5. "I can tell at a glance what else I took today."

**Behaviour**
- Supplements & Medications sits below Today on Home, collapsed to one line ("1 of 6 scheduled items logged"), and expands in place grouped by time of day.
- Items, amounts, units, categories and schedules are the person's own. Setting them up never records anything as taken.
- These records never count toward peptide doses or injection-site history.

**Evidence**
- Test: `SupplementTests` (6): weekday schedules, separate morning and evening occurrences, as-needed never scheduled, summary counts scheduled occurrences only, stable occurrence IDs, backup round trip and merge.
- Observed (simulator, fictional data, 22–23 Nov, `design/screens/87`–`94`): Sunday with the weekly Sample Peptide 1 due and "0 of 6 scheduled items logged"; logging Vitamin D3 with a double tap on Save made one record and showed "1 of 6"; still logged after a relaunch; time corrected 8:30 → 7:30 with an old → new receipt, then Undo restored 8:30; a new Omega-3 log undone took the count from 2 back to 1; an as-needed Electrolytes log left the count at 1 of 6; Monday added Zinc (Mon/Wed/Fri) for "0 of 7"; History listed past days with item and date filters; collapsed card readable at accessibility XL; the V5 store upgraded to V6 with all 81 peptide doses kept; export → uninstall → restore → restore again → export gave identical items (7), entries (21) and peptide records (80).
- Not verified: the item editor's set-time picker and archive flow by hand (built, not exercised); VoiceOver; a real iPhone.

**Owner if it breaks:** owner to confirm.

## 6. "The documents I keep stay mine, exactly as I gave them."

**Behaviour**
- Photos and files (PDFs, images, documents) can be attached to a date, an entry, or neither. ALBERT stores them on the iPhone and never reads or interprets them.
- They can be viewed, opened full screen, shared, re-labelled and deleted, and they are included in backups.

**Evidence**
- Test: `AttachmentBackupTests` (5): byte-for-byte round trip and manifest count, restore twice adds once, a missing entry link is dropped with the file kept, empty file rejected, older manifests still verify.
- Observed (simulator, fictional files only, 22 Nov, `design/screens/102`–`103`): a sample photo from Photos and a sample lab-panel PDF from Files attached, titled, dated and one linked to Sample Peptide 1; shown in Records and on that entry's detail screen; opened full screen; survived relaunch; export carried both (manifest 2), uninstall → restore gave the PDF back with an identical checksum, a second restore added nothing; delete removed the stored file.
- Observed (Find values, 22 Nov, `design/screens/104`–`105`, fictional scan image): on-device recognition proposed Weight 200.0 lb, Body fat 22.4 %, Skeletal muscle mass 90.5 lb and the date Jul 16, 2026, each with its source text, all unticked; ticking two and tapping Add 2 stored exactly those two, listed on the file as "Added to your records from this file". Export carried the weigh-in's source link and the measurement (manifest 1). Test: `ExtractionTests` (6), backup provenance test (1).
- Observed (review screen, 22 Nov, `design/screens/104`, `106`, `107`): thumbnail and Preview original; all rows unselected and the primary button dimmed until one is chosen; "Already added from this file" on a second pass; a blurred, tilted fictional scan still read correctly and rated Clear; editing 200.0 → 201.5 selected the row, marked it Edited, and the button read "Add 1 Selected to My Records"; Cancel saved nothing. Tests: confidence tests (2).
- Observed (close the loop, 22 Nov, `design/screens/108`–`110`): V8 store migrated to V9 with all records; 200.0 corrected to 201.5 and added → "Added to your history" with the correction noted; Progress shows a paperclip on both document-sourced weigh-ins; the weigh-in detail shows the file and "Read from: … (read as 200.0 lb, corrected to 201.5 lb)"; deleting that weigh-in removed its link and the next review no longer said "Already added"; Add then Undo left measurements unchanged (1); review screen at accessibility XL fits without truncation.
- Observed (hard cases, 22 Nov, debug read-test over fictional files, `design/screens/111`): clean scan and a sideways photo with EXIF orientation 6 → all three values; blurred and tilted → weight and body fat after the second pass; dim → all three, "Too dark" noted; screen-stripe overlay → all three, "Stripes from a screen" noted; glare over the weight → body fat only, weight not guessed, "Bright glare" tip shown with "Not found in this file: weight, skeletal muscle mass"; a 6-page text PDF → "Read pages 1–4 of 6" with weight from page 2, then body fat from page 6 after reading pages 5–6; a note with no numbers → nothing proposed. Tests: `CaptureQualityTests` (4), `ExtractionMergeTests` (2). Device checklist: `release/document-reading-device-checklist.md`.
- Not verified: the "couldn't read this" and "no values found" states by hand (built, covered by extractor tests); VoiceOver on the review screen; real photos of screens (glare, angle, blur), multi-page lab PDFs, kg-only documents, and other scanner brands' layouts.
- Not verified: attaching from the camera roll and Files on a real iPhone, iCloud Drive files that are not downloaded, very large PDFs, VoiceOver on the Records screens.

**Owner if it breaks:** owner to confirm.

## 7. "I can find anything in my own history, and see where it came from."

**Behaviour**
- Your Record shows every dose, skip, weigh-in, body measurement, supplement entry, check-in and document on one timeline, with source badges, and opens the real record behind each row.
- Plain-word search shows how it was read ("Read as …") and only ever returns the person's own records.
- Scheduled doses in the last 30 days with no record are listed as a fact, each with a way to record it.

**Evidence**
- Test: `RecordQueryTests` (6), `RecordSummaryAndGapTests` (2).
- Observed (simulator, fictional data, 22 Nov, `design/screens/112`–`114`): 123 records since Nov 23, 2025 with counts by kind, "2 from a document", "1 corrected", and "5 scheduled doses in the last 30 days have no record"; "when did I last use my left thigh" read as “left” “thigh” and returned the two Left-thigh doses, newest first.
- Observed (second pass, `design/screens/115`–`118`): Home "Your record" card with the latest three records and "5 earlier scheduled doses without a record"; month cards with compact rows and a pencil mark on the corrected dose; "how many doses in november" → "32 doses in November 2026" with "Read as Doses · November 2026" and Export; "corrected weigh-ins in july" → 0 records with "Without Corrected: 1 record". Tests: `RecordIntentTests` (5).
- Not verified: VoiceOver on Your Record; the exported CSV opened in another app; performance with several years of records on a device.

**Owner if it breaks:** owner to confirm.

## Claims that go beyond the evidence

Do not make these to customers yet.

| Claim | Why not yet |
|---|---|
| "Works with Apple Health / Apple Watch / Oura…" | Never tested on a device |
| "Your history is complete" or "audit trail" | Every correction note is kept and backed up, but the screen shows only the latest, records corrected before 21 Nov 2026 have none, and nothing is tamper-evident |
| "Undo anything" | Receipt Undo lasts only until the receipt closes: 10 seconds, 20 at accessibility text sizes, no limit while VoiceOver is on. The app does not state the time on screen. After that, Revert last correction steps back one correction at a time; earlier versions are stored but not listed |
| "Reminders you can rely on" | Delivery on a locked phone is unverified |
| "Accessible" | VoiceOver has not been run. In code the receipt is announced when it appears, reads as one sentence (what happened, entry, amount, unit, site, time, next due), then Undo, View, and "Close receipt", and does not time out while VoiceOver runs. Nobody has listened to it. Dark mode and accessibility text sizes were checked by eye on Next Up, the receipt, entry detail, Full record and Dose History |
| "Reduce Motion supported" | The running app reports the setting as on, and the code removes movement when it is; nobody has watched the difference |
| "Encrypted" or "secure backup" | Backup files are plain and include photos |

## Support

There is no support path in the app. Data has no contact, help or feedback row, and no support address, privacy policy URL or named owner exists.

**Decision needed from the founder before promising support:**
1. Who answers a tester who says "my entry is wrong": a named person and an address.
2. How fast: a stated response time you can keep.
3. What a tester sends: build number and a description are enough; the app has no diagnostics export, and adding one means deciding what it may contain.

Until those are settled, the honest wording to testers is that this is a test build with a direct line to the founder, not a supported product.

## 8. The daily loop (2026-11-22)

- Promise: logging a scheduled dose takes three taps from Home (Log, site, Log), and the button says exactly what will be saved, including the day for a late entry.
- Promise: the whole stack is visible for the week around today, and a planned day off never looks like a gap.
- Observed (`design/screens/119`–`121`): missed-dose Home with "Not logged · yesterday" and a dashed "no record" mark; one-screen log sheet with "Log 1 mg for Sat, Nov 21"; after saving, "Saved under Sat, Nov 21", the gap gone and a check in the grid. Tests: `StackWeekTests` (5).
- Not verified: one-handed use on a device; the grid with eight or more active entries; VoiceOver reading of each grid row.

## 9. Reminders (2026-11-22)

- Promise: one starred priority peptide; three modes; each entry shows its real next reminder; no reminder on rest days, pauses, after an end date, or for anything already logged or skipped.
- Promise: private lock screen by default, normal delivery by default, permission asked only after ALBERT explains why.
- Observed: `design/screens/122`–`130` and the simulator section of `release/reminder-device-checklist.md`. Tests: `PriorityReminderTests` (12), `ReminderLandingTests` (2).
- Not verified: lock-screen tap into the app, snooze, Focus and Time Sensitive, delivery with the app force-quit (all on a physical iPhone).

## Nothing leaves the record without a trace

Applies to doses, weigh-ins (with their photo) and supplement entries. Body measurements and check-ins are not yet covered.

Added 22 November 2026 (category pass, `docs/category.md`).

**Behaviour**
- *Remove from record* (entry editor) and the swipe in Dose History act at once, because removal is reversible: a receipt says "Removed from your record", names the dose and offers **Put back**. The dose moves to Data › Removed entries exactly as it was, with its correction notes. Its scheduled day counts as "without a record" again. Weigh-ins (photo included) and supplement entries do the same from Progress, the weigh-in screen, Home's Supplements and the supplement history.
- *Put back* returns the same record with the same ID, times, amount, site and notes. If another entry has answered its scheduled dose since, it returns as an extra entry and nothing else changes.
- *Erase permanently* is the only path that destroys a removed dose; it asks first and says backups already saved still contain it.
- Data › Record activity lists every write, correction (with the fields that changed), removal, put-back and plan save, newest first, from timestamps written when each happened, and what has changed since the last backup saved from this iPhone.
- Backups carry removed doses and count them in the manifest. A restore never brings back a dose removed on this device and never removes a dose that is in the record here.

**Evidence**
- Test: `RemovalTests` (round trip with corrections and fingerprint; a dose cannot be both live and removed; the two restore protections; older backups; the put-back occurrence rule), `LedgerTests`, `RecordFactsTests`.
- Observed: see `design/screens/140`–`143`.
- Not verified: on a real iPhone; VoiceOver.

**Owner if it breaks:** owner to confirm.
