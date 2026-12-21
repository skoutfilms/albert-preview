# Ask ALBERT: a conversation with your own record

A read-only prototype of the conversational librarian (the brief came from an AI research assistant, building on an earlier Codex brief). ALBERT answers only from the person's confirmed record, says where every answer came from, and never interprets, advises or predicts.

## What was already there (diagnostic, 2026-11-24)

**Solid and reused:**
- **`RecordQuery`** (Your Record's question reader): latest, earliest, count, compare and summary questions; periods ("since September", "the 30 days after I started…"); setting aside unknown words; refusing to judge.
- **`PeptideNames`:** nicknames ("Reta", "Wolverine", "copper"), ambiguity, and the "Did you mean…?" choices with narrowing to one entry (`RecordQuery.entry`).
- **The confirmation gate.** A value read from a document becomes a record only after the person ticks it in Review values. Until then the record holds only the file, which is never spoken or shown as a value (`SpokenAnswer`).
- **Voice:** on-device speech recognition (`Listener`, `requiresOnDeviceRecognition`), read-aloud with the best installed voice (`Speaker`, `VoiceCatalog`), and the "Ask ALBERT" Siri shortcut.
- **Sources:** every record knows its source (document, entered by hand, or logged), and opens to its own screen.

**Missing before this pass:**
- a conversation thread;
- follow-up questions;
- fixing a misheard transcript before it is searched (spoken questions were sent as soon as listening stopped);
- written answers (only spoken sentences existed);
- "what's due today?", because plans live outside the record.

**Hard dependency:** name resolution, which was solved in the previous pass.

## What was built

- **`AskEngine`** (AlbertCore, 12 tests) answers a question, or a follow-up to the previous turn:
  - **Latest / earliest:** "Your most recent total testosterone is 640 ng/dL." with the date and source. Doses read "Your most recent Tesamorelin dose was 2 mg in the left thigh."
  - **Follow-ups:**
    - "and the time before that?" gives the record before each one just answered, across all time, and says "That's the earliest one in your record." when there is none.
    - "what about free testosterone?" asks the same kind of question about a new subject, keeping the period.
    - "show me the sources" lists the records behind the last answer.
  - **"What's due today?"** answers from today's plans (passed in by the app): what's due, at what time, and what's already logged.
  - **Counts, comparisons and lists:** counts, arithmetic-only comparisons ("204 lb on Sep 1, then 199.2 lb on Nov 22 (−4.8 lb)"), and the newest five sources, with "See all in Your Record".
  - **Honest gaps:** "There's no BPC-157 in your record."; "I don't have a confirmed record for that."; "Nothing confirmed in your record answers that yet." when only an unconfirmed file matches.
  - **"Did you mean…?"** appears when a nickname fits several entries, and a tap narrows the question to the one chosen.
- **The Ask ALBERT screen** opens from Home's search button and from Siri. It has:
  - the thread of questions and answer cards;
  - tappable sources;
  - read-aloud on each answer, with a speaker toggle in the toolbar to read every answer automatically (Siri always reads);
  - suggested first questions;
  - a link to Your Record.
- **Transcript review.** A spoken question now stays in the box with "Check the words, then send. Tap the text to fix a name." It is never sent before the person has seen it. (Siri's path still answers straight away, because the person heard Siri repeat the question.)

## Proofs

| Check | How |
|---|---|
| An unconfirmed document value never becomes an answer | `AskTests.anUnconfirmedDocumentValueNeverBecomesAnAnswer`: a lab photo whose values were never confirmed gives "Nothing confirmed…", names the file only, and has no measured source |
| A misheard name, corrected | `AskTests.aMisheardNameCorrectedByTheUser`: "read a true tide" finds nothing; corrected to "reta true tide" it finds the dose |
| No judgment words | `AskTests.noAnswerJudges` |
| Speed | `AskTests.answersAreFast`: 5,000 doses answered well under 0.5 s on the Mac; deterministic, with no model and no network |

## Device reality (iPhone 14 Pro Max, no Apple Intelligence)

**Works today:**
- typed questions;
- on-device speech recognition for English;
- read-aloud with Enhanced, Premium or Personal Voice voices once downloaded;
- the Siri phrase "Ask ALBERT".

**Not used:**
- **Apple's on-device Foundation Models** need Apple Intelligence hardware (iPhone 15 Pro or later), so they are not available on this phone. The prototype is deliberately deterministic and doesn't need them.
- **Wake word.** iOS doesn't allow an always-on third-party wake word; "Hey Siri, ask ALBERT…" is the hands-free path.

**Still to check on the phone:** speech accuracy for peptide names spoken aloud, transcript fixing with the real keyboard, and the Premium voice.

## Out of scope

Logging by voice, multi-turn memory beyond the last answer, wake word, cloud anything.

## Appendix: an optional cloud voice (proposal only, not built)

For a future premium tier, if on-device voices aren't good enough:

- **Consent:** off by default. A clear switch ("Use a cloud voice for answers") explains that the *answer text* (not the record, not the question audio) is sent to a named speech provider. A cloud badge shows on every answer spoken that way.
- **Data flow:** the iPhone composes the answer on the device as today, sends only the answer sentences over TLS to the provider's text-to-speech endpoint, and plays the returned audio. Nothing is stored on any server we run. The provider is chosen for a no-retention, no-training setting.
- **Credentials:** never ship a provider key in the app. A small relay of our own holds the key, rate-limits per device, and forwards text only. It keeps no logs of content.
- **Controls:** a monthly cap per person, a fallback to the on-device voice when the cap is reached or the network is off, and one switch to turn it all off.
- **Cost:** billed per character of answer text. Answers are short (about 100–200 characters), so cost scales with how many answers are spoken. Price it from the chosen provider's current rate card before deciding; no figure is assumed here.

---

## Hardening pass (2026-11-24, second brief)

### Diagnostic

**Solid:** retrieval through `RecordQuery`; nicknames and "Did you mean…?"; sources on every answer; "and the time before that?", "what about…", "show me the sources"; and the file-is-never-a-value rule.

**Where latency was:**
- the listener waited 1.6 s of silence before stopping;
- the audio session was switched to playback on every answer, even when already set;
- the first sentence had a 50 ms lead-in;
- Siri's question waited 400 ms before asking.

Retrieval itself was never the slow part.

**Transcript correction:**
- *Ask ALBERT* already held a spoken question in the box.
- *Your Record* still sent a spoken question as soon as listening stopped.
- A sent question could only be fixed by retyping it.

**Gaps:** a name with nothing in the record said so, but offered no way forward.

**Leak paths checked:**
- Values read from a document exist only in the Review values screen until ticked, so `RecordBuilder` never sees them.
- The only document-backed records are confirmed `LabValue`s and weigh-ins with a `WeightSource`.
- A file on its own is a `.document` item with no measure, and `SpokenAnswer` refuses to read it as a value.
- No path found.

### Changes

- **Transcript first, everywhere.**
  - A spoken question waits in the box in both Ask ALBERT and Your Record, outlined in the accent, with "Check the words, then tap the arrow. Tap the text to fix a name." Nothing is searched until the person sends it.
  - **Tapping any earlier question** puts it back in the box to fix and ask again.
- **Push-to-talk stays the only voice path:** the mic button starts listening, a short silence or the stop button ends it, and nothing listens otherwise.
- **The next useful step when data is missing:**
  - "The closest name in your record is Wolverine." offered as a chip, for typos and mishearings ("wolvrine", "tesamorlin"). The match uses the same start, or one or two letters different. It is never assumed.
  - "Browse your record" appears under every no-data answer.
- **Faster:** the silence wait is 1.2 s, the audio session is switched only when needed, there's no lead-in, and Siri's question is asked after 150 ms.

### Latency (simulator, iPhone 18 Pro, 116 fictional records, debug build)

| Step | First question | Later questions |
|---|---|---|
| Send → answer on screen | 135 ms | 36 ms |
| … of which gathering the record | 4 ms | 3 ms |
| Answer → first spoken word | 152 ms | 50 ms |
| End of speech → transcript ready to check | the 1.2 s silence wait | |

The first question includes one-time setup (pattern compilation). A release build on the iPhone 14 Pro Max will differ; re-measure there. The debug log prints "ALBERT timing: …" for each answer.

### Guardrails re-verified (tests)

- **An unconfirmed value never becomes an answer:** `AskTests.anUnconfirmedDocumentValueNeverBecomesAnAnswer`.
- **No judging words in answers:** `AskTests.noAnswerJudges`, plus the app-wide `GuardrailTests` scan of every string in the app, which now includes Ask ALBERT.
- **Read-only:** `AskEngine` takes the record as values and returns text. It has no access to storage, and the Ask ALBERT screen has no save path.
- **Typos offer, never guess:** `AskTests.aTypoOffersTheClosestNamesInsteadOfGuessing`, `nothingCloseMeansNoOffer`.

### Still to check on a real iPhone 14 Pro Max

- **Speech accuracy for peptide names spoken aloud.** The simulator has no microphone input. This is the check that matters most.
- Fixing the transcript with the real keyboard, and the outline and hint after speaking.
- Premium and Enhanced voices, and Personal Voice.
- The Siri phrase "Ask ALBERT".
- Latency in a release build.
- Carried over from earlier passes: Share → ALBERT, the document camera (Scan a printout), a real InBody photo, AirDrop and printing of the record packet.

## Document search (2026-11-24)

Questions about files and notes ("which report mentions…", "the note about…") now get a **May match** list of files and notes to open, never values. See `docs/document-search.md`.

