# Principals: what to keep

21 November 2026. Sources: Andrew D'Souza, "Principals" (boardy.ai/principals, reread today in full), and an AI research assistant's *ALBERT Principal Report* (same date). This note keeps what holds up against the essay and the build, and drops the rest.

## What the essay actually says

- An agent acts for someone. A principal is the one held accountable when it goes wrong. "Agents can take actions, but only principals can take responsibility."
- Four tests for an artificial principal: there is only one of it; it has goals of its own and can say no; it has something of its own to lose; it expects to be around and deal with the same people again. The essay says nearly all AI fails them today.
- Boardy is the closest example, and the essay concedes that "his company still answers for him, for now."
- Its strongest evidence is legal. In the Air Canada case the airline was held liable for what its chatbot told a customer, and the tribunal rejected the "separate legal entity" argument. Delaware's draft "AI Company" would let an AI-run entity own property and be sued, and Congress is already asking whether it would shield companies from liability. The essay's own verdict is that an AI with nothing at stake is "just an agent with a liability shield."
- The page shows no publication date. an AI research assistant's "~Nov 13" is an inference.

## Gold: keep these

1. **ALBERT is not a principal, and should never say it is.** It fails all four tests. The founder and the company are the principal. an AI research assistant says this bluntly, and the essay agrees.
2. **Everything ALBERT tells a user is the company speaking.** This is the Air Canada lesson, which an AI research assistant missed. Every receipt, "Next due", steps average and "Before that" line is a statement the company answers for. That is why receipts appear only after a successful save, and why insights state their coverage. Keep that bar for every new line of copy.
3. **ALBERT already "says no" in the one way that matters.** It refuses a stale Undo instead of overwriting a newer change. It reports "Not saved" instead of pretending, and keeps imported data from replacing manual entries. Those are the product's principled refusals. Extend this pattern; don't invent autonomy.
4. **The largest risk is continuity, not capability.** People won't keep five years of dose, site and photo history in an app whose terms a future owner can rewrite, if deleting the app is their only remedy. What builds a defence now:
   - complete, documented export
   - versioned file formats (backups and the store schema already have one)
   - a plain statement of what happens to data if ownership changes
   - staying local-first
5. **The right to correct and to leave is non-negotiable.** Any past entry can be corrected, and everything can be exported in a form another tool can read.
6. **The 90-day test is the right one.** Ten unassisted testers on fictional data make a mistake, correct it, then export. The bar: at least 8 of 10 explain where a number came from without help, and at least 8 of 10 get the export open elsewhere. If they can't recover or explain, stop adding features.
7. **Two pieces of copy worth taking:**
   - An edit receipt says what changed ("250 → 300 mcg · Left upper arm → Right abdomen"), not only the new values.
   - Corrected rows say so in Dose History and Full Journey ("Edited"), with the original one tap away.

## Drop or fix

- **The Claude Code prompt.** It names models ALBERT doesn't have (DoseLog, CorrectionRecord, a note field). Most of it is already built:
  - Already built: correction notes (`LogRevision`), receipts, Undo, "Before that", and now Revert. An immutable correction record would also conflict with Undo, which withdraws its own note.
  - Real remaining gaps: an "Edited" mark on rows; corrections in backups; the full correction list (only the latest is shown); old → new in edit receipts.
- **The source register.**
  - Missing: links and dates.
  - Wrong: "HIPAA Privacy Rule updates (HHS OCR, Nov 2026)" is uncited, and HIPAA generally doesn't cover a consumer app that isn't working for a covered entity.
  - Too vague: the builder-evidence table cites "multiple health/genomics examples" without naming any. The 23andMe bankruptcy (2025) is the case to cite, once checked against primary sources.
  - None of these claims should go to a customer or investor until checked.
- **Outdated build status.** The report says stale-Undo edge cases are still open. They have since been verified on the Doses tab (`release/promises.md`).
- **The 2031/2036 talk of cryptographic receipts and multi-party continuity.** It is speculation with no next step. Park it.
- **Gaps against the brief an AI research assistant was given.** It skips the strongest case for and against the thesis, the autonomy map, the three prototypes, and the Google Doc. Ask for them only if a decision depends on them.

## Next for the build, in order

1. Edit receipts show old → new for each changed field.
2. An "Edited" mark on corrected rows in Dose History and Full Journey, opening the record's detail.
3. Backups carry correction notes, so an exported history proves what changed and when. Today they don't, and `release/promises.md` says so.
4. A one-paragraph "If ALBERT changes hands" statement in Data, for the founder to decide and own.
5. Then the ten-person unassisted test.
