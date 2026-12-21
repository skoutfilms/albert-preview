# Decisions

## 2026-11-21 — Schedule engine

- The engine is a separate Swift package (`AlbertCore`) with no UI or storage, so it can be tested without a simulator.
- Plans are stored as local calendar days plus a saved time zone. Travel and daylight-saving changes cannot move a dose to another date.
- A plan's end date is inclusive. The plan stays visible afterwards with status "ended".
- A pause does not shift an on/off pattern. Days resume where the calendar says they would have been. Revisit if testers expect the block to restart on resume.
- Occurrence IDs are `planID|yyyy-mm-dd`, so confirming the same occurrence twice resolves to one record.
- Minimum iOS is set to 17 in the package (SwiftData needs it). Confirm against testers' devices.

## 2026-11-21 — Logs, skips and corrections

- A skip is a log record with `isSkip = true` and no site. It marks the day as answered and is never site use.
- An entry confirms the scheduled day it actually happened on. Editing its time re-resolves which occurrence it confirms; an entry on an off-day, or a second entry on a day already confirmed, is kept as an extra record.
- Site history is computed from confirmed logs on every read (`SiteLedger`), never stored.

## 2026-11-21 — Reminders, export and restore

- Reminder text is deliberately vague ("You have a scheduled entry.") so nothing tracked appears on a lock screen.
- Reminders are queued 14 days ahead, 48 at most across all plans, and reconciled on every relevant change and on reopen.
- A confirmed or skipped occurrence gets no reminder.
- Backup is JSON, schema version 1, with stable IDs, decimal-string amounts, both timestamps and the original zone.
- Restore validates the whole file first, shows a preview, then applies in one save with rollback on failure.
- Records are matched by ID. A backup site whose name already exists locally is mapped onto the local site, so a restore on a clean install keeps the default site list but site IDs in a later export differ from the original backup.
- What leaves the phone: nothing, unless the user exports a file. No analytics, no account, no network calls.

## 2026-11-21 — Blends

- A blend is an ordinary entry with a list of components (name, amount, unit). It has the same schedule, reminder, log, skip and site tools as any other entry.
- Logging a blend creates one record and one site use, never one per component.
- Each log stores a snapshot of the components at the time. Editing the blend later does not change past logs.
- The app does not scale component amounts if the logged amount differs from the usual amount. It records what was entered and calculates nothing.
- Backup schema stays at version 1: `components` is an optional field, so backups made before blends still read.

## 2026-11-21 — Audit follow-up

- A past entry is resolved against the plan revision in force on its day. A revision applies from the local day it was made; days before the first revision use the first revision.
- Every change is saved immediately. The app does not rely on delayed autosave.
- Pause is open-ended until resumed. Resuming ends the pause yesterday, or removes it if it began today.
- A plan keeps the time zone it was created in until the user changes it in the editor.
- Reminders: 60 days ahead, 48 at most.
- The store has a declared schema (V1) and a migration plan. A store that cannot be opened is reported and left untouched, never deleted.
- Still undecided, and the founder's call: file protection level, whether the store is in device backups, and whether a blend's component list should be hidden when the logged amount differs from the usual amount.

## 2026-11-21 — Progress

- Progress records dated weights with an optional note. Stored exactly as entered, with unit.
- Latest reading and trend are shown separately. The trend is the mean of entries in the last 7 local days minus the mean of the 7 days before, and needs at least two entries in each window.
- The chart line is a trailing 7-day average. Display uses the unit of the most recent entry; older entries in the other unit are converted for display only.
- The screen never relates a weight change to an entry in the stack.
- Store schema is now V2 (adds `WeightEntry`) with a lightweight V1 to V2 migration stage. Backup schema stays at 1; `weights` is an optional field.

## 2026-11-21 — Home and visual identity

- Tabs are Home, Doses, Progress, Data. History is opened from the Doses tab. The old Today tab is replaced by Home.
- Home order: greeting, latest weight with trend, Today's plan, recent weigh-ins. Order is a founder decision still open.
- Weight changes are stated with a direction and a named comparison point ("since yesterday's weigh-in", "7-day average vs the week before"). No colour judges a change as good or bad, because the app does not know the goal.
- Identity: warm paper canvas, spruce green accent, serif display type for the greeting and key numbers, system type elsewhere. Defined in `Theme.swift`.
- Default sites renamed to "Left abdomen", "Right thigh" and so on (eight sites). Only applies to new installs; no real data existed.
- The profile name is stored in app preferences on the device and is not in backups yet.
- After saving a log, Home shows a banner with Undo for seven seconds; the row keeps its own Undo, and tapping a logged row reopens it for correction.
- Reference screenshots of other apps are not kept in the repo. `design/screens/` holds ALBERT's own screens with fictional data.

## 2026-11-21 — Progress photos and Home order

- Home order is now: greeting, Today's plan, latest weight with 30-day trend, recent weigh-ins (founder decision).
- Demo fixtures are "Sample Peptide 1/2/3": due today, mid-cycle day off, coming up. Real names come from what the user types.
- A weigh-in can carry one optional photo, chosen with the system Photos picker (no photo-library permission is requested; the app receives only the picked image).
- Photos are JPEG files in the app's Application Support folder, named by the weigh-in's stable ID, resized to 1600 px on the long edge, written with file protection. The store schema did not change, so existing weigh-ins load as "no photo".
- Changing a photo never writes to the weigh-in record.
- The photo's own capture date (EXIF) is shown as "Photo taken …" only when it is a different day from the weigh-in. The weigh-in time stays the record's date.
- Superseded below: photos are now included in JSON backups.
- Erase all data removes photos. Deleting a weigh-in removes its photo.
- Demo "photos" are abstract art drawn in code. No photo of a person is in the repo.
- "Day off" is reserved for planned breaks in an on/off cycle; other non-scheduled days read "Not today".

## 2026-11-21 — Side-by-side photo comparison

- Compare shows two weigh-in photos, earlier on the left, each with its weight and date, plus the weight difference and days between.
- Opened from Progress ("Compare two photos", shown once two weigh-ins have photos) or from a weigh-in's detail screen, which pairs it with the photo furthest away in time.
- It states the difference only. No judgement, no attribution to anything in the stack.
- Photos are cropped to a 3:4 frame for the comparison; the originals are untouched.

## 2026-11-21 — Photos in backups

- A backup embeds each progress photo as JPEG data inside the JSON, keyed by its weigh-in ID, with the photo's capture date. Backup schema stays at 1; `photos` is optional, so older backups still read.
- One file keeps restore simple. The cost is size: roughly a third larger than the photos themselves, and the whole file is held in memory. Revisit with a packaged format if people keep hundreds of photos.
- Restore never replaces a photo already on the device. It does add a missing photo to a weigh-in that already exists.
- Records are saved before photo files are written. If a photo write fails the restore reports it, and importing the same backup again fills in what is missing.
- CSV exports contain no photos.

## 2026-11-21 — Dose Tracker

- The Doses tab is titled "Dose Tracker": Next Up, My Protocol, daily check-in, Dose Timeline, Recent Doses.
- Next Up is the earliest unconfirmed scheduled occurrence across all plans; entries on the same day are shown together. Days off, pauses, finished plans and as-needed entries never appear. Home and Doses both read the same engine.
- "Dose #N" counts confirmed doses for one entry, ordered by actual event time. A backdated dose renumbers later ones. Screens hold a dose by its record ID, so an edit keeps you on the same record.
- "Backdated" means the record was entered on a later local day than it happened.
- A check-in is one record per local day: feeling (required), energy, appetite, note. One tap saves. Shown elsewhere as "You noted", never as a finding. Store schema V3; included in backups.
- Full Journey lists one entry's doses and skips newest day first, with that day's check-in if a dose record exists on the same date.
- The Dose Timeline plots amounts logged, with weight on the same date range in a separate chart below. It models nothing. A modelled "Estimated Levels" chart is a research ticket only: `research/estimated-levels-ticket.md`.
- The old entry list screen was replaced; editing a plan and deleting an entry now live on the entry's detail screen.

## 2026-11-21 — Connected Sources (Apple Health, read-only)

- Full Journey opens latest dose first (founder decision).
- First integration is Apple Health only, opt-in and read-only: weight, daily steps, workouts, each its own switch. Access is requested when a category is switched on. Lookback is 30 days and is stated on screen. Provider research: `research/health-integrations.md`.
- One shared record shape for imported data (`HealthRecord`: stable ID, kind, start and end, value, unit, source, local day). Manual weigh-ins stay in their own store, with their photos and notes, and are never merged into or replaced by imports.
- Imported records are a local cache in a separate file, excluded from device backup, never in ALBERT backups or CSV exports, and never sent anywhere. Reason: App Review Guideline 5.1.3(ii) bars storing personal health information in iCloud.
- Daily steps: one total per local day. Overlapping time from two sources is counted once, from the higher-priority source. With real Apple Health, the day total comes from Apple's own merged statistics query.
- Workouts: two records overlapping by at least half of the shorter are one session, kept from the higher-priority source and marked "also recorded by".
- An imported weight within ten minutes and 0.1 of a manual weigh-in is treated as the same reading; the manual one is kept in the trend.
- Refresh replaces the cached window with what the source has now: unchanged records are left alone, deleted source records are removed, a failed read changes nothing.
- A day with no data is unknown, not zero. Averages use days with data and state the coverage. Today is excluded from step averages because it is unfinished.
- The app cannot tell declined access from no data, so it says "No … data available to ALBERT".
- Insights are counts and averages with their date range, coverage and source, each linking to the records. Nothing relates them to doses.
- Debug builds can swap in a fixture source; the demo data turns that on. Release builds always use Apple Health.
- NOT DONE: the HealthKit capability is not added to the Xcode target, because that touches signing. Live import is unverified. Steps are in `release/health-import-device-checklist.md`.

## 2026-11-21 — Today timeline and the logging loop

- Home insight defaults to the 7-day steps average, worded "8,744 steps/day · 5 of 7 days recorded". It appears only with at least 4 of the last 7 days recorded. Data → Home insight switches it to Latest weight or Hidden. The latest weigh-in keeps its own card.
- Home's first card is a Today rail. Order: due, not logged (last two days), logged or skipped, planned days off, then one Next row. The first actionable entry is the only filled block.
- Each state has its own word and marker shape (filled syringe, dashed question mark, ringed tick, skip glyph, dashed moon), so it reads without colour.
- "Not logged" is the wording for a scheduled dose on a recent day with no record. It opens the sheet on that day, and offers "Mark as skipped instead".
- Logged entries stay on Today all day as the way back to the record; tapping one edits it. Today lists entries by the day they actually happened.
- The receipt banner shows name, amount, unit, site, time and that entry's next due date, with Undo for 8 seconds. After an edit it reads "Updated"; after a move to another day, "Moved to <day>" with View, which opens that entry's detail on the same record.
- A second tap on Save is ignored, so a double tap makes one record.
- Motion: rows and the banner animate so the eye follows the change. With Reduce Motion on, changes cross-fade with no movement.
- At accessibility text sizes the focal card drops its secondary line and the banner keeps to its title, so Log stays on the first screen.
- Design references: `research/design-study-today.md`.

## 2026-11-21 — Recovery: Undo, View, and what a record can prove

- Logged entries stay on Today all day in a "Logged today" / "Done for today" group, expanded by default, with a count and one Hide/Show control (founder decision). Anything still due sits above it. The collapsed state lasts for the session.
- Every receipt offers Undo and, where a record exists, View. A past save names its day ("Saved under Fri, Nov 20"); a move names the new day.
- Undo removes a newly created record, or restores an edited one to its prior amount, unit, time, site and schedule link. It acts only if the record still matches what that save left; otherwise it keeps the newer change and says so.
- The receipt is shown only after the save succeeds. A failed save rolls back and keeps the sheet open.
- Receipt time is 10 seconds, 20 at accessibility text sizes, where it shows only its title and actions.
- Each correction stores what the record said before (store schema V4, `LogRevision`). The entry's detail shows Happened, Entered, Corrected and the latest prior values, and omits what was never captured. Undoing a correction removes its note.
- The steps list marks the days counted in the 7-day average.
- Promises, evidence and open ownership: `release/promises.md`.
- Every screen that saves a dose (Home, Dose Tracker, Dose History, entry detail, Full Journey) uses one shared receipt and Undo (`Receipts.swift`). View opens the record's detail, or on the detail screen moves to that record.

## 2026-11-21 — The receipt, finished across screens

- The receipt is a bottom safe-area inset, not an overlay. Lists and detail screens scroll their last row and primary action (View Full Journey, Delete entry) fully above it, and it sits above the tab bar.
- Reading order: what happened (headline), which entry (name), then amount · unit · site · time, then next due, then Undo and View. At accessibility text sizes the text and actions stack, and next due is dropped so Undo and View stay on screen. This replaces the earlier "title and actions only" rule.
- View clears the receipt on the screen it came from and carries it onto the entry's detail, so Undo stays in reach. On the detail screen itself, View brings the dose card into view and selects that record.
- Dose History keeps its entry and date filters and the last record touched (`@SceneStorage`) while you move around the app. A force-quit resets them; that is how scene storage works.
- After a save or Undo, Dose History scrolls to the record wherever it now sorts and tints its row while the receipt shows.
- Undo of an edit says "Restored", and names the day ("Restored to Wed, Nov 18") only when Undo moved the entry back to another day.
- Demo data uses a fictional first name.
- Revert last correction (entry detail): available after the receipt is gone. It confirms with the exact values, then applies them as a new noted correction. It is not a deletion, so reverting twice returns to the corrected values. Undo on its receipt withdraws the revert. If the old site no longer exists, it refuses and says why.
- Principals essay and an AI research assistant's report sifted in `research/principals-gold.md`. ALBERT never claims to be a principal; the company answers for everything the app says.

## 2026-11-21 — Show what changed, and keep it findable

- Edit, revert and Undo receipts list only changed fields, old → new, from `LogChange` (AlbertCore). A unit change shows amount and unit on both sides; a move shows both dates with times; a same-day time change shows times only. The list replaces the "new values" line, which would only repeat them.
- "Edited" is derived from `LogRevision` rows, never stored. It is a tappable tag in Dose History and Full Journey that opens the exact record (by ID) scrolled to its correction block; tapping the rest of the row still edits. VoiceOver gets the same two actions.
- "Backdated" (entered after the day it happened) and "Edited" (changed after logging) stay separate. Moving a dose to an earlier day can make it Backdated as well, because it then happened before it was entered.
- The correction block on the detail screen has its own accent tint so "Before that" and Revert are easy to find.

## 2026-11-21 — Correction notes in backups

- Backups add an optional `corrections` list (format stays schema 1; older files read as "no notes known"). Each note: id, logID, changedAt, prior amount (decimal string), unit, eventTime, siteID, siteName.
- Export includes only notes whose dose is in the file. Restore validates that every note's dose and site are in the file, merges notes by their own ID, and remaps the site ID when the device already has a site of that name.
- Store schema V5 adds `siteID` to `LogRevision`, via a lightweight migration from a frozen V4 model. Revert matches a site by ID first, then by name for older notes.
- Notes withdrawn by Undo are deleted, so they are never exported; a backup shows each record as the app does.

## 2026-11-21 — Ready for a personal iPhone install

- Bundle ID is `app.albert.preview` (founder decision); `com.example` IDs are refused for personal signing. On a device this is a new app with its own empty store.
- The target points Code Signing Entitlements at `ios/AlbertTracker/HealthKit.entitlements` (HealthKit, no clinical records). Read-only; the usage string says it never writes.
- Signing team is still unset: the founder chooses it in Xcode with their Apple ID.

## 2026-11-21 — Home Greeting

