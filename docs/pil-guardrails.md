# ALBERT guardrails

Adopted 23 November 2026 and loosened for growth on 21 December 2026 (see `docs/decisions.md`, "Growth guardrails"). Every feature must satisfy them before it ships. **If a feature can't, it does not ship inside ALBERT.**

Each guardrail is marked **LOOSE** (open for growth) or **HARD** (crossing it gets the app pulled from the App Store or exposes the founder to legal risk).

## Identity

ALBERT is the person's record: the best place to keep, see and share their doses, body numbers and labs. **It never advises.** Advice, if the person wants it, comes from their own AI, outside ALBERT (guardrail 3).

## 1. Data: LOOSE on promises, HARD on honesty

**Allowed:** accounts, cloud sync and backup (on by default once built), a web dashboard, sharing with a coach or clinician, and connectors to the person's own AI. ALBERT doesn't promise that data stays on the phone.

**Hard:**
- The App Store privacy label and the privacy policy describe exactly what ALBERT does. Saying less is fine; saying something false is not.
- No health data goes to advertisers, ad SDKs or data brokers, whatever the terms say. Health apps have been fined for this even when it was disclosed in their policies.
- Data goes to an outside AI only after a clear yes from the person, at the moment it's shared (App Store guideline 5.1.2(i)).
- A breach gets reported, under the FTC's Health Breach Notification Rule.

## 2. Numbers: LOOSE

**Allowed:**
- The lab's own reference range beside a lab value, always with its source ("Lab range 10–40 · Sample July labs").
- The lab's own flag (H / L) when the report printed one.
- Bold trend charts, before-and-after comparisons and goal progress ("12 lb to goal").
- Celebrating the person's own actions: logging streaks, "30 days logged", milestones they set.

**Hard:** ALBERT never makes up its own ranges, flags or verdicts ("your testosterone is low", "you should be at X"), and never colours a number by its own opinion.

## 3. Dose advice: HARD inside ALBERT, LOOSE through the person's own AI

**Hard:** ALBERT never tells anyone how much to take, when to change a dose, or what to combine, and never shows a dose answer on its own screens. App Store guideline 1.4.1 limits dosage calculators to drug makers, hospitals, universities, pharmacies or FDA-cleared apps.

**Allowed, the hybrid:**
- **Questions about the record stay inside ALBERT**, answered by its own search with no outside AI: "What did I log last Tuesday?", "How much has my weight changed since March?"
- **"What should I do?" questions go to the person's own AI app.** "Ask my AI" (working name) turns the record (doses, dates, weights, labs, each with its source) into a summary and opens whichever AI app they use, ready to send. The answer stays in that app, under that company's rules.
- ALBERT never writes the advice question for them and never brings the answer back.
- Later: Siri and Apple Intelligence access, then direct connectors to AI apps (these need guardrail 1's sync).

**Marketing:** "your AI knows your whole protocol" and "ask your AI about your record" are fine. "AI tells you your dose" is not: ads count as evidence of what the app is for.

## 4. Growth features: LOOSE

Allowed: shareable progress cards the person chooses to post (no lab values unless they add them), referral invites, streaks and reminders that encourage logging, coaching-style greetings about the person's effort (never their health numbers), and a creator program whose claims are checked against guardrail 3.

## 5. Still hard

1. **The confirmation gate is mandatory.** No value pulled from a document is saved until the person ticks it.
2. **Every number points back to its record or document.**
3. **Fail closed.** "Not in your record" or "Ask your AI" rather than a guess.

## Process for any new feature

1. Check it against guardrails 1–5.
2. Record the decision in `docs/decisions.md`.

## How this is enforced today

These checks were written for the stricter November guardrails. Each one stays until a feature that guardrails 1–4 now allow replaces it, and that feature changes the test in the same commit.

| Rule | Where | Test | Loosened by |
|---|---|---|---|
| No ranges, flags or "optimal" values are stored | `LabCatalog` holds names and units only | `theCatalogHoldsNoRanges`, `rangesFlagsAndRatiosAreNeverRead` | Guardrail 2: the lab's own printed range and flag, with source |
| Nothing is written without a person | The reader only proposes; values are written only by Add (after ticking) or by "Log it" in hand entry | `noReadingIsEverWrittenWithoutAPerson` | Never (guardrail 5) |
| Answers are computed, not generated | Every question becomes a visible `RecordQuery` ("Read as" chips) | `FoundationQueryTests`, `LabQueryTests` | Never inside ALBERT (guardrail 3) |
| Comparisons are arithmetic only | `RecordComparison` gives a difference, or why none | `comparisonsSpeakInArithmeticOnly` | Never inside ALBERT |
| Judgment and advice questions fail closed | "Is my testosterone normal?" and "should I raise my dose?" are flagged and not answered | `judgmentAndAdviceAreNotedAndRemovedNeverAnswered`, `plainQuestionsAreNotFlagged` | Guardrail 3: the screen will also offer "Ask my AI" |
| Every number points to its source | Rows show their source; a value's detail shows the file and printed line | Checked in the simulator (`design/screens/155`, `160`, `165`) | Never (guardrail 5) |
| The app's own words never judge, advise or cheer | A scan of every string in the app for verdict, advice and cheerleading phrases | `appTextNeverJudgesOrAdvises` | Guardrails 2 and 4: cheering the person's own actions |
| Greetings never pass a verdict or name a streak | The greeting library | `noLinePassesAVerdictOrNamesAStreak` | Guardrail 4: logging streaks |
| A subject missing from the record is said to be missing | "Not confirmed in your record yet", "No “X” on record" | `anAnchorThatIsNotInTheRecordFindsNothingAndSaysSo` | Never (guardrail 5) |