- Pure resolver in AlbertCore (`Greeting.swift`): Hidden → today's override → fixed or custom → rotation, evaluated with an injected date and time zone. Preferences are one JSON value in UserDefaults (`greeting.prefs`); nothing else is stored, nothing leaves the device.
- Upgrades keep the old greeting: with no saved choice the mode is `classic` ("Hey, {name}", or a time-of-day line with no name). Opening and saving the editor without changing anything keeps it exactly.
- 34 library lines with stable IDs (`hype.lfg` …). Hype and Drill Sergeant are opt-in. Six lines are pickable but never rotated (No days off energy; Another day, another protocol; One dose at a time; Your stack is waiting; Right on time; Let's keep the streak clean) because they can read as a dosing instruction, a timing judgment or streak pressure.
- Rotation: a seeded shuffle per round, every line once before repeats, never yesterday's line. Two-line styles alternate. Stable across launches because it depends only on the local day.
- "Just for today" lapses at local midnight by comparing its stored day; nothing needs to run at midnight. Home re-renders each minute and on any name or preference change.
- With no name, `{name}` and its joining comma go ("Ready?"), and a name-only line becomes "Hey". `{firstName}` does not exist in the project, so only `{name}` is supported.
- Today status reuses the existing summary: "1 logged today · 1 still scheduled". A logged row adds "just now" / "25 min ago" only when the dose actually happened in the last two hours (by event time), so a backdated save never looks just taken.
- At accessibility text sizes the greeting uses the title-2 serif so Log stays on the first screen.

## 2026-11-22 — Supplements & Medications

- Separate models (`SupplementItem`, `SupplementLog`, store schema V6, lightweight from V5), not peptide `Compound`/`LogEvent`, so these records can never reach dose numbers, injection-site history, the Doses tab or peptide Undo.
- Schedules (AlbertCore `Supplements.swift`): daily, selected weekdays, or as needed, with one or more time-of-day labels or set times per item. Each slot is its own occurrence (`supp|item|day|slot`), so morning and evening are logged separately. Saving an item records nothing.
- Home: a collapsible card directly below Today, collapsed by default, remembered between launches; "2 of 5 scheduled items logged" counts scheduled occurrences only. Shown only when at least one active item exists and "Show on Home" is on (Data and Manage).
- Logging reuses the shared receipt with old → new change lines and Undo (same stale-change rule). Confirming a scheduled row twice updates the first record; the sheet ignores a second Save tap. As-needed items can be logged any number of times.
- A log keeps the item's name as it was; items are archived, never deleted, so history survives renames and archiving. No correction notes or Revert for supplements yet.
- Backups carry `supplementItems` and `supplementLogs` (optional; older files read as none), validated and merged by ID.
- Demo data adds seven fictional items (several morning items, one twice daily, one Mon/Wed/Fri, one as needed) with three days of sample logs.

## 2026-11-22 — Home and greeting, final order

**Greeting resolution (final).** Hidden → today's "Just for today" choice → if *Adapt to my day* is on: a dose that actually happened in the last two hours ("One down, {name}." / "All set for today, {name}.") → something still on today's plan ("One on today's plan, {name}." / "3 on today's plan, {name}.") → the everyday choice (a fixed line, custom text, Time of day, or a daily rotation of a style).
- Adapt is **off by default** and off for anyone upgrading, so the words people chose stay theirs; it is a toggle in Home Greeting with copy that says exactly what it does. Preferences saved before it existed read as off.
- Adaptive lines report recorded facts and the saved plan only. They never instruct ("take your dose"), judge timing, or guess how someone feels. A backdated save never counts as "recent" (judged by when it happened).
- Styles stay as shipped: Hype, Confident, Supportive, Calm, Minimal, Drill Sergeant, Write my own (`{name}`), Time of day, Hide. Live preview in the Home serif; nothing changes until Save Greeting.

**Home order (final).** Greeting → Today (one filled card: the first thing to log; then other due and not-logged rows; then Done for today; then days off and Next) → Supplements & Medications (collapsed, only when set up) → Latest weight → optional insight.
- One filled primary button on screen at a time: Log on the focal card, or "Add your first entry" on first run. Weight actions are quiet capsules.
- The latest weight is title-size, never larger than the greeting. The separate "Recent weigh-ins" card is gone; the weight card links to Trends and history.
- First run says what to do and where data lives ("Kept on this iPhone. No account."). All done reads "Done for today", and the adaptive greeting (if on) says "All set for today".
- At accessibility sizes the greeting drops to title-2 so Log stays on the first screen.

**Receipts and Undo.**
- Distinct icons: a check for saved, a reverse arrow for Undone and Restored, an alert when nothing changed.
- A light success haptic on save and Undo; a warning haptic when nothing was changed.
- *(Superseded 22 Nov 2026, "Micro-interactions": the bar is gone.)* A thin bar drains over the Undo window (10 s, or 20 s at accessibility sizes). With Reduce Motion it is replaced by "Undo available for N seconds". While VoiceOver runs there is no limit, so no bar.
- Unchanged: a receipt only after a successful save, old → new for corrections, Undo never overwrites a newer change, View opens the exact record.

## 2026-11-22 — Trust layer: correction history, provenance, verifiable export

**Correction model (kept, not replaced).** `LogRevision` already stores, per correction, the dose's complete prior values (amount, unit, time, site name and ID) and when it changed. The "after" values are derived: the next note's prior values, or the record as it is now (`CorrectionChain`, AlbertCore). So the full chain is reconstructable without storing values twice, and every step can restore the exact prior state (Revert and Undo already use it).
- Notes are never edited. Two deliberate exceptions remain, both decided earlier: Undo inside the receipt window withdraws its own note (the change is treated as never saved, so undoing the only correction removes "Edited"), and Erase All deletes everything. Revert does not erase; it adds a note.
- An optional per-correction note field was not added in this pass (it needs a store migration and a field on the edit sheet). Recorded as a follow-up.

**Correction history.** Entry detail → "See what changed" / "See all N corrections" opens every correction newest first, each as field: before → after with its time, plus "As first recorded". Reached from Dose History and Full Journey through the Edited tag.

**Provenance.** Two "How is this counted/calculated?" screens read the same functions as the numbers they explain:
- Site history ("Last logged 3 days ago"): each site's latest confirmed doses, across entries, with the counting rules (skips, no-site doses and supplements excluded; calendar days).
- Weight 7-day average: the exact weigh-ins in each window and their means, from `Trend.windows`, which `Trend.summary` now also uses, so the explanation cannot disagree with the number.
- Health insights already open their source records; dose numbers are explained on the Full Journey.

**Verifiable export.** JSON backups now carry a manifest: counts (doses, corrections, entries, weigh-ins, photos, check-ins, supplements, supplement entries) and a SHA-256 fingerprint of the file's contents without the manifest.
- After export, Data shows what was saved and a short fingerprint ("D5B5·7F2F").
- On restore, every count and the fingerprint are re-checked before anything is shown. A damaged or altered file is refused ("does not match its own fingerprint… Nothing was changed"). Older files without a manifest still restore, and the preview says so.
- The fingerprint identifies one file. Restoring then exporting again gives a new fingerprint (new export time, the device's own site IDs) with the same counts. It detects damage; it is not a signature and does not prove who made the file.
- To make fingerprints stable, weekday plans are now always written in sorted order (same JSON shape; old files read unchanged).
- CSV keeps current values and adds a "Corrections (details in JSON backup)" count per dose.

## 2026-11-22 — Records: on-device documents and photos (Phase 1)

**Boundary with Einstein / EDGE.** ALBERT is the personal record of what someone actually did, plus the evidence they choose to keep. It does not interpret labs, suggest protocols or give treatment advice; that is clinical decision support and belongs with a clinician and tools built for it (such as EDGE). "ALBERT remembers what I did. Einstein helps my doctor think." Any future hand-off goes through a user-initiated export.

**Model.** `RecordAttachment` (store schema V7, lightweight from V6): stable ID, title, original file name, content type (UTI), date added, optional local day ("the date on the document"), optional entry (peptide) link, note, size. The bytes are stored as one file per attachment in Application Support/Attachments, named by ID, with complete file protection. File first, then record; if either fails nothing is left behind.
- Add from Records (Data → Records), the Home + menu, or an entry's detail screen (Records card, pre-linked to that entry). Photo library or Files (PDF, images, text, other documents); 25 MB per file so backups stay usable.
- View in-app, open full screen (Quick Look on a titled copy, so markup cannot change the stored original), share or save a copy, edit title/date/entry/note, delete with confirmation (permanent; shared copies are unaffected). Erase All removes them.
- Every surface says: "Attached by you. ALBERT keeps this file on your iPhone and does not read or interpret it."

**Backup.** JSON backups carry attachments byte for byte (optional `attachments`, counted in the manifest and covered by the fingerprint). Restore merges by ID; a link to an entry that is in neither the file nor the device is dropped, the file kept. Backups with large files become large; CSV does not include attachments.

**Not in Phase 1, by design.** No OCR, text extraction, Vision, AI reading or summarising, no automatic values written to weigh-ins or doses, no cloud. The Release binary was checked for text-recognition and networking APIs: none.
- Phase 2 (later, separate decision): optional, on-device suggestions such as "This photo may show Weight 200.0 lb on Oct 12. Add as weigh-in?" that write nothing until the person confirms each value, with the attachment kept as the source.
- Phase 3 (never in ALBERT): interpreting results, flagging ranges, or suggesting protocols.

## 2026-11-22 — Find values in a file (Phase 2, first slice)

**Pipeline: Read → Propose → Person confirms → Store with provenance.** ALBERT acts as a careful data-entry assistant, never as a clinician.
1. *Read* (on device, only when the person taps "Find values in this file"): PDFs with real text are read with PDFKit; images and scanned PDFs (first 4 pages) go through Vision `VNRecognizeTextRequest`, which runs entirely on the iPhone (iOS 13+, so it works on the iOS 17 minimum). No network, no model download.
2. *Propose* (`DocumentExtractor`, AlbertCore, pure and unit-tested): finds Weight, Percent Body Fat and Skeletal Muscle Mass next to their labels (same line or the line below), the unit (lb/kg/%), and a date (US numeric, ISO, and month-name forms). Labels such as "Lean", "Fat Mass", "Ideal", "Target" never count as weight. Implausible numbers (OCR noise) are dropped; no value is ever judged against a range.
3. *Confirm*: a review screen lists each value with the exact text it was read from, editable value and unit, and a "Measured on" date (from the document when found, otherwise the attachment's date). **Every value starts unticked**; Add is disabled until the person ticks something.
4. *Store*: weight → `WeightEntry` plus a `WeightSource` link (attachment ID and source text); body fat and skeletal muscle mass → `BodyMeasurement` (with attachment ID and source text). Schema V8, new models only, so older stores migrate untouched. Backups carry measurements and each weigh-in's source attachment ID.
- The attachment screen lists everything added from that file, each removable; Records → Body measurements shows values with a link back to their file.

**Why a deterministic parser, not a language model, for this slice.** Its behaviour is fully testable and explainable ("read from: …"), it works on every supported iPhone, and it cannot invent values. Upgrade paths, each behind the same confirmation gate: Vision's document-structure request (iOS 26+) for tables; Apple's on-device Foundation Models for messier layouts; user-defined lab markers (name, value, unit, date) without reference ranges or flags. Any cloud option must be off by default, explicit and disclosed; none exists.

**Still never in ALBERT:** interpreting results, high/low flags, reference-range comparisons, or protocol or dose suggestions.

## 2026-11-22 — Review & confirmation screen (the gate)

**Data flow.** `ReadOutcome` (recognised lines with confidence, pages read) → `DocumentExtractor` candidates (value, unit, source text, confidence) → `ProposalRow` (the person's selection and edits, in memory only) → on "Add N Selected to My Records": `WeightEntry` + `WeightSource`, or `BodyMeasurement`, each with the attachment ID and source text. Cancel discards everything; nothing touches the store before Add.

**Gate rules.**
- Every proposal starts unselected. The primary button reads "Select values to add" and is disabled (and visibly dimmed) until something is selected, then "Add N Selected to My Records". "Nothing is saved until you tap Add." sits under it.
- Editing a value selects it (a deliberate act) and marks it "Edited"; its stored source text records what was read and that it was corrected ("… (read as 200.0 lb, corrected)").
- Each row shows "Read from: …" and a plain confidence badge: "Clear", or "Check carefully" when the recogniser's confidence for those lines is below 0.5. No percentages, which would read as precision the reader does not have.
- "Already added from this file" marks kinds already confirmed from the same attachment, so a second pass does not quietly duplicate.
- An optional note goes on the weigh-in and onto the attachment, where it applies to every value.
- "Preview original" (Quick Look on a copy) and a thumbnail sit at the top so every value can be checked against the source.

**States.** Nothing readable: "I couldn't read this clearly" with what helps (sharper, straight-on, good light) and that the file stays attached. Text but no values: says which labels were looked for and that lab values are not read yet. Mean confidence under 0.6 or any "Check carefully" row: "Parts of this were hard to read". PDFs over 4 pages: "Only the first 4 pages were read", and the header says "Read pages 1–4 of N".

**Edge cases handled.** Photos taken sideways are read with their stored orientation (previously ignored). PDFs with a text layer are read directly (confidence 1); scanned PDFs are rendered at ~2000 px per page. Partial results show only what was found. Blur and tilt: a deliberately blurred, rotated fictional scan was still read correctly and rated Clear; real glare and screen moiré are untested.

**Accessibility.** Rows are large tap targets with a selected trait and a hint when hard to read; values are separate labelled fields; at accessibility sizes the value field takes the full width; Dynamic Type throughout.

## 2026-11-22 — After "Add": permanent record and provenance

**Write.** One save writes every selected value: weight → `WeightEntry` + `WeightSource` (attachment ID, source text, and, from schema V9, the value and unit exactly as added); body fat / skeletal muscle mass → `BodyMeasurement` (attachment ID, source text). A correction made on the review screen is stored honestly: "Weight(lb) / 200.0 (read as 200.0 lb, corrected to 201.5 lb)". Backups now carry the source text and added value too, so provenance survives export and restore.

**Feedback.** The review screen turns into "Added to your history": the values, a line for any corrected value, where it lives (Progress / Records) and that the file stays attached, with **Done** and **Undo**. Undo removes exactly what that Add wrote (records, links, and the note it appended to the file), nothing else. A success haptic and a VoiceOver announcement; no pop-up alert.

**Visible, quiet provenance.**
- Progress list: a small paperclip after the weight ("From a document" to VoiceOver).
- Weigh-in detail: a "From a document" card with the file (tap to open), "Read from: …", and "Edited since added (was 200 lb)" if the weigh-in was changed later.
- Home weight card: "Weighed Jul 16 · from a document".
- The file's own screen lists everything added from it, each removable, with the same edited-since note.

**Coherence when records change.**
- Deleting a weigh-in anywhere (Progress swipe, edit sheet, detail, the file's list) removes its link, so "Already added from this file" is never stale; a second pass offers the value again.
- "Already added" counts only links whose weigh-in still exists.
- Editing a weigh-in keeps the link; the change shows as "Edited since added".
- Deleting the file keeps every value it produced; their source card says "The file it came from was deleted. The value stays in your history." The delete confirmation says so first.

**Accessibility.** At accessibility sizes the review header stacks (thumbnail above the title, nothing truncated), the primary button allows two lines, and "Nothing is saved until you tap Add" moves into the list so the bottom bar stays small.

## 2026-11-22 — Real-world captures and long PDFs

**Orientation.** Photos are read with the rotation flag the camera stored (`CGImagePropertyOrientation` from the image), so a sideways shot reads upright. Verified with a fictional JPEG stored rotated with EXIF orientation 6: all three values read.

**Two passes.** If the first reading of a photo is missing a value, has a "Check carefully" value or has low overall confidence, a second pass runs on an enhanced copy: greyscale with more contrast; brighter if dark; a light blur if screen stripes were detected (they read as noise); otherwise light sharpening. `DocumentExtractor.merge` keeps, per value, the reading with the higher confidence. The header says "read twice for clarity" when it ran.

**Capture checks** (`CaptureQuality`, pure, tested). On a ~768 px grey copy: blown-out share > 2% → Bright glare; mean brightness < 80 → Too dark; mean Laplacian < 2.2 → Out of focus (not also reported when dark); 1st–99th percentile range < 90 → Faint or washed out; mean Laplacian > 40 → Stripes from a screen. Thresholds were calibrated on fictional images (clean, blurred and tilted, dim, glare patch, stripe overlay) and only ever explain a weak reading with a tip; they never block reading or adding. Tips show when the reading is weak, or when values are missing and the photo has a known issue.

**PDF pages.** Pages are read in batches of 4 from page 1; the header says "Read pages 1–4 of N", and "Read pages 5–8" reads the next batch while keeping any selections and edits. Pages with real text are read directly; scanned pages are rendered (~2000 px) and recognised. Values come from the first page they appear on. The whole PDF always stays attached.

**Never a dead end.** Nothing readable → "I couldn't read this clearly". Text but none of the three values → "No weight or body composition found" (lab values aren't read yet). Either way the bottom button becomes "Keep the File as a Record". Partial results add "Not found in this file: …, add it by hand if it is on the document".

**Observed limits (fictional images, simulator).** A glare patch over the weight made the reader see "2000" (decimal lost); the plausibility range dropped it instead of proposing a wrong weight, so only body fat was offered and glare was named. A rotated test image's white corners counted as glare; real photos rarely have pure-white borders. Real moiré, curved paper, low light noise, and HEIC/ProRAW photos are untested until the device checklist (`release/document-reading-device-checklist.md`) is run.

## 2026-11-22 — One record: position and intelligence layer

**Position.** "ALBERT is where your real peptide history lives: one record, clean, correctable, provable and yours for years." Not a dose logger, not an advisor. Full diagnostic and roadmap: `research/elevation-2026-11-22.md`.

**Intelligence principle: a librarian, not an oracle.** On-device intelligence organises, retrieves and checks the person's own data. Every answer is a set of real records that can be opened. It never interprets values, compares with ranges, infers causes or suggests doses or protocols.

**Your Record.** `RecordBuilder` normalises doses, skips, weigh-ins, body measurements, supplement entries, check-ins and documents into `RecordItem`s (kind, time, title, detail, keywords, sources: from a document / corrected / entered later). One timeline, newest first, grouped by day, each row opening the real record. Reached from a search button on Home (beside +) and Data → Your Record.

**Retrieval is deterministic on purpose.** `RecordQuery.parse` turns plain words into visible filters: kinds ("doses", "weigh-ins", "documents"…), sources ("from documents", "corrected", "backdated"), periods ("today", "last 30 days", "July", "July 2026", "last month", "2026"), and remaining words as terms that must all match. Filler words ("when did I last use my…") are ignored. The screen shows "Read as …" chips so the person sees exactly what was searched. No model: instant, offline, testable, and it cannot invent an answer. A language model may later translate messier phrasing into the same structured query; results stay real records.

**Completeness as a fact.** `RecordGaps` lists scheduled days in the last 30 (through yesterday) with neither a dose nor a skip, from the schedule engine; planned days off, pauses and ended plans are never gaps. Shown as "N scheduled doses in the last 30 days have no record", each with "Record it" (opens the normal log sheet on that day, where Skip is also offered), or "Every scheduled dose in the last 30 days has a record." No streaks, no scores, no scolding.

## 2026-11-22 — Your Record as the centre of gravity

**Home is the front door.** A "Your record" card sits under Today (and Supplements): the latest three records of any kind with their source marks, the total, and either "Search your record" or a quiet fact ("5 earlier scheduled doses without a record", counting days 3–30 back so it never duplicates Today's own "not logged" rows). The whole card opens Your Record; the search button beside + stays. Home order is now: greeting → Today → Supplements → Your record → latest weight → insight.

**Your Record, elevated.**
- One card per month with a serif month title and count, small day labels inside, compact rows (default minimum row height removed). Rows show time, title, detail and quiet provenance glyphs (paperclip = from a document, pencil = corrected, clock = entered later), which VoiceOver reads in words. Capsule badges are gone from rows.
- Type filters under the search field: All, Doses, Body, Supplements, Check-ins, Documents. Summary counts are tappable into the same filters. Browsing shows the latest 120 records; search reaches everything.
- Plurals are correct everywhere ("1 body measurement", "2 supplement entries").

**Librarian, a little sharper (still no oracle).**
- Intents: "when did I last…", "latest", "most recent" → a "Most recent" card with the real record and "N days ago"; "first", "earliest", "when did I start" → "First on record", results oldest first; "how many", "how often" → a count headline such as "32 doses in November 2026". All three still list the matching records underneath.
- Ranking: when there are search words, records whose title contains them all come first, then partial title matches, then the rest, each by date.
- Zero results never dead-end: "Widen it" offers each filter that, if dropped, would find records ("Without Corrected: 1 record").
- Export: "Export these N records" writes a CSV of exactly the current results with the search written at the top and a line saying values are as recorded and not interpreted. This is the first, small piece of the clinician-friendly export; period compare and document filing suggestions remain next.

Extension points: `RecordIntent` (new answer types), `RecordQuery.relaxations` (smarter widening), `RecordExport` (formats), `RecordBuilder` (new record kinds join the timeline by adding one mapping).

## 2026-11-22 — The daily loop: three taps, one week, a calmer Home

Walked a full day in the simulator as a four-protocol user (weekly, 5 on / 2 off, every 3 days, a finished cycle) with supplements, a missed dose and a late entry. The biggest sources of friction and doubt, and what changed:

**Logging was a long form.** Nine tall site rows meant scrolling to choose a site, Save sat in a corner, the unit took its own row, and Skip was at the very bottom.
- The log sheet is now one screen: the entry's name and plan position at the top, amount and unit on one line, when, then every site as a two-column grid of chips with "N days ago". A single full-width button at the bottom says exactly what will be saved: "Log 2 mg now", "Log 2 mg at 8:00 AM", "Log 1 mg for Sat, Nov 21". Skip sits right under it.
- The chip this entry used last time says "· last time". That is a fact from the record; ALBERT never suggests or orders sites for the person (sites stay in their own order).
- "No site" is allowed but no longer the loudest thing on screen: selected, it shows as an outline, not a filled chip.
- A time on an earlier day says, before saving, "Saved for …, marked as entered later." Times after now cannot be picked for a new entry.
- Result: Log → site → Log. Three taps from Home to a saved, receipted dose.

**Overlapping schedules were arithmetic.** Home listed today, then a "Day off" row, then "Next in 2 days". Nothing showed the stack across days.
- New "This week" grid inside the Today card: one row per active entry, seven days with today in the middle. Marks: filled check = logged, amber ring = due, outline = scheduled, moon = planned day off, dashed amber = no record, dash = skipped, faint dot = nothing scheduled. Shape carries meaning as well as colour. Only marks that appear are in the legend. Each row opens the entry.
- "Rest" now means a planned break only (the off block of an on/off cycle, or a pause). The six days between weekly doses are not rest days, they are just not dose days; calling them "day off" was noise. Engine: `StackWeek` / `WeekCell` in AlbertCore, 5 tests.
- The separate Day off rows on Home are gone (the grid and the "1 day off" summary say it). "Next …" only appears when nothing is left today and the next dose is beyond the grid.

**Home had committee parts.**
- Weight card: from eight elements (two change lines, sparkline caption, "How is this calculated?", Log weight, Trends link) to three: the number, one change line, the sparkline. The whole card opens Progress; "How is this calculated?" moved to the Progress summary, next to the numbers it explains. Log weight stays in +.
- Supplements: "0 of 6 scheduled items logged" opened every morning with a zero score. Now "6 for today", "2 of 6 logged", "All 6 logged".
- At accessibility sizes: record rows put the time under the title (no more "Magne-sium"), the week grid stacks with day labels above the marks, and status words stay on one line.

Kept deliberately: the Doses tab's own Next up card (its only Log path), the Your Record card, the greeting. Not verified on a device yet: the three-tap flow one-handed, and the week grid with eight or more active entries.

## 2026-11-22 — Priority peptide reminders: final rules and privacy defaults

**Priority.** Any entry with an active schedule can be starred from its own screen (toolbar star). Exactly one at a time: starring another moves it, tapping the star again clears it. Deleting the entry clears it. The star and the reminder switches are separate values (`ReminderPrefs.priorityID` vs `chosen`): starring never switches anything off, switching an entry off never moves the star.

**Modes** (Data › Reminders, right under Profile): Priority peptide only · All active entries · Choose individually. Each entry row shows the actual next reminder ("Next: Tue, Nov 24 at 9:00 AM", "· default time" when the entry has no usual time of its own), or why there is none (paused, nothing in the window). The plan editor's old "Remind me" switch is now "Usual time": the plan stores a time; whether it reminds is a reminder setting. Existing installs migrate exactly: mode Choose individually, with every entry that had a reminder time switched on, so nothing changes until the person changes it.

**What is scheduled.** Only from the saved plan, through the existing engine: weekly, selected weekdays, every N days, on/off blocks. Planned off days, pauses and days after an inclusive end date never remind. A logged or skipped occurrence never reminds. Entries without a usual time use one default time (9:00, editable).

**Queue.** Identifiers are per occurrence plus fire time plus a wording/delivery variant, so reconciling any number of times never duplicates, and changing wording or Time Sensitive replaces every queued reminder. Horizon 60 days, at most 48 pending (iOS keeps 64; the rest is room for snoozes and the test). Reconciled on launch and every return to the foreground, after any plan revision, log, skip, Undo, deletion, settings change, name change, and time zone change. Delivered alerts for occurrences that are now logged or skipped are removed from Notification Centre. If ALBERT is not opened for longer than the queued window (about 5–8 weeks for a multi-entry stack), reminders stop rather than guess; this is stated under the test button with the queued count and end date.

**Permission.** Asked only when the person turns reminders on (or taps Allow notifications), after ALBERT's own one-screen explanation. Denied: "Turned off in iOS Settings", an Open iOS Settings button, and the schedule still shown everywhere. A Send test reminder button reports Sent, Not allowed, or the error.

**Privacy defaults.** Lock screen preview defaults to Private: title "ALBERT reminder", body "An entry in your plan is scheduled. Open ALBERT to review it." The other choice, Show peptide name: "<Name> is scheduled" / "Your plan has an entry scheduled for today. Tap to review and log." The exact words are drawn in settings. Hidden-preview placeholder is "ALBERT reminder". Delivery defaults to normal; Time Sensitive is an explicit opt-in (entitlement added), and Focus decides either way.

**Tapping a reminder** opens Home and resolves the occurrence as it is now: still open → the log sheet for that entry and day ("Scheduled Sun, Nov 22 · Today"), amount, time and site reviewable before saving; already logged → the saved values and Review or edit; skipped, no longer scheduled (plan changed) or entry deleted → said plainly, nothing to do. "Remind me in 15 minutes" re-sends the same occurrence and is dropped as soon as that occurrence is logged or skipped.

Engine: `ReminderPrefs`, `ReminderPolicy`, `ReminderPreview`, `ReminderTarget`, `ReminderLanding`, snoozes in `ReminderQueue` (AlbertCore, 14 tests). Device steps: `release/reminder-device-checklist.md`.

## 2026-11-22 — The first 60 seconds: first-run principles

Audit of the old path (fresh install): Home showed an empty Today plus a "Log your first weigh-in" card; the add form led with a Blend section, hid the mid-cycle start in a pop-up date picker above a footer, made the end date a separate toggle, gave no feedback on what the plan meant, saved one entry per sheet, and, worst, a plan entered mid-cycle immediately showed "2 not logged" for days before ALBERT was installed.

**Principles**
1. One job on first open: add what you're running now. Nothing else competes (weight waits until there is a plan; no questionnaire, no food, water, steps or mood setup).
2. A real stack is the normal case: "Add and start another" keeps the sheet open with a fresh form and an "Added: …" line; Done asks before dropping a half-typed entry.
3. Mid-cycle is first-class: "When it started" is Today · Earlier · Later; Earlier opens an inline calendar (no pop-up), defaulting to a week ago.
4. Show understanding before saving: a live line above the Add button reads the plan back for today ("Due today · Week 2 of 8 · day 3 of 5 on", "Day off today · back Tue, Nov 24", "Next dose Tue, Nov 24", "Starts …"). Engine: `PlanToday` (AlbertCore).
5. Cycles in the words people use: Length is Ongoing · For a number of weeks · Until a date; weeks show the computed last day.
6. Never invent history: scheduled days before an entry was added to ALBERT (its first plan revision) are never "not logged", never gaps on Home or in Your Record, never dashed in the week grid. Only days after tracking began can be gaps. Engine: `trackedFrom` on `Upcoming.unanswered`, `RecordGaps.unrecorded` and `StackWeek.cells`.
7. Advanced last and closed: blend components sit behind "This is a blend" at the bottom; pause and time zone appear only when editing.
8. Typing never fights the form: Return moves name → amount, a slim Next / Done bar replaces the add bar while typing (the system keyboard toolbar was dropped: it intercepted taps on the form in testing), and the whole amount row focuses the field.

**Measured** in the simulator from a fresh install: two entries (a weekly one started three weeks ago and a 5 on / 2 off, 8-week cycle started nine days ago) set up and on a calm Today ("2 due", no false gaps, the week grid showing both) in 62 seconds, including tool latency. Not measured: a real person's thumbs, VoiceOver through the flow.

## 2026-11-22 — Daily loop, second pass: one vocabulary, one row per peptide

Walked three fictional days in the simulator: two due together with one entry on a planned day off (twoDue), a missed dose the day before (missed), and a busy day with two already logged (busy), then logged the rest and corrected from the receipt.

**Principles added**
1. **One status vocabulary.** The Today line says what is handled, then what is left: "2 due" until something is handled, then "1 logged · 1 to go", then "3 logged". "Still scheduled" is gone; there is never a score.
2. **One row per peptide.** Several unlogged days for the same entry collapse into its most recent one, with "1 earlier day not logged too" underneath. A missed stretch never becomes a stack of orange rows.
3. **Every due row says where it is in its plan** ("Every 3 days · Week 2"), not just the big first card, so overlapping schedules read the same way.
4. **Logged rows show the time, not a running clock.** "Logged · 11:34 AM"; the "just now" was redundant with the receipt and wrapped to two lines.
5. **Site history names its source.** Each site chip carries a dot in the colour of the entry that used it last (the same colour as its week-grid row), and VoiceOver reads the name. "Yesterday" alone was a fact you had to trust; now you can see whose yesterday.
6. **A full stack never buries the week.** Logged entries stay open for one or two; from three they fold into "Done for today · 3" with Show. The person's own choice wins for the session.

Unchanged on purpose: ALBERT still never picks or orders sites; the common path is still Log → site → Log with the receipt and Undo; corrections stay one tap away from any logged row.

## 2026-11-22 — TestFlight: learn before building

Full audit, observation checklist, test group and criteria: `release/testflight-prep.md`.

**Decisions**
1. **The core loop ships to testers as it is.** No feature work before the first external wave. Fix only blockers (icon, signing, privacy policy URL, reminder delivery on a real phone, a tested upgrade path between builds) and confusion that would pollute what testers tell us (four nouns for one thing on first run).
2. **The founder goes first, on internal TestFlight,** for at least three real dose days. That also clears the real-device reminder checklist without needing a cable.
3. **Six external testers, chosen, not recruited:** three multi-protocol users, one meticulous spreadsheet keeper, one single-weekly user, one large-text or less app-comfortable user. Invited the same day.
4. **Testers may use their real stack.** It never leaves their phone. Screen recordings are asked for, never assumed, and they may rename entries for the session.
5. **Observation is by watching and asking,** recorded as counts with the person's own words. The app gains no telemetry for this (see the Founder Pulse doc, section 2.5).
6. **Stop-the-test conditions:** any lost or altered record, a wrong "due today", a false "missed", a crash while logging, or a reminder on a day off. Any one of these pauses invites until it is fixed.
7. **Every build is installed over the previous one with real-shaped data before upload.** Schema migrations are now a promise to people, not a convenience.

Fixed in this pass: a crash when a document date or a "last N days" search contained non-Latin digits; the export-compliance prompt; tester and reviewer documents that described screens and alert wording the app no longer has.

**Added the same day: one noun for one thing.** A peptide is a *peptide* everywhere a person adds, edits, stars, deletes or is reminded about one; the set is the *stack* ("My stack"); the Doses tab is titled "Doses", as the tab bar says. *Entry* means only a logged record. Kept on purpose: the private lock-screen wording ("An entry in your plan is scheduled"), which must not say what kind of thing it is, and the CSV column "Entry", so people's spreadsheets keep working.

## 2026-11-22 — Next milestone: ten people, four weeks, measured by their own schedules

Full reasoning, the twelve questions, tasks and criteria: `release/pilot/decision-memo.md`. Plan: `release/pilot/four-week-plan.md`. Tester materials: `release/pilot/tester-kit.md`.

**Decisions**
1. **Feature freeze until day 28 of the pilot.** Only stop-the-test fixes, setup blockers hit by two or more testers, and crashes.
2. **Engagement is counted against each person's schedule, never calendar days.** A weekly plan has four chances in four weeks; planned days off, pauses and days before an entry was added are never chances. Built as `Opportunities.tally` (AlbertCore) and shown in Your Record as "By schedule, last 4 weeks": counts only, no percentage, no score, on the person's screen only. Past days are judged by the plan revision in force that day.
3. **Learning stays consent-based.** Testers read their counts aloud or send what they choose. A "Share a pilot summary" button is proposed, not built; it needs its own entry here and a privacy inventory update first.
4. **Focus:** people managing two or more injectable schedules, with the weekly prescribed user who has added one more as the bridge. Copy stays compound-neutral.
5. **Willingness to pay is tested with a refundable commitment, not a survey alone.** Prices, conversion and market size stay hypotheses until then.
6. **A placeholder icon** (serif "A" on spruce) unblocks upload; replace before the store.

## 2026-11-22 — Pilot readiness: one history, four facts, step-ups, free first

1. **Every past-day judgement uses the plan in force that day.** This covers the 4-week tally, the "without a record" line, Home's card, Today's not-logged rows, the week grid, the log sheet header and reminder landings. They all go through `PlanHistory` (built on `PlanTimeline`). Both Your Record summaries now cover the same 4 weeks with the same definition, and are tested to agree.
2. **Four facts are never merged:** which scheduled dose a log answers, when it happened, when it was entered, and whether it was corrected. "Written down later" still counts as logged.
3. **A late or early dose started from its scheduled dose answers that dose,** unless another scheduled day lies between. This closes a real gap: Sunday's weekly dose taken Monday used to leave Sunday "without a record".
4. **The usual amount is part of each plan revision.** A step-up is an edit; past logs keep their amounts and a past dose opens at the amount planned that day. A pre-written step-up ladder waits for pilot evidence (2 or more testers).
5. **A change applies from the day it is saved.** ALBERT can't tell a fix from a change; the footer says so, and the pilot asks.
6. **Free first.** No money is collected in the pilot. Pricing is neutral interview questions only; a refundable offer is drafted for the founder's decision and not shown without his approval.
7. **Distribution needs the paid Developer Program.** A free Personal Team build reaches only a cabled phone and expires in 7 days. The steps are in `release/distribution.md`.

Definitions: `release/pilot/measurement.md`.

## 2026-11-22 — Category: the personal dose record

The full reasoning and language rules are in `docs/category.md`.

1. **ALBERT's category is a personal dose record, not a tracker and not a clinical tool.** A history is kept for years only if it can show it is still true.
2. **Nothing leaves the record without a trace.** Removing a dose keeps it as it was, notes it in Record activity, and lets it be put back. Only *Erase permanently*, *Delete peptide* and *Erase all data* destroy anything, and each asks first. Undo straight after a save is still a true undo.
3. **The record shows its own history** from timestamps written at the time, and says what has changed since the last backup.
4. **Facts, not verdicts.** "What your record shows" states only what the person could count by hand from their own entries, with enough entries to be worth stating. It has no norms, grades or suggestions. Greeting lines that pass a verdict on the record no longer rotate.
5. **This lands before the pilot starts,** so the freeze rule is untouched. Removed supplement entries and weigh-ins, the visit-summary PDF, and a pre-written step-up ladder are next, in that order of priority after pilot evidence.

## 2026-11-22 — Home: the first three seconds

Home answers one question at first glance: **where do I stand today?** Your Record answers the rest. Screens: `design/screens/144`–`150`.

**Principles**
1. **One sentence is the headline:** "One due today.", "Two left today.", "All done for today.", "Nothing due today." It is computed by `TodayStatus.headline` and covered by tests. The facts sit under it in one quiet line, including when the next dose is once today is closed.
2. **One filled thing on the screen, and only for today's due dose.** It runs full width with no rail beside it. Every other row is quiet.
3. **Earlier days never set today's tone.** An unlogged earlier day appears as a fact ("1 earlier day not logged"), as a quiet row with a secondary Log button, and with the week grid's dashed "No record" mark. It never gets the filled card, orange text or a question mark. Days before an entry was added still never count.
4. **The greeting steps back once there is a plan.** It becomes one small serif line. On first run it still leads, beside one job: "Add what you're running now". At accessibility sizes it gives way so the next action stays on the first screen.
5. **No celebration and no grading.** "All done for today" is the headline, and the list under it is just "Logged today", with no seal and no score.
6. **Everything on Home must answer a today question or be the door to the record.**
   - Kept: today's status, the next action, the week for every peptide (multi-protocol clarity), supplements for today, and the Your record card.
   - Cut from Home: the weight card, the first weigh-in prompt and the Apple Health insight card. None answers "what do I need right now". Weight and Health live on Progress, the + menu still logs weight, and the latest weigh-in appears in the Your record card. The Data › "Home insight" setting is gone with them.
   - Also cut: the Today card's own summary line (now the headline), the in-card "Nothing due today" label (repeated the headline), and the "Next" row (now in the line under the headline).
7. **Large text:** the date line, headline and detail stop growing at fixed points. The week legend falls back to one item per line, which also fixes Home widening past the screen edges at the largest size.

**No new features, data types or primary actions.** The two header buttons, the one filled action and the tab bar are unchanged.

## 2026-11-22 — Micro-interactions: certainty, not delight

The reasoning, sources and full ranked list are in `docs/interaction-principles.md`.

1. **Undo over confirm.** Removing a dose happens at once. The receipt says "Removed from your record" and offers **Put back**. Confirmation dialogs stay only for what can't be reversed: Erase permanently, Delete peptide and Erase all data. Weigh-ins (from Progress and the weigh-in screen) and supplement entries (on Home and in their history) work the same way. A weigh-in comes back with its photo, and a supplement entry comes back in its scheduled slot. Where a screen has no receipt banner, a weigh-in opened elsewhere still asks first. One gap remains: the swipe in a document's "Added from this file" list removes with a trace but shows no receipt, so the weigh-in is only visible in Removed entries.
2. **No visible timers.** The draining bar under Undo, and its Reduce Motion text "Undo available for N seconds", are gone. The receipt still leaves after 10 s (20 s at large text, never while VoiceOver runs). Every change can still be reversed later from the entry or Removed entries.
3. **Haptics carry meaning:** success when something is saved, a light tap for a reversal (Undo, removal, put back), and a warning only for a real problem.
4. **Every card that is a button answers the finger within 0.12 s** (the `Pressable` style). It dims, and with motion allowed it settles 1.5% smaller. With Reduce Motion it only dims.
5. **Rejected outright:** streaks, scores, variable rewards, celebration, countdowns, social proof, re-engagement nags and "missed" alarms.

## 2026-11-23 — Lab values: read, confirmed, never judged

The full assessment, design, limits and next steps are in `docs/lab-values.md`.

1. **Lab values join the record only through the confirmation gate.** "Find values in this file" now also proposes 34 common tests, each with the exact printed line. Nothing is ticked, units are never guessed, and nothing is saved until Add.
2. **No ranges, no flags, no verdicts.** The catalog holds names and units only, and a test fails if that changes. A reported limit (`<0.1`) stays a limit.
3. **Deterministic reading, not a language model,** so every value traces to one line and every rule is tested. A model may later *propose* tests outside the catalog, behind the same gate. It won't answer questions.
4. **Questions are answered only from confirmed values.** With none, ALBERT says so and links the files nothing has been added from.
5. **A comparison is arithmetic:** first and last value in the period, and a difference only in one unit with no limits involved. Never "improved" or "worse".
6. **No derived metrics the person didn't ask to store.** BMI is not calculated.
7. **Lab values are kept with a trace** like everything else: Removed entries, Record activity, Put back, backups. Schema V12 adds one table.
8. **Search learned three shapes** that serve the whole record, not just labs: month ranges ("between July and October"), the newest N ("last three weigh-ins"), and compare.

## 2026-11-23 — The librarian: on-device first, the gate stays sacred

The gap assessment, architecture and phases are in `docs/librarian.md`.

1. **Four layers, one door.** Capture, propose, confirm, record, ask. Only the person's tick (or their own typing) writes a value. No background extraction, and no auto-add at any confidence.
2. **Answers are computed, never generated.** A question becomes a visible query (the "Read as" chips), and the answer is records, counts or first-and-last arithmetic. A language model may help *read the question*, never write the answer.
3. **On-device models may propose, behind a verbatim guard.** A model's proposal is dropped unless its number and test name appear in one source line, and it is shown with that line. The deterministic catalog reader is the floor on every phone.
4. **External help, if ever, plugs in only at the propose step,** per document and by explicit choice. The record, search and backups never need a network.
5. **The record holds readings, not just labs.** One typed table holds lab tests, extra body-composition values and vitals, each with its source. Hand entry is a first-class source ("Entered by hand").
6. **Sheets name their one action:** "Log it" for a new dose-side entry (supplement, weigh-in, check-in, reading), "Attach" for a file, "Add" for a new item, and "Save" when editing. It is always the filled button.

## 2026-11-23 — Confirmed metrics and query behavior: the foundation contract

This is what later conversational features (the 2027 Personal Intelligence Layer) build on without rework. Background: `docs/librarian.md`, `docs/lab-values.md`.

**Confirmed metrics**
1. **A value is in the record only after a person's tick or their own typing.** Each value has a test or measure ID, the number, the limit sign, the unit, the event time (collected or measured), the time it was recorded, and its source: a file and its exact printed line, or "entered by hand". The lab or scan name is kept when printed.
2. **Every value shows where it came from wherever it appears:**
   - in its row ("31 pg/mL · Sample July labs");
   - in its detail (file, printed line, time added);
   - in exports and backups.
   A deleted file leaves its values, marked "file deleted".
3. **Every value can be compared:** each one carries a `RecordMeasure` (key, name, value, unit, limit). Comparing is first and last per measure in the period, plus a difference only in one unit with no limits. It is never called better, worse, high, low or normal.
4. **Nothing leaves without a trace.** Removing a value keeps it in Removed entries and Record activity, and it can be put back.

**Query behavior**
1. **A question becomes a visible query, and the answer is computed from records.** The "Read as" chips show every filter. A future language model may only produce this same query.
2. **Subjects joined by "and" / "or" / "vs" mean any of them,** and each subject keeps its own kind: "retatrutide doses and testosterone".
3. **Periods:**
   - months, years, "last N days";
   - ranges ("between July and October");
   - "since …" ("since the March DXA": the occasion word dates it and does not filter);
   - periods measured from the record ("in the 30 days after I started X": from X's first dose or entry).
4. **Intents:**
   - list (newest first);
   - latest / first: one record and how long ago;
   - count;
   - newest N;
   - compare;
   - summary: counts by kind and name.
   No other intent produces sentences.
5. **Honest emptiness.** When nothing confirmed answers a question about a value, ALBERT says "Not confirmed in your record yet". It lists files that could hold it, and one tap opens the review where nothing is added until ticked. An anchor that isn't in the record says so ("No “tirzepatide” on record"). Zero results offer one-tap ways to widen the search.
6. **Out of scope by rule:** general health questions, advice, and anything about what a value means. The record is the only source.

## 2026-11-23 — Home, second pass: one filled thing, rows that line up

A second look at Home with fuller data: several protocols, lab values and hand-entered readings. Screens: `design/screens/161`–`164`. No features were added.

1. **One filled thing, strictly.** On a day with two doses due, the second dose had its own filled Log button and a filled marker, so the eye had two places to land. Now every dose after the focal card has a quiet Log button and an outlined marker, matching the week grid's "Due" mark.
2. **The week grid reads as a table.** Each protocol name sits on one line: it shrinks slightly, then truncates, and the full name is one tap away. Rows line up across peptides instead of wrapping unevenly. At accessibility sizes names may still take two lines.
3. **A blood pressure is one reading.** On Home's record card, systolic, diastolic and pulse taken together read as "128/82 mmHg · pulse 64 bpm · entered by hand". Each number is still its own record for search and comparison.
4. **The door to the record never moves.** The card always ends with "Search your record ›". Earlier unlogged days sit above it as a quiet caption, never as the card's last word. The card answers a press like every other tappable surface.
5. **No false precision.** Documents and lab values show a day, not "12:00 PM".

## 2026-11-23 — Personal Intelligence Layer guardrails adopted

The full text, the enforcement table and the open greeting question are in `docs/pil-guardrails.md`.

1. **Librarian, never oracle or doctor.** Allowed: retrieve, compare, organise and summarise confirmed data, show provenance, and offer to extract from attached files. Forbidden: verdicts on values, protocol or medical advice, general health answers, automatic writes, and clinical tone.
2. **On-device by default, the gate mandatory, every number traceable, fail closed.**
3. **Judgment questions fail closed.** "Is my testosterone normal?", "should I raise my dose?" and "what does my estradiol mean?" are recognised. The judgment words are dropped, the screen says "ALBERT doesn't say whether a value is normal, high or low, or what to do about it", and what the record holds for the subject is shown.
4. **Every number in an answer opens its source.** Compared values now link to their record, like answers and rows already did.
5. **The rules are tests.** The catalog holds no ranges, comparisons speak only arithmetic, judgment questions are flagged, and a scan of every string in the app fails the build's tests on verdict, advice or cheerleading phrases.
6. **Before any new intelligence feature:** check it against the lists, confirm it runs on confirmed data only, and record the decision here.
7. **The Home greeting no longer judges the record (the founder's decision, same day).**
   - Removed the verdict lines ("Progress looks good on you", "Consistency looks good", "Right on time", "Steady as always", "Keep stacking wins") and the streak line.
   - The coaching styles stay as a chosen personality.
   - A removed choice falls back to "Hey, {name}.", and a test keeps any verdict or streak wording out.
   - This supersedes the 22 November choice to keep verdict lines selectable.

## 2026-11-23 — Weight on Home: a quiet readout under Today

The founder compared ALBERT's Home with a weight app that puts current weight at the top. Screens: `design/screens/166`–`168`. This reverses the 22 November cut of the Home weight card, in a different form.

**Directions considered**
- **A. A line under the headline** ("199.2 lb · ↗ 0.8 since Sat"). The lightest option, but it mixes weight into the answer to "what's due today?" and blurs the first three seconds.
- **B. A slim readout card directly under Today** (chosen). One row: weight on the left; the change since the previous weigh-in and the distance to a goal on the right. Protocols keep the top of the screen, and weight is the first supporting fact below them.
- **C. A hero number at the top**, like weight-loss apps. Rejected: it puts weight above what's due and makes Home a weight app.

**Principles**
1. **Below Today, never above it.** The card is a readout, not a headline: its number is smaller than the headline and the focal dose's name.
2. **Facts only.** It shows:
   - the latest weigh-in, as recorded, and its day ("today", "Sun", "Nov 2"), so an old weigh-in is never passed off as current;
   - the change since the *previous* weigh-in, one decimal, with a neutral ↘ / ↗ / = in grey;
   - "First weigh-in" when there is only one;
   - a previous weigh-in in another unit, converted.
   There is no green or red, no "great", no "behind", and no chart.
3. **A goal is optional and only a distance:** "14.2 lb from goal" in either direction, and "At your goal" when there. It is set from Data › Weight or the card's menu, and kept on this iPhone. Nothing compares pace or predicts a date.
4. **Optional and remembered.** It is on by default and appears only after the first weigh-in. Before that, Home has no prompt and no empty card. It can be hidden from the card's long-press menu (not styled as destructive) or with Data › Weight › "Weight on Home". Hidden, it leaves no gap or hint, and weight stays complete in Progress and Your Record.
5. **One tap to the detail.** Tapping opens Progress; the menu also has "Log weight". Only weigh-ins the person recorded count. Apple Health readings stay on Progress, apart.
6. **The edge cases are tests** (`WeightGlanceTests`): none, one, the same within 0.05, very large and very small changes, mixed units, and a goal above, below or reached.

## 2026-11-23 — Body on Home: weight, muscle and body fat, each optional

At the founder's request, the weight readout became a body readout. Screens: `design/screens/169`–`172`.

1. **Up to three numbers, each switched on or off on its own:** weight, skeletal muscle mass and body fat %.
   - Each appears once it has an entry. Weight comes from weigh-ins. Muscle and body fat come from a confirmed scan or from **Add a reading**, which now offers both by hand.
   - The switches live in the card's long-press menu ("Show on Home") and in Data › Body on Home, and are remembered.
   - With all three off, Home has no trace of them, and they stay complete in Progress and Your Record.
2. **One number keeps the full readout:** the day it was measured, the change since the previous entry, and the distance to goal. **Two or three become calm columns.** Each column shows its number, a neutral change (↘ / ↗ / = in grey, or "First") and its goal distance. One quiet line underneath says when each was measured ("Weight yesterday · Muscle, body fat today"), so an old scan never passes as current. At accessibility sizes the columns stack as full readouts.
3. **Goals for all three, each optional and only ever a distance:** "4.5 lb from goal" in either direction, or "At your goal". They are set in one Goals sheet, from the card or Data, and kept on this iPhone. There is no "to lose" or "to build", no pace and no predicted date.
4. **Still below Today, never above it.** The column numbers are smaller than the single readout's, which is smaller than the headline.
5. **Tests** (`WeightGlanceTests`, `BodyGlanceTests`) cover muscle and body fat with the same rules as weight: none, first, same, large and small changes, units, and goals in either direction.

## 2026-11-23 — "What's my current testosterone level?": asked the way people speak

The founder asked this on a phone and got nothing, although matching values were confirmed. ALBERT had read "current" as a word that had to appear in a record. Screen: `design/screens/173`.

1. **Words for "now" mean the most recent:** "current", "currently", "right now", "these days", "latest", "most recent", "my last …" and "the last …". "My last week" and "my last 3 weigh-ins" still mean a period and a count.
2. **A most-recent answer gives the latest of each thing asked about.** "Testosterone" answers total *and* free, each with its own date, source and how long ago. It never mixes values from different tests or dates into one.
3. **Spoken and dictated questions are first-class:** full sentences, "what is", curly apostrophes, capitals, "please" and "can you show me" are all covered by `SpokenQuestionTests`. The search prompt shows a spoken example, and the keyboard's microphone fills the same field.
4. **Read aloud.** A most-recent answer can be read by the iPhone's own voice, on the device. It says exactly what the screen shows, with units in words ("nanograms per deciliter"), the date and the source, and nothing else. A wake word ("Hey Albert") is still out of scope. It would only need to fill this same field, so nothing blocks it.
5. **Unchanged:** values reach the record only through the confirmation gate, and a question about a value that isn't confirmed yet shows "Not confirmed in your record yet", with one tap into the file's review.
6. **"What's my current weight trends?"** (same day). Trend words ("trend", "trends", "trending", "over time", "progress") ask for a comparison: the first and last value, with the difference and the count, over the period asked about, or the whole record if none is given. "Current" adds nothing to a trend and is dropped.
7. **A word no record contains can't empty an answer.** When nothing matches, words that appear in no record at all are set aside and shown as an "Ignored “…”" chip, so the person sees exactly what was skipped. This never widens a question to "everything", and words that appear somewhere are never set aside (`TrendQuestionTests`). Screen: `design/screens/174`.

## 2026-11-23 — Voice: the best voice, a calm pace, push-to-talk and "Ask ALBERT"

The founder found the read-aloud voice robotic: it was the basic "compact" voice. Screens: `design/screens/175`–`176`.

1. **The best voice on the iPhone, automatically:** Premium, then Enhanced, then Default, in the person's own region first. There are no novelty voices.
   - **Data › Voice** lists every installed English voice by quality, each with a sample (fictional numbers), and remembers the choice.
   - It offers Apple's **Personal Voice** (the person's own voice, iOS 17+) after iOS asks permission.
   - It explains where to download free Premium voices.
   - A chosen voice that is later deleted falls back to the best one.
2. **A calm delivery.**
   - The "Calm" pace (the default) is slightly slower and lower than default; "Natural" is iOS's own pace.
   - An answer is spoken as separate sentences with a short pause between value and date, and a longer one between records.
   - We chose sentence-by-sentence utterances over SSML, because every voice honours them, including Personal Voice.
3. **Spoken phrasing** (`SpokenAnswer`, tested). For example: "Your most recent total testosterone is 640 nanograms per deciliter. Collected on October 20, 2026, from Sample October labs."
   - Units and limits are words ("less than 0.1").
   - Abbreviations are spelled the way people say them ("P S A", "T S H").
   - Hand entries say "entered by hand".
   - Only the facts on screen are spoken. A test fails on any cheering, judging or advising word.
4. **Push-to-talk.** The mic in Your Record listens with on-device recognition only (`requiresOnDeviceRecognition`), fills the same search field, and stops after a short silence or Done.
   - If on-device recognition isn't available for the language, it says so and never sends audio anywhere.
   - If permission is off, it explains and offers Settings.
   - The listening bar's animation respects Reduce Motion.
5. **"Ask ALBERT" (Siri and Shortcuts).** It asks for the question, opens Your Record on the answer, and reads it aloud: the same search, the same chips, the same sources. The query itself runs inside ALBERT.
   - A wake word ("Hey Albert") is not built. iOS doesn't let third-party apps run their own always-on wake word, so "Hey Siri, ask ALBERT…" is the hands-free path. A future in-app wake word would only need to fill the same field.
6. **Later, on Apple Intelligence iPhones:** newer on-device neural voices will appear in the same picker with no change. An on-device model could understand freer questions, but only by producing the same visible query, per `docs/pil-guardrails.md`.
7. **Checked:**
   - In the simulator: the Siri path (via the debug `-albertAsk` argument), automatic read-aloud, and the voice picker, which only has Default voices there.
   - **Not yet checked on the iPhone 14 Pro Max:** how Premium voices sound, push-to-talk with a real microphone, and the Siri phrase.

## 2026-11-23 — Reading real documents: wrapped lab rows, angled photos, a faster review

The brief was to make real lab PDFs and body-scan photos read reliably on an iPhone 14 Pro Max. It was checked against `docs/pil-guardrails.md`: reading and confirming only, nothing interpreted, on-device. Screens: `design/screens/177`–`180` (fictional data).

1. **What a real report showed.** A real lab PDF (read locally, never committed) came from a clinical-network printout that wraps long test names inside their cell. The text layer returns "WHITE BLOOD CELL / COUNT / 4.8 3.8-10.8 Thousand / /uL". Blood counts were missed, and units cut across lines came back blank. After this pass, every catalog test on that report was read with its unit and the collection date. The fixture `LabWrappedCellTests` reproduces the layout with invented values.
2. **`LabRows.reassemble`** rejoins those rows before values are looked for.
   - A line counts as a piece of a name only when it is in capitals, has no digits and no colon, and is short.
   - Pieces before a value are joined to it, plus one piece after it ("COUNT", "(BUN)").
   - A piece that is itself a test name always starts its own row.
   - A complete row between a name and its value doesn't break the join.
   - "/uL" finishes a unit cut off at the end of a recent row.
   - Section headings lose their "Collected: …" stamp.
   - Ordinary mixed-case text is never merged.
   - Dates and the lab's name are still read from the text as it was.
3. **Units.** "Thousand", "Million" and "mL/min" alone are read as their full units. "Ib"/"Ibs" (a photo reading of "lb") counts as pounds; a fictional angled-scan test showed lean and fat mass losing their units without this.
4. **Photos at an angle.** When the page is found inside the photo, it is cut out, squared up and read a second time. Vision's document segmentation finds it, with the largest clear rectangle as a fallback. The two readings merge, and the clearer value wins.
   - A fictional scan photographed at an angle on a dark table went from 8 to 9 values.
   - A weak reading of a well-framed photo still gets the contrast-only second pass.
   - Lab values marked "Check carefully" now also trigger it.
5. **Scan a printout.** "+ → Scan a printout" opens the system document camera, which finds the page edges and evens out the light. The pages are kept as one PDF on the iPhone. Camera permission is asked only then.
6. **Open in / Share → ALBERT.** PDFs and images can be opened from Files, Mail or a lab portal. They go to "Attach", then straight to "Review values". ALBERT is registered as an alternate viewer only and never takes over PDFs.
7. **Review screen.**
   - A summary at the top: "Found N values · lab · collected …", and how many to check carefully.
   - One button to **tick all clear values**. It is still the person's tap, never automatic, and never ticks a "Check carefully" value.
   - The value is bold inside its "Read from" line.
   - "Not found on the pages read: …" names key tests (testosterone total and free, estradiol, SHBG, glucose, A1c, lipids) missing from a lab report, so a miss is visible rather than silent. It says nothing about whether they *should* be there. Scans never get it.
   - **How ALBERT read this** shows the pages, text-layer vs recognised, the second reading, photo issues and a "% sure" for each value. A real document can be checked on the phone without a debug build.
8. **Out of scope:** new markers (the rest of a metabolic panel stays in the document), conversation, sharing.
9. **Checked:**
   - 341 engine tests (8 new, all fictional).
   - A real lab PDF, read locally.
   - The fictional wrapped report and the angled scan in the simulator, through "Open in ALBERT" (debug `-albertOpen`).
   - **Not yet checked on the iPhone:** the document camera (the simulator has none), the share sheet from Files, and a real InBody photo. Checklist section H covers all three.

## 2026-11-24 — Colour: refined, not replaced

an AI research assistant researched competitor apps and design writing and recommended keeping the identity: warm paper canvas, spruce green for action only, amber for "due" (never red), serif display numbers. Before building, I checked its proposed values for contrast and colour-blindness (WCAG 2 contrast; Machado 2009 simulation, ΔE in CIELAB). Screens: `design/screens/181`–`184` (fictional data).

1. **Kept as is:** canvas, card, well, hairline, accent, onAccent, dueFill, and the dark "due". Every text and mark pairing meets AA in both modes. Light accent on card is 6.4:1 and onAccent on accent 6.4:1; dark accent on canvas is 10.2:1.
2. **New text tokens `primaryText` / `secondaryText`** (#1A1C1B / #F2F0EA, #5C635E / #A8B0AA), applied app-wide as the hierarchical foreground style. This fixes a real problem: the system's grey secondary text measured only **3.3:1** on the warm canvas, below AA. It is now 5.5:1 (light) and 8.5:1 (dark). Explicit `Color.primary/secondary` uses were switched to the tokens.
3. **Light "due" is a shade darker,** #A85A14 → #985010. an AI research assistant's value was 4.34:1 on its own fill, just under AA; the new one is 5.2:1. Dark is unchanged (6.9:1).
4. **Per-entry colours: an AI research assistant's set was not adopted.** Under simulation, its violet and indigo became near-identical for protanopia and deuteranopia (ΔE 3.5–4.8), and teal and emerald for tritanopia (2.9). In dark mode its blue and violet were indistinguishable for deuteranopia (ΔE 0.3). It also put an amber next to the "due" amber, teal and emerald next to the accent green, and a red that reads as a warning.
   - The chosen set:

     | Slot | Light | Dark |
     |---|---|---|
     | Blue | #264FDC | #89A0EE |
     | Clay | #7E5E41 | #D5AC89 |
     | Olive | #88932A | #C0D885 |
     | Plum | #A144A7 | #BC65BB |
     | Pink | #D45EA1 | #E475B1 |
     | Sky | #398DD8 | #7DBFEB |
     | Indigo | #302696 | #927CF4 |
     | Slate | #425B6E | #A8D8E6 |

   - It was tuned so that every pair stays apart under all three simulations and none sits near the accent or "due". The minimum ΔE across all simulations is 17 (light) and 14 (dark). Marks are at least 3:1 (light) and 4.5:1 (dark) on canvas and card.
   - There is no red, so no entry looks like a warning.
   - Each slot keeps the hue family of the system colour it replaced (orange → clay, green → olive, teal → sky, red → slate), so existing entries look much the same.
   - Colour still never stands alone: every entry colour sits beside its name.
5. **Typography unchanged:** system serif for the greeting and key numbers, system sans elsewhere, no third face.
6. **App icon:** an AI research assistant's direction (a spruce mark on warm off-white or deep warm dark, no fitness green, medical blue or purple gradient) matches the current icon, so it's unchanged.
7. **Checked:** Home light and dark, Your Record dark and the review screen dark in the simulator. The colour-blind check is numeric (above), not a rendered simulation. Not yet seen on the iPhone 14 Pro Max.

## 2026-11-24 — Blood pressure as one reading, and a chat-style question box

Asked "What was my last blood pressure?", ALBERT read aloud "…is JPEG image, 2.7 MB". The only match was a photo of a pharmacy kiosk screen whose values had never been confirmed. Screens: `design/screens/185`–`186` (fictional data).

1. **A file is never spoken as a value.** When only documents match, ALBERT says "Nothing confirmed in your record answers that yet. The most recent match is a file, “Blood pressure”, from <date>. Find values can read it. Nothing is added until you confirm." The librarian rule stands: ALBERT can't say "126 over 78" until those numbers are confirmed.
2. **The kiosk layout is read.** The screen prints the numbers above their labels: "126/78", "71", then "Systolic/Diastolic", "Pulse".
   - A pair on its own line counts as a blood pressure only with a systolic label within a few lines.
   - A lone number just after it counts as the pulse only with a "Pulse" label nearby.
   - The kiosk's own verdict ("High", "Stage 1 Hypertension") is never copied.
   - Home-monitor abbreviations SYS, DIA and PUL, and "/min", now count too.
   - A real kiosk photo was read locally to test and never copied into the repo. It now gives the right three values.
3. **A real bug fixed along the way.** On that photo, "Pulse" took a number from the kiosk's explanation ("between 130 - 139"). A line of prose (four or more lowercase words) now ends the search for a value, so a sentence never supplies a result. A test covers this.
4. **One reading, spoken and shown.** Systolic, diastolic and a pulse from the same moment show as "126/78 mmHg · pulse 71 bpm". They are read aloud as "Your most recent blood pressure is 126 over 78 millimeters of mercury, with a pulse of 71 beats per minute." A pulse taken with a blood pressure also answers "my blood pressure". Each value is still its own record.
5. **The question box (Your Record).** It is modelled on a chat composer, at the bottom:
   - the question;
   - an "On this iPhone" chip, where a chat app shows its model; tapping it explains that answers come only from confirmed records on the phone and nothing is sent anywhere;
   - the mic, which turns into a stop button while listening;
   - a send arrow in the accent green rather than another app's orange, kept to the palette. It is dimmed until there's a new question.

   The question is asked on send, Return, or when listening ends; it no longer searches as you type. The clear button empties both the question and the answer.
6. "Added" now says "Measured" for vitals and scans and "Collected" only for lab tests.
7. **Checked:**
   - 347 engine tests.
   - In the simulator: a fictional kiosk photo through Find values → Add → "What was my last blood pressure?", typing and sending a question, and the on-device read-aloud.
   - **Not yet checked on the iPhone:** the real kiosk photo's Find values → confirm step.

## 2026-11-24 — Record packet for a visit

The brief came from an AI research assistant, checked against `docs/pil-guardrails.md`: facts only, only confirmed values, on-device, no new colours. A clean document of the confirmed record lets you walk into an appointment with your history instead of scattered PDFs. It is also the first thing in ALBERT made to be handed to someone else. Screens: `design/screens/187`–`189` (fictional data).

1. **Where to find it:** Your Record (the document button, top right) and Data › Your record › "Record packet for a visit".
2. **Choose what to include:**
   - **Period:** last 30, 90 (default) or 180 days, year to date, everything, or custom dates in either order.
   - **Categories:** Doses & protocols, Injection sites, Weight & body composition, Blood pressure & vitals, Lab values, Supplements & medications, and Check-in notes. Doses, body, vitals and labs are on by default.
   - Each category shows what it would hold, and an empty one says "Nothing confirmed in this period" in amber.
   - A line at the bottom counts the result: "41 doses · 1 lab value · 12 weigh-ins".
3. **What's in it** (`PacketBuilder`, AlbertCore, 10 tests):
   - **Doses:** one line per entry, with the most recent amount, the number of doses with first and last day, and skips. A clinician asks "what are you taking", not for every injection.
   - **Sites:** counted per entry, most used first; unrecorded sites are left out.
   - **Labs:** grouped by collection (same day, same source), with the source in the group heading.
   - **Blood pressure:** one reading with its pulse.
   - **Weigh-ins:** the 20 most recent, and the packet says so when there are more.
   - Each value keeps its date and source: the document, "Entered by hand", or nothing named when it was logged in the app (the footer explains this).
   - Files themselves are never included. A value read from a file is in the record only after it was confirmed.
   - A test fails if the packet contains normal, high, low, elevated, healthy, should, recommend, range, improve, better or worse.
4. **Preview and share.**
   - The preview follows light or dark mode, matching how the phone is set.
   - The PDF is always the light paper version, because it will be printed, AirDropped or opened on someone else's screen.
   - The PDF is US Letter, with page breaks only between rows so a value is never split, and "My record · page n" on each page.
   - It's made on the phone, with no network; there is a success haptic when it's ready.
   - A CSV of the same rows is offered for anyone who wants the numbers.
5. **Layout:** a long value goes under its name instead of squeezing beside it, so dose summaries read cleanly on a phone and on paper.
6. **Checked:** 357 engine tests, the selection screen and preview in dark mode in the simulator, and page 1 of the PDF. **Not yet checked on the iPhone:** AirDrop and printing.

## 2026-11-24 — Progress chart and tab icons on a dark screen

The Progress tab icon looked faint on a dark screen. The cause was the 2026-11-24 colour pass: the warm text style was set on the whole TabView, and the tab bar's two-layer icons took the grey secondary colour. The selected Home icon was grey too. The style is now applied to each tab's content (`warmText()`) and to the sheets opened from Share → ALBERT, so the tab bar keeps the system's own white, with the accent for the selected tab.

The weight chart's 7-day average line is thicker (3 pt, round caps) with a soft wash of the accent beneath it, so it carries on a black screen. It is the same colour whichever way the line moves: the colour marks the line, never whether a change is good. Screen: `design/screens/190`.

## 2026-11-24 — "How much do I weigh?" and a send arrow that looks sendable

1. "How much do I weigh", "what do I weigh", "what's my weight" and "how heavy am I" are now asked as the latest weigh-in (tested), not as a search for the word "weigh".
2. **The send arrow.**
   - It turns bright accent with a soft glow and grows slightly the moment there is text.
   - It's a quiet outline while the box is empty.
   - It never goes dim when the box holds the question already asked: sending the same question again is allowed, with a light haptic. Before this, the arrow went dark after a question was sent from the keyboard, which read as "nothing happens".
3. The lock in "On this iPhone" takes the accent.
4. The keyboard's own send key stays the system's blue; apps can't change it. Screen: `design/screens/191`.

## 2026-11-24 — Peptides by the names people use

People ask "when was my last Reta?", "how much Wolverine have I had?", "last tesa". ALBERT knew only the exact name the entry was given.

1. **`PeptideNames`** (AlbertCore) holds 29 compounds and named blends: nicknames, short forms, brand names, dictation spellings, and spacing and hyphen variants.
   - Examples: "reta", "reta true tide", "ozempic", "bpc 157", "tesa", "copper", "cjc/ipa".
   - The list is names only, with no doses, claims or suppliers. It comes from an AI research assistant's research of community usage, checked by hand; vendor links were not kept.
2. **How a name matches.** A question word matches a record that contains:
   - the word itself;
   - its full name, with punctuation ignored ("bpc157" = "BPC-157");
   - any of its longer aliases;
   - for a blend, any of its parts (people log a blend as one entry or as its parts).
3. **Ambiguous names** ("copper", "tb", "cjc", "mk", "melanotan", "rita", and "glow", which can also mean a spa cocktail) match both readings and say so: "“copper” = GHK-Cu, or anything named “copper”". ALBERT never picks one silently.
4. **"Read as" chips** show the reading ("“reta” = Retatrutide", "“wolverine” = Wolverine (BPC-157 + TB-500)").
5. **"No Tesamorelin in your record."** When a known name isn't in the record, the empty state says so by its full name.
6. "Last tesa" (no "my") is now a latest question; "last 30 days" stays a period.
7. **Checked:** 366 engine tests (8 new, fictional), and "When was my last Tesa?" in the simulator. Screen: `design/screens/192`.

## 2026-11-24 — "Did you mean…?" for names that fit several entries

When a peptide nickname in a question fits more than one of the person's own entries, Your Record asks before answering: "Did you mean one of these?", with a chip per entry and "All of them". For example, "wolverine" fits BPC-157, TB-500 and a Wolverine entry; "copper" fits GHK-Cu and a copper supplement. Screens: `design/screens/193`–`194`.

- **Picking a chip** narrows the question to that entry (`RecordQuery.entry`), and the chips show "Only “Wolverine”". A new question clears it.
- **When it doesn't ask:** plain words and names that fit a single entry never ask. Labs and vitals are never counted as entries to choose between.
- **The full name never brings in an ambiguous nickname:** "GHK-Cu" no longer matches a supplement named "Copper".
- The research and the full rules are in `docs/peptide-names.md`, which also gains an AI research assistant's two tables. "GLOW" is now ambiguous because it can also mean a med-spa cocktail.
- The demo scenario `-albertDemoCase nicknames` gives the fictional entries real compound names, for checking.
- **Checked:** 371 engine tests (5 new), and "How much Wolverine have I had?" in the simulator, through to narrowing.

## 2026-11-24 — Ask ALBERT, a conversation with the record (read-only prototype)

Built from the "Ask ALBERT" brief, checked against `docs/pil-guardrails.md`. Read-only, deterministic, on-device, and every answer cites its records. The full write-up is in `docs/ask-albert.md`: the diagnostic, the proofs, device reality and a cloud-voice proposal. Screens: `design/screens/195`–`197`.

- **`AskEngine`** answers questions and follow-ups ("and the time before that?", "what about free testosterone?", "show me the sources") and "what's due today?". It is honest about gaps and asks "Did you mean…?" when a name fits several entries.
- **Home's search button** now opens **Ask ALBERT**; Your Record stays one tap away.
- **Spoken questions stay in the box** for checking before they are sent, so a misheard name can be fixed first.
- **Dose answers read naturally:** "Your most recent Wolverine dose was 1 mg in the left glute." Before this, the site was read as a source.
- **Premium:** the brief's premium framing is a business decision for later, kept out of this public repo. Nothing is locked or paid here.
- **Checked:** 383 engine tests (12 new), and in the simulator: due today, "Did you mean…?", choosing an entry, "and the time before that?", and the last use of a site.

## 2026-11-24 — Ask ALBERT hardened: transcript first, closest names, faster

Following the second Ask ALBERT brief; details and measurements are in `docs/ask-albert.md`. Screens: `design/screens/198`–`199`.

- **Transcript first.** Spoken questions wait in the box, outlined in the accent, in both Ask ALBERT and Your Record. Your Record no longer sends when listening stops. Tapping any earlier question puts it back in the box to fix.
- **Closest names.** A no-data answer offers the closest names in the record as chips ("wolvrine" → Wolverine) and "Browse your record". It never assumes.
- **Faster.** The silence wait is 1.2 s (was 1.6 s), the audio session is switched only when needed, there's no speech lead-in, and Siri's question is asked after 150 ms. In the simulator: about 36 ms to the answer and 50 ms to the first word.
- **Checked:** 385 engine tests (2 new).

## 2026-11-24 — Document search: files and notes found by what they say

Built from the "On-Device Vector Search (Document Discovery Only)" brief and checked against `docs/pil-guardrails.md`: a discovery aid, on-device, and never an answer. The full write-up is in `docs/document-search.md`. Screens: `design/screens/200`–`202`.

- **The gap:** a file's text was never stored, so a file could be found only by its title, file name or note.
- **Indexed:** each file's read text (always labelled *as printed, not confirmed*), its title and note, and the notes on records. Confirmed values are not indexed; structured search keeps answering those exactly.
- **Ranking:** hybrid. Keywords (BM25, with nicknames spelled out) lead. Apple's built-in sentence embedding adds meaning: +0 MB to the app, no network. A Core ML model, sqlite-vec, ObjectBox and HNSW were rejected for size or for adding a second store at this scale.
- **Ask ALBERT:** file and note questions get a **May match** list. A question nothing confirmed answers also offers files that may mention it. Precise questions and judgment questions never reach discovery.
- **Reading aloud:** only says how many may match and the closest title and date, never a snippet.
- **The index:** a protected JSON cache, left out of backups and cleared by Erase everything. It updates in the background, waits for unlock, and keeps text when the model changes.
- **Found on the iPhone:** indexing had run while the phone was locked. That showed that an unreadable file could be stored empty and a model change would re-read every file. Both are fixed, and the phone's index now holds 512-number vectors.
- **Checked:** 404 engine tests (19 new); the simulator (keyword-only, since the simulator has no sentence model); the index on the iPhone 14 Pro Max.

## 2026-11-25 — Rename an entry any time

People type a name in capitals, misspell it, or later want it written differently ("RETATRUTIDE / Elora" → "Triple Agonist/Eloralintide Blend 20/5mg"). Renaming was possible only from deep inside Edit plan, and it saved a plan revision for what is just a label. Screens: `design/screens/203`–`205`.

- **A pencil on every entry's screen** (Doses → the entry) opens **Rename**. Saving changes only the name. Doses, the plan, reminders and charts stay attached, and the new name shows everywhere at once. No plan revision is made.
- **The name stays the person's own words.** Nothing is auto-corrected. When a long word was typed in capitals, one tap offers a tidier spelling ("Use “Retatrutide / Elora”"). Short codes such as BPC-157, TB-500, GHK-Cu and NAD+ are left alone.
- **Ask ALBERT follows the new name.** "Triple agonist" was added as a Retatrutide nickname and "Elora" as one for Eloralintide, so "reta" still finds the renamed blend. Notes on the entry are re-indexed for document search under the new name.
- **Checked:** 407 engine tests (3 new), and renaming in the simulator.

## 2026-11-25 — Body composition: one screen, every source kept apart

Built from the Body-Composition MVP (Hume-aware) brief. Details, files inspected, risks and open decisions are in `docs/body-composition.md`. Screens: `design/screens/206`–`208`.

- **Progress › Body composition:** the latest weight, body fat, lean and skeletal muscle mass and visceral fat, each with source, date, **Estimate** and **Imported** labels. Also a source filter and 90-day charts with one line per source, so devices are never joined or merged.
- **Provenance without a schema change:** derived from the file, the hand entry's new optional **Measured with** device, or the Apple Health source name.
- **Apple Health** adds body fat % and lean body mass only: opt-in, read-only, kept in the import cache. Vendor scores and age estimates are not read or stored.
- **Ask ALBERT** says plainly when a comparison mixes estimates from different sources. It never judges the numbers.
- **A splash of blue, purple and gold** names each series (weight, fat, lean). Every colour is contrast-checked and paired with a label and line style.
- **Checked:** 413 engine tests (6 new), and the simulator with fictional data. Hume's Apple Health output is still to be verified on the iPhone.


## 2026-11-25 — Presentation pass: calmer, more scannable, still a librarian

Built from the "Premium Record Presentation" brief. Details are in `docs/body-composition.md` (Presentation pass). Screens: `design/screens/209`–`212`.

- **Two provenance tags on every body number:** Measured or Estimate, then Confirmed or Imported. They use neutral ink with a glyph and a word, never a series colour, and never mean good or bad.
- **Body composition opens on tiles:** weight as the hero, and the four estimates in a grid. Empty tiles invite an entry and never show a placeholder number.
- **Progress** leads with the Body composition card and a large latest weight. **Your Record and Ask ALBERT** rows tag body-composition values as estimates.
- **Borrowed from consumer health apps:** clean cards, hierarchy and controlled colour. **Not borrowed:** ranges, "optimal", scores, biological age, protocols.
- **Checked:** 414 engine tests (1 new), and the simulator in light and dark mode with fictional data.

## 2026-11-25 — Lab values in the tile style

The lab values screen now matches Body composition: tiles grouped by test family, each with its latest value as recorded, date, source, count and the Confirmed tag. A tile opens that test's full history, with each value listed under its own source. Progress links to it next to Body composition. No ranges, flags or verdict colours. Details: `docs/lab-values.md` §8. Checked: 417 engine tests, and the simulator in light and dark mode with the fictional `labs` demo.

## 2026-11-28 — Hormones, how you felt, tape measurements, COAs, Pause tracking

Built from the "Outcomes + Measurements + Hormone support + Quiet foundations" brief, checked against `docs/pil-guardrails.md`. Details: `docs/stack-additions.md`. Screens: `design/screens/217`–`222`.

- **Hormone beside Peptide.** The add sheet has a Peptide / Hormone choice, and the + menus on Home and Doses offer **Add a hormone**. A hormone gets exactly the same schedule, sites, vials, reminders and history; the kind only changes the words ("Edit hormone", "Priority hormone"). Typing a name usually filed as a hormone (Testosterone, Test, TRT, hCG…) pre-selects it until the person chooses. Existing entries stay peptides.
- **How you felt.** The daily check-in gains optional **hours slept**, **how the night was** (Broken / Usual / Sound, the person's own words) and **anything you noticed** (tap-to-add words such as Nausea or Headache, plus free text). Nothing is required; a feeling is no longer needed to save. **Progress › How you felt** lays doses, feeling, energy, sleep and noticed days on one calendar, side by side. No score, no verdict colour, no line drawn between a dose and a day.
- **Tape measurements.** **Progress › Tape measurements**: any body part, inches or centimetres, any date, optional note. Tiles show the latest number, its date and the arithmetic change since the first entry; each part opens its history with a chart. Kept as entered; editable and removable.
- **COA.** Attaching a file has a **Certificate of analysis** switch and an optional vial or lot. Each entry's screen has **Attach a COA for a vial**, and the certificate is labelled "COA · lot" wherever it is listed. It is stored as given and never interpreted; Find values still needs the person to tick each value.
- **Pause tracking.** **Data › Take a break** pauses every scheduled entry from today using each plan's own pause, so nothing is due, no reminder fires and paused days are never counted or shown as not logged. Home shows a calm "Tracking is paused" card with **Resume tracking**; the day's supplement list rests too. Resuming only touches the entries this pause paused.
- **Schema V13**, additive only: four small tables beside the records they describe (`EntryKindTag`, `OutcomeDetail`, `GirthEntry`, `AttachmentTag`). Nothing existing changes. Backups carry them in a new optional `extras` block; older files still restore, and a restore never replaces a kind, a day's details or a document tag already on the device. Erase everything removes them.
- **Not done, on purpose:** no sleep import from Apple Health in this pass; no vial inventory or expiry tracking (the brief's "vials" became a COA's lot label); no reminders for measurements.
- **Checked:** 434 engine tests (17 new); the simulator in dark and light mode with the fictional `stack` demo; the upgrade from the previous version with data in place.

## 2026-11-28 — Home covers the whole day; one name in two places; Protocols

From the founder's screenshots: Home said "All done for today" while Supplements & Medications still showed 5 of 6, and testosterone appeared logged in the main section and unlogged in the routine. Both reproduced on the current build before any change. Screens: `design/screens/223`–`227`.

- **Home's headline counts the whole saved routine.** Protocols and every scheduled supplement, vitamin, mineral and medication, counted by occurrence (a morning and an evening entry are two). As-needed items stay out. Logged, skipped, planned day off and not yet recorded stay separate. Items whose time has not come say so ("2 scheduled this evening"); a collapsed or hidden section still counts; while tracking is paused the routine rests. New lines: "Six left today.", "Nothing due right now.", "Today's schedule recorded." The engine is `DaySummary` in AlbertCore; it recomputes every minute, so a later item turns due on time and midnight starts a fresh day.
- **The line is the way in.** "Show" scrolls to the protocol that is due, or opens and scrolls to the routine, or (if the routine is hidden from Home) opens it on its own screen. Within each time of day, items still to record come first; unlogged rows say **Due** or **Later · Evening**.
- **Testosterone twice was two separate entries,** not one shown twice: a routine item created earlier (hormone category, never logged) and the protocol entry. ALBERT now notices an active routine item whose name matches a protocol and shows **"… is also in Protocols"** with a review of both histories. **Keep it in Protocols only** archives the routine item (its history and backups untouched, restorable from Manage); **Keep both** remembers the choice. Nothing is merged or deleted, and nothing is decided without the person.
- **Track in Protocols instead:** any scheduled routine item can move to Protocols (schedule, sites, rotation, corrections). The add sheet opens pre-filled; once saved, the routine item is archived with its history.
- **Protocols.** The Doses tab is now **Protocols**, so peptides and injectable hormones sit together. This is the person's own schedule; the guardrail against suggesting protocols is unchanged.
- **Units in one spelling.** "Mg", "Units", "Pill", "ML" display as mg, units, pill, mL everywhere they are read back (rows, receipts, removed entries, Your Record). The stored text is never rewritten, and nothing converts: syringe units are never treated as mass.
- **Sleep words kept** as Broken / Usual / Sound (founder decision, 2026-11-28).
- **Not done:** supplements have no Skip yet (protocols do); supplement reminders don't exist, so there is nothing to clear there.
- **Checked:** 447 engine tests (13 new in `DaySummaryTests`); the simulator with the fictional `routine` demo at morning and pinned to 7 PM, dark and light, accessibility text size; log, remove and reopen of the last pending item.

## 2026-11-28 — Delete beside Archive; a calm colour thread on Home

- **Supplements & Medications items can be deleted.** The item editor has **Delete item** under Archive. The confirmation names what goes ("Delete item and 12 entries"), says it can't be put back, suggests a backup, and offers **Archive instead**. Deleting removes the item, its logged entries and any removed copies of them. The duplicate review offers both: keep the protocol and **archive** or **delete** the other.
- **Home header colour.** One new token, `Theme.headerGold` (light #7D5C08, 5.5:1 on canvas, 6.2:1 on card; dark #F0CC6A, 12.2:1), from the Body Composition gold (`popGold`) family, a step deeper in light and brighter in dark. It replaced a first spruce-green version the same day (too quiet). It stays clear of `due` amber, which means something is waiting. It colours the date and the day in "next due …". The whole greeting is `Theme.greetingPurple`, semibold (a royal purple, light #5A2EA6, 7.9:1; dark #BFA2FF, 8.8:1), so the three are not one colour. The greeting's words are unchanged. Sizes swapped so the name leads: the greeting is now title size, bold; today's status line drops from large title to title 2 and fits on one line (accessibility sizes: title 2 and title 3). "Show ›" stays the action accent. Layout, sizes and other screens unchanged. Screens: `design/screens/228`, `229`.
- **"Next due" shows whenever no protocol is waiting today**, even while routine items are still open.

## 2026-11-28 — Find values: white blood cells on a wrapped row

A common lab portal prints "WHITE BLOOD CELL", then the result and "Thousand", then the previous result, then "COUNT" and "/uL" on lines of their own. The catalog only knew "white blood cell count", so the test was skipped. "White blood cell" (and "red blood cell") are now accepted names. The previous result printed beside it is still never taken, and an absolute neutrophil row is never read as the count. `WhiteCellTests` (2, fictional). On the founder's own October report, read on the Mac only, the reader now finds 19 values instead of 18; nothing from it was committed. Engine total: 449 tests.

## 2026-11-28 — Finished day in full ink; purple plus

- "Today's schedule recorded." was dimmed because the line was a disabled button once nothing was left. It is now simply not tappable, so it keeps full primary ink.
- Home's **+** is the greeting's purple on a soft purple-tinted well (7.0:1 dark, 7.5:1 light). Purple on the old green fill would have been about 1.3:1, so the fill changed with it. Screens: `design/screens/230`, `231` (fictional `done` demo).

## 2026-11-28 — Ask ALBERT answers steps and workouts; Connect from the answer

The founder asked Ask ALBERT for the past week's steps and got "no confirmed record" plus two lab reports matched on the word "count". Steps were imported from Apple Health but Ask only searched the confirmed record. Founder decision: Ask should answer anything in the person's data, imported data clearly labelled.

- **Steps and workouts:** `AskHealth` answers from the Apple Health import. Each day's count with the device that recorded it, the daily average over days with data, days with no data said plainly, and "Imported from Apple Health, as recorded there. Not confirmed by you." No judgment words. A number of days said outright ("past seven or eight days") wins over a looser word ("this week"); with no period, the last 7 days. `docs/pil-guardrails.md` Allowed list updated.
- **Not connected:** the answer says steps come from Apple Health and shows **Connect Apple Health for steps**. Tapping it brings up iOS's own permission sheet (the person taps Allow; ALBERT cannot do that for them), then reads steps and answers the same question again. Discovery never runs for a step or workout question, so no unrelated files appear.
- **File-match noise:** everyday words ("count", "days", "week", "past", numbers, "think", "know"…) no longer pull a report in on their own.
- **"Hey Albert, …":** greetings and ALBERT's own name are ignored in questions, so "Hey Albert, what was my last resting metabolic rate?" searches for resting metabolic rate.
- **Resting metabolic rate** joins the catalog (kcal/day), next to basal metabolic rate, so Find values reads it and Ask answers it.
- **Checked:** 456 engine tests (7 new in `AskHealthTests`); the simulator: not connected → Connect → answer. Screen: `design/screens/232`.

## 2026-11-29 — Evening check-in card on Home

Founder brief: a calm, optional evening nudge for a day with nothing logged; a friend checking in, never a coach.

- **What shows:** one card on Home, under the header and above Today. "Evening check-in" / "Nothing logged yet today, and that's fine." / "Just checking in while it's quiet. Add something if you'd like, or leave today as it is." Two buttons of equal weight: **Log something** (a short menu: show what's on today, note how today went, log weight, add a reading) and **Not tonight**.
- **When:** from 7:00 PM local (the person can set 5:00–10:30 PM in Data), only when nothing of any kind is recorded for today or entered today: doses, skips, routine entries, check-ins, sleep or notes, weights, body readings, tape measurements, lab values. It leaves as soon as anything is recorded, and at midnight.
- **Never:** while tracking is paused; on first run with nothing set up; after "Not tonight" until the next local day; when switched off in Data (Evening check-in).
- **No notification.** The card is the only surface. A notification would have to be cancelled the moment anything was logged and would add a second voice; the founder asked for one gentle surface, so it was left out.
- **Guardrails:** states one fact (nothing logged yet) and offers a door. No count of days, no streak, no "missed", no amber or red. A test holds the copy to that.
- **Checked:** 465 engine tests (9 new in `EveningCheckInTests`). Simulator, fictional `evening` demo: absent at 6:40 PM, present at 7:17 PM in dark and light, gone after Not tonight and still gone later that evening, back the next evening. Screens: `design/screens/233`, `234`.

## 2026-11-30 — Evening check-in as a notification too

The founder pointed out that the card only reaches someone who opens ALBERT; a busy person who never opens it that day never sees it. Founder decision: send it as a real notification, and let people turn it off if it feels like a drill sergeant rather than a librarian.

- **What arrives:** a local notification at the evening check-in time. Title "Evening check-in", body "Nothing logged yet today, and that's fine. Add something if you'd like." No compound names or health details, so it is safe on any lock screen. Silent (no sound), normal interruption level. Tapping it opens Home.
- **Cleared on the spot:** tonight's is queued only while nothing is recorded today, its time is still ahead and "Not tonight" was not chosen. Logging anything, choosing Not tonight, pausing tracking or switching it off removes it from the queue (and from the lock screen if it already arrived).
- **Goes quiet on its own:** only the next 3 evenings are queued. Each time ALBERT opens, the queue is rebuilt. Someone who stops opening ALBERT gets at most three, then nothing: a check-in, not a campaign.
- **Turning it off:** "Turn off evening check-ins" right on the notification (long-press), and "Also as a notification" under Evening check-in in Data. Either one stops the notification and leaves the Home card as it is. Switching off Evening check-in stops both.
- **Permission:** never asked on its own. Someone who already allowed notifications for reminders gets it by default. Otherwise Data shows "Allow notifications", and the iOS prompt appears only when they tap it or switch the notification on.
- **Checked:** 470 engine tests (5 new). Simulator (fictional `evening` demo): tonight plus the next two evenings queued at 7:00 PM; the notification on the lock screen (`design/screens/235`); logging one supplement withdrew tonight's and kept the next two; switching it off in Data emptied the queue. Not checked in the simulator: the long-press action (the simulator does not expand notifications) and the tap opening Home.

## 2026-11-30 — Overdue and Resolve on an earlier day's dose

The founder liked a pattern from another tracker they use alongside ALBERT: a bold "overdue" on a dose whose day has passed, a Resolve button, and a small pop-up asking what happened. Founder decision: bring it to ALBERT in ALBERT's own colours.

- **The row:** an earlier day's unlogged dose on Home now reads "OVERDUE · SUN, NOV 29" in heavy caps in the waiting amber (`Theme.due`, which already means "something is waiting"). Never red, no dot, no count. Its button is **Resolve**, filled in the greeting purple with `Theme.onPurple` text (8.6:1 light, 8.2:1 dark). This is the one purple button in the app; `greetingPurple` was words only until now.
- **Confirm dose:** Resolve opens a pop-up pointing at the row. "Confirm dose" in the purple display face, then "Your [name] dose was due Sunday, Nov 29. Did you take it?" Three answers:
  - **I took it on Sun, Nov 29** (filled purple): the usual log sheet, opened on that day.
  - **I'm taking it now:** the log sheet at the current time, still answering Sunday's dose.
  - **I skipped it:** records a skip with its own Undo, as before.
  Nothing is saved from the pop-up itself except the skip; both log answers go through the confirmation sheet.
- **Wording kept from the guardrails:** the third answer is "I skipped it", ALBERT's existing word for that record, not "I missed it". "Missed" alarms stay rejected (see 2026-11-22, "Micro-interactions: certainty, not delight"). The log sheet now says "Mark as skipped instead" for an earlier day's dose, not "Skip today instead".
- **Technical:** the log sheet opens from the pop-up's `onDisappear`; iOS drops a sheet asked for while a pop-up is still leaving. The pop-up has a solid card background so the green card behind never shows through the words.
- **Checked:** 470 engine tests. Simulator, fictional `missed` demo, dark and light: the row, the pop-up, "I'm taking it now" logging against Sunday (next due Wed, Dec 2), and "I skipped it" with Undo. Screens: `design/screens/236`, `237`. Home only; the Protocols tab is unchanged.

## 2026-11-30 — Worth watching

The founder liked a "Worth watching" card in another tracker ("weight held flat over the last 28 days") and asked whether ALBERT could surface facts like that: blood pressure trending up, weight moving a lot, weight staying the same. Founder decision: build it with plain facts plus optional lines the person sets themselves.

- **What it says:** one plain fact from the record, computed by a stated rule that works the same in both directions:
  - **Weight held:** every weigh-in of the last 28 days within 2 lb (1 kg). "Weight held within 1.2 lb over the last 28 days · 11 weigh-ins." Needs 4 weigh-ins spanning 3 weeks.
  - **Weight moved:** the first and last weeks' averages of those 28 days 4 lb (2 kg) or more apart. "Weight down 6 lb over the last 28 days."
  - **A lab value moving one way:** 3 or more readings in a row, the same unit, the latest within 180 days. "Systolic blood pressure rose across your last 3 readings: 124 → 129 → 134 mmHg." Any lab marker, including blood pressure; values with a comparator ("<0.1") are left out.
  - **Steps (imported):** the last 14 days' daily average against the 14 before, 25% or more apart, each with 10 days of data. Always labelled as imported.
  - **Nights, in the person's words:** one of Broken / Sound on 5 of the last 7 nights recorded. "Usual" is never mentioned.
- **"Too much" is never ALBERT's call.** The person can set their own lines in Data › Worth watching: weight moving more than X in 7 days (either way), systolic or diastolic at or above X. Empty by default, and ALBERT never suggests a number. A crossed line reads "…, past the 2 lb line you set" and comes first, with a flag instead of the eye.
- **Surface:** one card on Home under Today ("Supporting context, below what is due"), gold eye and hairline from the existing pop palette, never red or green. It shows the first fact and "N more". Tapping opens every reading behind it with its source and the rule in words. "Set this aside" hides that fact until its readings change (the ID carries the latest reading). Hidden while tracking is paused; switched off in Data.
- **Guardrails:** facts and arithmetic only, no verdict words, no colour that judges; a test scans every sentence, rule and title for judgment words. Every number on the detail screen names its source.
- **Checked:** 487 engine tests (17 new in `WorthWatchingTests`). Simulator, fictional `watching` demo, dark and light: weight held, the blood-pressure run and its readings, Set this aside revealing the next fact, a 130 systolic line taking first place. Screens: `design/screens/238`–`242`.

## 2026-11-30 — Body notes

The founder asked for a calm, optional place for private daily body signals people want but rarely get in a respectful app: water, bowel movements, and pain or discomfort they want to remember later. Not a gut-health product, not a symptom diary, not a coach. Founder decision: build Water, Bowel movements and a flexible pain/discomfort tracker under one quiet surface.

- **Name and placement:** "Body notes". Reached from Add (+) › Body notes › Water / Bowel movement / Pain or discomfort, and from Progress › Body notes, beside How you felt. Never on Home, never in Worth watching, never in Ask ALBERT, no reminders or notifications, no Apple Health write. Data › Body notes switches both entry points off and keeps every note.
- **Water:** one tap saves (+8 oz / +16 oz, or +250 ml / +500 ml), plus any other amount. The unit follows the region (oz in US units, ml elsewhere) and can be switched. No goal, no target, no "behind": the sheet says "No goal and no target: just the running total for the day." An earlier day can be chosen. Each add is listed and can be swiped away. Earlier days shows a 14-day bar chart (empty days left empty) and each day's adds.
- **Bowel movements:** day, optional time, optional type, optional "How it went", optional note. Types are the seven of the Bristol Stool Form Scale in plain words ("Type 4 · Smooth and soft, sausage-shaped"); the footer says no type is marked better or worse. "How it went" is Easy / Usual / Difficult: "Usual", not the brief's "Normal", matching the sleep words and avoiding a clinical verdict. "None today" (and "Nothing on this day" for another day) records an absence on purpose; in history it reads "None recorded". Earlier days shows a 14-day chart: bars count entries, a small circle marks a day recorded as none.
- **Pain & discomfort:** the person names the place in their own words ("Right knee", "Left eye"); a name used before keeps its notes together (case ignored). Each note: a day with an optional time, or a stretch ("Lasted more than a day" › Until, or "Still going", counted up to today). Optional Mild / Moderate / Strong and a note. Each area's screen joins notes on touching or overlapping days into stretches: "Oct 23 – 26 · 4 days", "Since Nov 18 · 13 days so far". Turning on "Lasted more than a day" starts the stretch the day before, so it is valid at once.
- **Words:** no "missed", no streaks, no counts that break, no red. Colours are the existing pop palette (blue water, purple bowel, gold discomfort). A test scans the stool descriptions for judgement words.
- **Records:** schema V14 adds four tables (`WaterEntry`, `BowelEntry`, `BodyArea`, `BodyAreaNote`) by lightweight migration; nothing existing changes. Every entry is editable and deletable; deleting an area asks first and removes its notes. Body notes travel in backups (`extras.bodyNotes`, absent in older files, never duplicated on restore, a note only with its area), are erased by Delete everything, and count as "something recorded today" for the evening check-in.
- **Checked:** 497 engine tests (10 new in `BodyNotesTests`). Simulator, fictional data: the first entry of each type from an empty start (Add menu, water +8 oz, bowel Type 4 · Easy, "Right knee" still going), and the fictional `bodynotes` demo for history, dark and light. Screens: `design/screens/243`–`252`. Not checked: restoring a real backup file containing body notes on a device.

## 2026-11-30 — Body notes: common ones, one tap

The founder pointed out that the flexible tracker already takes any symptom, but logging the usual ones on a GLP-1 or other peptide was slower than it should be. Founder decision: add one-tap names for common ones, keep custom entries exactly as they were.

- **Where:** the new-note sheet (Add › Body notes › Symptom or discomfort, or Add a note on Body notes). Under "What", the person's own names come first as chips; below, "Common ones · optional" in three plain groups. One chip fills the name, tapping it again clears it, and Log it saves: two taps inside the sheet. Typing anything still works, and a typed name that matches an existing one keeps its notes together.
  - **Injection site:** Redness, Swelling, Itching, Bruising, Pain or tenderness, Lump (saved as "Injection site redness" and so on; the person can add the site in their own words).
  - **Stomach and digestion:** Nausea, Vomiting, Diarrhea, Constipation, Abdominal discomfort or cramping, Reduced appetite.
  - **General:** Headache, Fatigue, Dizziness, Flushing, Water retention or bloating, Joint pain, Hand numbness or tingling.
- **Words:** the section is "Common ones", not "side effects": ALBERT never says what caused something or ties it to anything taken. No group says "peptide" or "GLP-1"; a test checks. A chip once used moves up to the person's own names and leaves the common list. Severity stays the existing optional Mild / Moderate / Strong.
- **Renamed for the wider use:** "Pain & discomfort" is now "Symptoms & discomfort", the Add item "Symptom or discomfort", the sheet title "New note", and the "What" field's placeholder "Nausea, right knee, left eye…". The sheet no longer pops the keyboard on open, so the chips are visible first.
- **Unchanged:** nothing on Home, no reminders, no interpretation; Pause tracking hides nothing here because nothing here nags. Stored names are ordinary area names, so backups and restore need no change.
- **Fixed in passing:** a quick second tap on Log it while the sheet closed saved a note twice; the bowel and note sheets now save once (each water tap is meant to add).
- **Checked:** 498 engine tests. Simulator, fictional data, dark: Nausea and Injection site redness by chip, "tight calves after running" typed (saved as "Tight calves after running"), all three on Body notes. Screens: `design/screens/253`–`256`.

## 2026-12-01 — Skip for today on supplements and medications

The founder wanted to stop creatine for a couple of days and found the log sheet only offered "Log it". Peptides already had "Skip today instead"; the routine (supplements, vitamins, minerals, medications) had no way to say "not today". Founder decision: add a skip at the bottom of the log sheet. He suggested red; it uses the app's own accent outline instead, since red reads as an error and the guardrails keep red out of the record.

- **Where:** the routine log sheet, at the bottom: an outlined "Skip for today" button (or "Skip for Sun, Nov 29" when the date was changed). It appears only for a scheduled slot not yet logged or skipped; never for an as-needed item or when editing an entry.
- **What it records:** a small `SupplementSkip` (item, slot, time) beside the logs: schema V15, lightweight migration, nothing existing changes. Nothing is logged as taken, and skips never count as doses.
- **On Home:** the row reads "SKIPPED" in the quiet secondary colour with **Undo**. The card says it plainly: "4 of 7 logged · 1 skipped", "2 logged · 1 skipped", "All 3 skipped", "Skipped for today". A skipped slot counts as answered, so the Today headline stops asking for it, the evening check-in counts it as something recorded, and it sorts with the answered rows. The receipt reads "Skipped for today · Nothing was logged. Undo is on its row." Undo on the row removes the skip and clears the receipt.
- **Taken after all:** logging that slot later replaces the skip.
- **Records:** skips travel in backups (`extras.supplementSkips`; never brought in over a slot already logged or skipped on the device), are erased by Delete everything, and go with an item when it is deleted.
- **Not done:** skipping several days ahead in one go (each day is skipped on that day); pausing a single item stays in Manage. Not checked: restoring a backup containing skips on a device.
- **Checked:** 500 engine tests (2 new). Simulator, fictional `routine` demo: skip the due Testosterone row and the later Magnesium row, Undo on each, dark and light. Screens: `design/screens/257`–`259`.

## 2026-12-01 — Archive an entry; Skip for today made bold

The founder wanted to stop a blend for a while, keep its whole history, and switch to a single peptide, but the entry screen only offered Delete. He asked for "a nice bold red ARCHIVE button", and for Skip for today to stand out more.

- **Archive:** a full-width, bold red **ARCHIVE** button (`Theme.archiveRed`, white text 6.6:1) above Delete on an entry's screen. This is the one red in the app, chosen by the founder, and used only here: it marks a big step, never a value or a verdict. It asks first: "It stops from today: nothing is due and no reminders. Every dose stays in your record, and it moves to Archived on Protocols. You can restore it any time."
- **What archiving does:** a new plan revision with a pause from today and `archivedOn` set (a new optional field on `Plan`; older plans decode as active, no schema change). Paused days are never due, reminded or counted as not logged, so nothing after today shows as missing. The star is removed; the reminder switch is kept for a restore.
- **Where it goes:** off Home (Today, This week, the headline count) and off Protocols' My stack. A new **Archived** card on Protocols lists it with "Archived Dec 1, 2026". Its doses stay everywhere history is shown (Recent doses, the timeline, Your record, search, backups).
- **Archived entry screen:** a banner "Archived Dec 1, 2026 · Stopped and set aside. Every dose before then is kept here. Nothing is due and no reminders are sent." with **Restore**, in place of Next scheduled. Restore resumes it from today; the archived days stay paused, so they never turn into gaps.
- **Fixed in passing:** two plan revisions saved in the same second (archive, then restore) could sort the wrong way; a revision is now always saved at least a second after the one it replaces.
- **Skip for today, bolder:** now a filled amber button (`Theme.due`, the app's "waiting" colour) with a skip icon and bold text, 5.9:1 light and 9.6:1 dark. Still not red: red stays for Archive.
- **Checked:** 502 engine tests (2 new). Simulator, fictional `routine` demo, dark: archive Sample Peptide 2, Home and My stack without it, the Archived card, the archived screen, Restore back into the stack; Skip for today in dark and light. Screens: `design/screens/260`–`264`. Not checked: archive on the founder's own blend on his phone.

## 2026-12-01 — What ALBERT reads: a look every 90 days

The founder saw iOS ask whether another tracker should keep reading Health data, and asked for something like it in ALBERT. That pop-up belongs to iOS: no app can show or schedule it, and iOS may show it for ALBERT on its own. Founder decision: ALBERT adds its own quiet check.

- **When:** every 90 days while ALBERT imports from Apple Health (connected, at least one category on). Never in the first 90 days after connecting, never while tracking is paused, never as a notification. Someone connected before this existed is counted from their first launch of this version, so nobody sees it at once.
- **Where:** a card at the top of Data, never Home. "What ALBERT reads · From Apple Health, read-only, kept on this iPhone. A look every 90 days, so nothing is read that you have forgotten about."
- **What it lists:** each category ALBERT asks for, with what actually arrived: "Weight · 4 records in the last 30 days · newest Dec 1", or "Nothing received in the last 30 days". iOS does not tell apps which categories were allowed, and the footer says so instead of guessing.
- **Answers:** **Looks right** (hides it for 90 days), **Change in Settings** (opens ALBERT's settings; the footer says "choose Health, then ALBERT"), **Stop importing** (asks first; stops reading, keeps what was already imported until cleared in Connected Sources).
- **Checked:** 504 engine tests (2 new). Simulator, debug sample Health records, connected over 90 days ago: the card in dark and light, Looks right hiding it. Screen: `design/screens/265`. Not checked: Change in Settings on a device, and the card appearing on its own after 90 real days.

## 2026-12-03 — Body notes: symptoms only

The founder found Water and Bowel movements took up the Body notes screen and wanted them gone: bowel habits are covered by the Constipation and Diarrhea chips under Symptoms & discomfort, and water is not needed. Founder decision: remove water entirely and drop the separate bowel tracker.

- **Body notes now:** only Symptoms & discomfort (the named areas, the common-ones chips, stretches). Footer examples now include "Constipation".
- **Add menu:** one item, "Note a symptom", instead of the Body notes submenu.
- **Progress row and Data toggle:** "Symptoms and discomfort. Private, and only here."
- **Existing records kept:** the water and bowel tables stay in the schema (no migration), still travel in backups and are still erased by Delete everything, so nothing anyone logged before is lost. Nothing in the app shows or adds them now. The water and bowel screens and demo records are removed; the core rules and their tests stay for the backup format.
- **Supersedes** the Water and Bowel movements parts of "Body notes" (2026-11-30).
- **Checked:** 504 engine tests. Simulator, fictional `bodynotes` demo, dark: the Add menu and the Body notes screen. Screen: `design/screens/266`.

## 2026-12-03 — Worth watching shows both weight averages

The founder read a "weight down" sentence and felt weight had gone up. The arithmetic matched the record: two early weigh-ins well above the rest set the first week's average, while another tracker's weigh-ins never reached ALBERT. Founder decision: put both numbers in the sentence so a wrong entry stands out at a glance.

- **Now reads:** "Weight down 6 lb over the last 28 days: 250 → 244 lb, first week to last." (fictional values, as in the tests) Same rule, same both-ways wording; the detail sheet still lists every weigh-in with its source.
- **Checked:** 504 engine tests (two sentences updated). Not checked on screen: the longer sentence on the Home card.

## 2026-12-03 — Entry notes, found by Ask ALBERT

The founder wanted a place on each peptide's screen to write anything ("running low, reorder", "reconstituted with this much BAC water"), and wanted Ask ALBERT, by voice or text, to find it: "How much BAC water did I reconstitute with last time?"

- **Where:** a Notes card on every entry's screen, just under Next scheduled (or the Archived banner). "Add a note" opens a sheet; notes show newest first with their date; tap one to edit or delete. Placeholder: "e.g. Reconstituted with 2 mL BAC water."
- **Records:** a new `EntryNote` (entry, text, written, edited): schema V16, lightweight migration, nothing existing changes. Kept exactly as written. Travel in backups (`extras.entryNotes`, only with their entry, never twice), go with the entry when it is deleted, erased by Delete everything.
- **Ask ALBERT:** when nothing in the record answers a question, ALBERT looks through the notes by their words (simple word matching on this iPhone, no model, no network) and reads the best match back **verbatim, with its entry and date**: "Your note on Sample Peptide 2, Dec 3, 2026: “Reconstituted new 10 mg vial with 2 mL BAC water”". Up to two more matching notes are named. Naming an entry keeps the search to its notes. Ties go to the newest note.
- **Librarian, not oracle:** ALBERT never pulls a number out of a note, never calculates a dose or concentration from it, and never reasons about it; it reads the note back and says where it lives. Record answers (doses, labs, weights) still come first; a judgment question still fails closed.
- **Checked:** 510 engine tests (6 new). Simulator, fictional demo, dark: add a note on Sample Peptide 2, ask the BAC water question, the note read back. Screens: `design/screens/267`–`269`. Not checked: asking by voice on a device.

## 2026-12-04 — Talk in Ask ALBERT

The founder liked the "Talk" pill in another assistant app and asked for it in ALBERT. Ask ALBERT already had a mic that fills the box and waits for the person to check the words.

- **What it is:** a **Talk** pill (waveform icon) in the Ask ALBERT composer, between "On this iPhone" and the mic. Tap it and ask out loud; when you stop speaking (the same short silence the mic uses) ALBERT asks the question at once and **reads the answer aloud**, even with read-aloud off. While listening it reads "Stop". The mic keeps its old behaviour: dictate into the box and check before sending.
- **Why auto-send is fine here:** Ask ALBERT only reads the record; nothing is saved or changed, and the question as heard is shown above the answer, so a misheard word is visible.
- **Privacy:** unchanged: on-device speech recognition only, nothing sent anywhere. No permission prompt is new; Talk uses the mic's existing ones.
- **Look:** a high-contrast filled pill (near-black in light mode, near-white in dark), one per screen. Only on Ask ALBERT, not the Your Record search bar.
- **Checked:** app build; the pill in the simulator, dark and light (`design/screens/270`, `271`). Not checked: actually talking to it, which needs a real iPhone's microphone.

## 2026-12-04 — Conversational capture in Ask ALBERT

An outside product review (run by the founder) proposed making Ask ALBERT capture entries as well as answer questions: say or type "log 2.5 mg Sample Peptide 2, left thigh, this morning" and have ALBERT draft the entry. Checked against `docs/pil-guardrails.md`: capture is the Allowed column's "offer to extract and confirm", and the mandatory confirmation gate already exists — the log sheet.

- **What it is:** a log statement in Ask ALBERT ("log/took/injected … <entry>", "feeling mild nausea, started yesterday") is read by `AskCapture`, a deterministic parser in the engine — no model, no network, the same words give the same draft. ALBERT replies "Here's what I heard: …" and opens the **same sheet every log already goes through** (the dose sheet, or the body-note sheet), prefilled with only what was said. Amount, unit, site, time words ("this morning" → 8:00, shown for correction), severity and "started yesterday" are read; anything not said starts from the entry's usual values, and the draft says so.
- **Nothing is saved until the person taps Log.** Closing the sheet answers "Nothing was saved." Saving answers with a receipt — "Logged. Sample Peptide 2 · 2.5 mg · Left thigh · Dec 4, 2026 at 8:00 AM." — whose source opens the record, like any answer.
- **Fail closed:** a question is never read as a capture (question words, or a question mark, always answer from the record); words that name nothing the person tracks draft nothing; words that fit two entries ask which was meant and guess neither. A capture draft holds only the person's words; ALBERT still never advises, and a judgment question still fails closed.
- **Pause:** capture stays available while tracking is paused. The review proposed blocking it; ALBERT's own Pause rule ("you can still log anything") wins.
- **Scope:** peptide and hormone doses, and body notes. Supplements and weights still log from their own screens.
- **Checked:** 527 engine tests (17 new, `AskCaptureTests`: questions never capture, ambiguity asks, drafts hold only what was said, units normalised, an amount is never read as a clock time). Simulator, fictional demo, dark: a full dose statement drafted, confirmed and answered back with its source; a symptom statement prefilled Nausea · Mild · since yesterday; Cancel answered "Nothing was saved." Screens: `design/screens/272`–`274`. Not checked: saying it by voice on a device.

## 2026-12-04 — Ask ALBERT: body notes, notes on an entry, and a plain decline

A second pass from the same outside product review asked for capture and retrieval to cover symptoms and reconstitution notes, a clean "no record" answer, proof that ALBERT never invents or advises, and measured speed. It said to stay with structured data and add no model unless the structured path was clearly not enough. It was enough; no model was added.

- **Body notes are answered:** "Show me the nausea notes from the last 10 days" lists the person's own body notes on that area in that period, newest first, as entered: "1 Nausea note · Last 10 days." / "Since Dec 3 · 2 days so far · Mild" / "As you entered them, in Body notes under Nausea." Only areas the person has noted are matched. None in the period says so and names the newest one; an area never noted is never invented ("I don't have a confirmed record for that.").
- **"The last 10 days" is a period.** "Last" used to be read as "the latest one"; "(the) last/past N days/weeks" is now read as a period first.
- **A bare symptom is a statement:** "Mild nausea starting yesterday" (a strength or a start, no lead word) drafts a body note. A bare name ("nausea") stays a question.
- **Notes on an entry are captured:** "Reconstituted Sample Peptide 2 with 2 mL BAC water", "Used the same BAC water as last time for the Sample Peptide 2 reconstitution" open the entry's note sheet with the person's words, kept as said. A reconstitution amount is never read as a dose. "Same as last time" stays those words: ALBERT resolves nothing and works nothing out. Saved only on the person's tap; the receipt reads the note back with its entry and date.
- **A plain decline:** a question that asks for a verdict or for what to do ("Should I raise my Sample Peptide 2 dose") now opens with "I read your record back. I don't judge it or say what to do.", then shows what the record holds. Before, it showed the records without saying so.
- **Speed:** the app answers 13–22 ms after send on the demo record (116 records). On 6,000 records and 600 body notes the slowest answer is under 0.1 s and a capture draft under 1 ms (debug build), held by a test. One slow path was found and fixed: title matching ran inside the sort (about 1 s on 6,000 records); each title is now scored once.
- **Limits:** supplements and weights are not captured by voice; spelled-out numbers are not read; body-note answers give dates in their lines but have no tappable source row.
- **Checked:** 539 engine tests (12 new: notes kept as said, a reconstitution amount never a dose, body notes by period, nothing invented, judgment never answered from notes, no answer carries advice words, advice declined first, the latency bound). Simulator, fictional demo, dark: symptom capture and receipt, the nausea-notes answer, a reconstitution note saved and read back, a no-record answer, the decline. Screens: `design/screens/275`, `276`. Not checked: saying it by voice on a device.

## 2026-12-07 — Saved amount that no longer matches the entries

The founder had moved one supplement to a smaller amount and was retyping it on every log, while the saved amount (shown on Home and prefilled in the sheet) still said the old one. He asked for ALBERT to notice and ask whether to change the saved amount or leave it.

- **What it is:** when the newest 3 or more entries of a supplement or medication in a row all hold one amount and unit, span more than one day, and differ from the item's saved amount, its log sheet opens with a "Saved amount" section: "Your last 3 entries were 100 mg, since Dec 4. The saved amount is 200 mg." and two choices, **Save 100 mg as the amount** and **Keep 200 mg**. Saving changes only the item's saved amount (and this sheet's amount, if untouched); earlier entries are unchanged. Keep is remembered for that amount, so the same run is never asked about twice.
- **Guardrails:** `docs/pil-guardrails.md` forbids suggesting dose adjustments. This does not suggest one: the person has already changed what they take, and ALBERT shows both facts and asks which the saved default should say. Both choices have the same colour and weight, neither is pre-selected, and no word judges either amount. Nothing changes until the person taps.
- **Fail closed:** fewer than 3 entries in a row, mixed amounts, an entry with no amount, or 3 entries on one day ask nothing. Units compare in one spelling ("Mg" = "mg"); a different unit is a different amount.
- **Scope:** Supplements & Medications only. Peptide and hormone plans keep their own revision history and are not offered this; that would need its own decision.
- **Checked:** 548 engine tests (9 new, `AmountDriftTests`). Simulator, fictional demo case `drift` (Magnesium logged at 100 mg for three days against a saved 200 mg), dark: the question, Save, and Home showing the new amount. Screens: `design/screens/277`, `278`. Not checked: the Keep choice on screen (covered by its key test only).

## 2026-12-08 — Past body readings from a file

The founder had a few years of body-composition scans in a scanner's own app and asked to bring them in. ALBERT now takes a CSV file of past readings, shows every reading it found, and adds only the ones the person ticks.

- **What it is:** Data › Records › **Bring in past readings (CSV)**. One reading per row: `date,time,kind,value,unit,device` (`time` and `device` optional). Kinds are weight, body fat %, skeletal muscle mass, and the body-composition markers ALBERT already keeps from scans (body fat mass, lean body mass, total body water, visceral fat level, BMI as printed, and the rest of that group). Example: `design/samples/past-readings-example.csv` (fictional).
- **The confirmation gate holds:** the review lists every reading under its day with nothing ticked; "Tick all" is there but must be tapped. Readings whose kind, day, value and unit are already in the record are marked "Already in your record" and can't be ticked. Done offers Undo, which removes the readings and the kept file.
- **Every number points back:** the file is kept under Records as an attachment. Each reading stores `<file>, line N: <the row as written>` as its source, the device as its provider, and the time if the file gave one (else noon), never later than now.
- **No judgment:** values are kept exactly as written. Rows are refused only when they can't be a reading: not a real date, a date after today, a kind ALBERT can't keep, a unit that kind isn't kept in, or a number outside what any scan prints (a typo). Refused rows are listed under "Not brought in" with the reason and the row. A scanner's own words about a value (above average, balanced) have no column and are never brought in.
- **Files app:** the app's Documents folder now shows in Files (On My iPhone › ALBERT), so a file can be dropped there and picked.
- **Limits:** a kind the catalog doesn't hold (segmental readings, energy in kJ) is refused rather than converted. Two rows for the same kind on the same day: the second is refused, since the record keeps one reading per kind per scan day.
- **Checked:** 557 engine tests (9 new, `ReadingsFileTests`: rows read as written, columns in any order, unreadable files, refused rows with reasons and no judgment words, same-day repeats, quoted fields, kind names, already-recorded matching). Simulator, fictional sample, dark: review, Tick all, "Not brought in", Add, the stored rows with their source lines, and a second import showing every row already in the record. Screens: `design/screens/279`–`282`. Not checked: picking the file through the Files sheet (the check opened it with a debug launch flag).

## 2026-12-09 — Ask: skips read correctly; pause one supplement; bottle count

- The founder asked "how many days have I been skipping <item>?" and got "There's no <item> in your record", then a suggestion of the same name. The question words ("days", "skipping") were kept as search terms, so nothing matched.
  - "Skipping", "been off" and "been off of" now mean the skips recorded for the item. "Days", "day", "times" and "long" are no longer search terms.
  - A count of skips for one item also says when its last dose was logged and how many skips came after it. Example: "8 skips. Your last Sample Peptide 2 dose logged was Dec 1, 2026. Since then: 8 skips, the newest Dec 9, 2026."
  - When a named item is in the record but nothing answers the whole question, the reply says the record has it. It never says the item is missing.
- The founder ran out of a supplement and didn't want to tap Skip every day until a new bottle came. Two additions, both asked for:
  - **Pause.** Any supplement or medication can be paused from its edit screen, with an optional note (default "Out of it"). While paused it isn't due on Home and paused days are never counted as skipped or not recorded. It can still be logged. Resume works from the edit screen or from the "Paused" list in the Home card. Resuming on the day it was paused removes the pause; otherwise the pause keeps its dates, so the record shows when it was off.
  - **Bottle count.** The person enters what a bottle holds (for example 90 capsules) and when it was opened. ALBERT subtracts the entries logged since then in the same unit and shows what's left. The pace is the average a day over the last 14 full days (or since opening, if shorter). Entries with no amount or another unit are counted as "not counted", never guessed.
  - A note on Home appears only when the person chose a number of days (Never, 3, 5, 7, 10 or 14): "<Name>: about N days left by your entries." It is arithmetic from the record. It never says low, never suggests reordering, buying or changing an amount.
  - A new bottle closes the previous one. To correct a count, start a new bottle with what's actually left.
- Storage: schema V17 adds two tables (pauses, bottles) beside the existing records; nothing existing changes. Both travel in backups and come in only with their item. A bottle whose amount can't be read is refused.
- Checked in the simulator with the fictional "supply" demo: Home count excludes a paused item; the bottle note shows and clears; Pause, Resume (editor and Home), the notice picker and New bottle all work. Engine: 571 tests.
- Not checked: supplement reminders (there are none yet), and how a pause reads in the visit packet and Ask. Ask doesn't mention pauses yet.
- Follow-up the same day: the founder looked for Pause on the entry screen, not the item. "Pause for now" now also sits on the Log and Edit entry sheet, under Remove from record; once paused, the same spot shows "Paused since …" with Resume. Pausing from a new Log closes the sheet without logging. Checked in the simulator (screen 287).

## 2026-12-17 — Vial count and syringe units

An outside product review of tracker apps found vial inventory was the feature users praise most, and that people still juggle "spreadsheets and random calculators" to turn a dose into mL and syringe units. The founder asked for it.

- **What it is:** a Vial card on every active peptide or hormone's screen. The person enters what's in a vial and in how much liquid, in one of two ways:
  - a powder they mixed: the amount in the vial (mg, mcg or IU) and the water they added;
  - a ready-made liquid: the strength per mL and the mL in the vial.
  It also takes when it was mixed or opened, and an optional lot. Tapping the strength edits it; New vial closes the previous one and starts the count again.
- **Count:** ALBERT subtracts the doses logged since the vial was mixed, converted to the vial's unit. Doses can be logged in mcg, mg, IU (only against an IU vial), mL or syringe units. Entries that can't be tied to the vial (no amount, pills, IU against a mg vial) are counted as "not counted", never guessed. The card says "About 2.5 mg left (1 mL) by your entries since …" and "At your last logged dose of 250 mcg, that's about 10 doses."
- **Syringe units:** the card and the Log/Edit entry sheet show the dose the other ways, live as it's typed: "250 mcg is 0.1 mL, 10 units on a U-100 syringe, by your vial entry of 5 mg in 2 mL." mL keeps three places so it always agrees with the units beside it.
- **Librarian, not oracle:** the 2026-11-28 units decision kept syringe units apart from mass; the code noted that joining them "would need a concentration the person enters and reviews." This is that entry. The strength comes only from the vial entry, which shows the result under "Check before saving" before Save. It is never read out of a note. ALBERT converts the amount the person typed; it never suggests a dose, a volume, a syringe or when to mix a new vial. No words like low, reorder or should.
- **Home:** a note under the week strip only when the person chose a number of doses (Never, 2, 3, 5, 7 or 10): "<Name>: about N doses left in the vial by your entries." Archived entries say nothing.
- **Storage:** schema V18 adds a vials table beside the existing records; nothing existing changes. Vials travel in backups and come in only with their entry. A vial with no amount or no liquid is refused. Deleting an entry or erasing everything removes its vials.
- **Checked:** 583 engine tests (12 new, `VialMathTests` and `VialBackupTests`: mL and units both ways, ready-made strength, units never guessed, count since mixing, doses logged in mL and units, more drawn than held, the Home note threshold, easier-unit display, three-place mL, no advice words, backups). Simulator, fictional demo case `supply` (Sample Peptide 2, 5 mg in 2 mL, mixed 16 days ago), dark: the Home note, the Vial card, New vial with Check before saving, the count starting again, and the Log sheet's line updating as the amount changes. Screens: `design/screens/288`–`290`.
- **Not checked:** the ready-made liquid path on screen (covered by its tests), on the founder's phone, VoiceOver reading of the card, and Ask ALBERT, which doesn't answer vial questions yet.

## 2026-12-19 — Where I buy it: the person's own link

The founder was out of two supplements and asked for an "out of product / time to reorder" step, with a place to keep their own link to buy more.

- **What it is:** a "Where I buy it" section on each supplement or medication's edit screen. The person pastes their own link (a reorder page, the brand's site) and an optional label ("Example Shop"). It's kept like a note.
- **Where it shows:** a "Buy again · <label or site>" button that opens the link in Safari:
  - on the Log/Edit entry sheet, above Pause for now (and above Resume once paused);
  - on Home's Paused list, beside Resume;
  - under the bottle note on Home, which still appears only at the number of days the person chose.
- **Librarian, not oracle:** the link is the person's, never ALBERT's. ALBERT never picks or suggests a store, never adds a link, takes no referral or affiliate money, and never says when to buy: no "time to reorder", no "low". The words beside the button stay factual ("about 4 days left by your entries", "Paused since …"). "Out of product" is the existing Pause (default note "Out of it").
- **Only web pages:** a typed address gains https://. Anything that isn't an ordinary http(s) web page (javascript:, file:, mail or phone links, no real host, spaces) is refused with "That doesn't look like a web address", and Save stays off. Opening a link hands it to Safari; nothing else leaves the iPhone.
- **Not done, on purpose:** connecting a store account. Online stores offer no way for an app to read or place a person's own orders without sending their login through the app maker's server, which would break "nothing leaves this iPhone." The saved reorder link gets to the same page in one tap. Links on peptides and hormones are left out for now: a link to a peptide seller could draw App Store review attention, so that is the founder's call before submission.
- **Storage:** schema V19 adds a links table beside the existing records; nothing existing changes. Links travel in backups and come in only with their item, never over a link already kept here for that item; one that isn't a web page is left out rather than refusing the backup. Deleting an item or erasing everything removes its link.
- **Checked:** 588 engine tests (5 new, `BuyLinkTests`: pasted addresses, refused schemes and hosts, the button's words, backups, no advice words). Simulator, fictional demo case `supply`, dark: the button under the bottle note, beside Resume on a paused item, opening Safari, adding a link on the edit screen (a bad address refused, then saved with https:// added), and the button on the Log sheet. Screens: `design/screens/291`–`294`.
- **Not checked:** on the founder's phone, and opening a link that goes to a store's own app (Safari hands it over when the store allows it).

## 2026-12-20 — Home leads with weight; a bolder dark look

The founder compared Home with a weight-loss app they use and asked for that order and more energy: "make it pop".

- **New order:** greeting (now large), today's line, a current-weight card, a compact weight chart with 1M / 3M / 6M / 1Y / All (the choice is remembered), the Today doses card, then small tiles for body fat, muscle and distance to goal, then Supplements & Medications and Your Record. This replaces the 2026-11 rule that weight lives on Progress only; Home still never connects a weight change to anything in the stack.
- **Greeting fix:** "All set for today" could appear above "Four left today", because the adaptive greeting counted protocols only. It now uses the same count as the line under it, protocols and the scheduled routine together.
- **Look:** dark mode moves to a true-black canvas with lifted cards and a brighter accent; the weight card is a fixed deep-blue-to-violet wash with white ink (it never changes with the number); the chart line and range buttons are an electric blue; display type is rounded and heavy instead of serif. Light mode keeps the paper canvas.
- **Kept out on purpose (librarian, not oracle):** no red for weight up or green for down — direction is an arrow and words in one colour; no BMI tile or category label; the goal tile says "lb from goal", not "to lose". Tile colours name the series (gold body fat, purple muscle), never a verdict.
- **Sparse data:** with fewer than 20 weigh-ins in the range the line runs through the weigh-ins themselves; a 7-day average between a few points bent into shapes the record doesn't contain.
- **Checked:** simulator, fictional demo case `supply`, dark (screens `design/screens/295`–`296`); installed on the founder's phone. **Not checked:** light mode, accessibility text sizes on the new cards, and other screens under the rounded display face.

## 2026-12-21 — Growth guardrails

The founder loosened the November guardrails so ALBERT can grow, and approved each change one by one. `docs/pil-guardrails.md` now holds the new set; this entry records why.

- **Data (loose on promises, hard on honesty):** accounts, cloud sync, a web dashboard and sharing are allowed, and ALBERT stops promising that data stays on the phone. What stays hard: a truthful privacy label and policy, no health data to advertisers or brokers, a clear yes before anything goes to an outside AI, and breach reporting.
- **Numbers (loose):** the lab's own printed range and flag may sit beside a value, always with its source; bolder charts, goal progress and celebrating the person's own logging are allowed. ALBERT still never invents a range or verdict.
- **Dose advice (hard inside ALBERT, loose through the person's own AI):** the founder chose a hybrid. Record questions stay inside ALBERT. "What should I do?" questions go through "Ask my AI" (working name), which hands a sourced summary to whichever AI app the person uses; the answer stays there. ALBERT never shows a dose answer, because App Store guideline 1.4.1 limits dosage calculators to approved bodies. A built-in chat was turned down for that reason and because ALBERT would pay for every question.
- **Growth features (loose):** share cards, referrals, logging streaks, effort-only coaching greetings and a creator program, with ads checked against the dose-advice guardrail.
- **Unchanged:** the confirmation gate, a source for every number, and failing closed.
- **Nothing in the app changed yet.** The existing tests still enforce the November rules; each is replaced by the feature that loosens it (the table in `docs/pil-guardrails.md` maps them). The "stays on your device" lines in `README.md`, `release/review-notes.md` and `release/pilot/tester-kit.md` are still true of the current build and change when sync or sharing ships.
