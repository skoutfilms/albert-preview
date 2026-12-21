# Document search: finding files and notes by what they say

Built from the "On-Device Vector Search (Document Discovery Only)" brief, on 2026-11-24, and checked against `docs/pil-guardrails.md`. It is a discovery aid: it lists files and notes to open. It never answers with a value.

## Diagnostic: what existed, and the gap

| | Before this pass |
|---|---|
| **Files** (`RecordAttachment`) | Found only by title, original file name and the note on the file (`RecordBuilder` keywords). |
| **The text inside a file** | Never stored. It was read only during **Find values**, then thrown away. A file couldn't be found by anything printed on it. |
| **Notes** on doses, weigh-ins, supplements and check-ins | Already searchable by exact word (keywords). Not by meaning. |
| **Confirmed lab values** | Found exactly by structured search, with their source file. That stays as it is. |
| **Routing** | Every question went to structured search. A question about a file ("which report mentions…") came back "nothing confirmed", or matched only on the file's title. |

So the gap was the text on the page. "Documents that mention free testosterone" could not find a lab PDF titled "Labs Oct", and "which InBody had the note about water weight" depended on exact words.

## What was built

1. **Scope**, written at the top of `AlbertCore/Discovery.swift`. Three kinds of text are indexed:
   - **Text read from each file:** PDF text, or text recognised in a photo or scan. Labelled `fileText` and treated as *as printed, never confirmed*.
   - **The file's title and the note on it:** `fileDetails`, in the person's own words.
   - **Notes on records:** `note`.

   Confirmed values themselves are not indexed. Structured search answers those exactly.
2. **The engine (`AlbertCore`):** chunks of about 60 words with 15 overlapping, and up to 60 passages per file (about a dozen report pages). Ranking is hybrid:
   - **Keyword scoring** (BM25) carries 65% of the score. Report language is exact.
   - **Meaning** (cosine similarity of on-device sentence vectors) carries 35%. With no shared word, a passage needs a cosine of at least 0.52.
   - **Nicknames are spelled out:** "reta" also searches for "retatrutide".
   - **A named period** ("the October panel", "the summer") ranks that period's files first.
   - **Asking for "the note about…"** prefers the person's own words over the printed page.
3. **The index (`DocumentIndex`, app):**
   - **Where it lives:** one JSON file in Application Support, with file protection, excluded from iCloud backup. It's a cache that can always be rebuilt from the files and notes.
   - **When it updates:** two seconds after launch, whenever a file or note changes, and on returning to the app. Only new or changed items are read.
   - **Changes:** a renamed file keeps its read text and only the title passage is re-embedded. A removed file or note is dropped.
   - **A new embedding model** keeps all text and only remakes the vectors, so no file is read again.
   - **Locked phone:** indexing waits until the iPhone is unlocked. A file that can't be read is retried later, never indexed empty.
   - **Erase everything** deletes the index.
4. **Ask ALBERT routing (`AskEngine.reply(…, discover:)`):**
   - **Questions about a file or note** ("file", "document", "report", "receipt", "mentions", "the note about", "find the …") get a **May match** list, closest first.
   - **A question no confirmed record answers** gets the same list under the no-data answer: "One file or note may mention it." Files the answer already shows aren't listed twice.
   - **Precise questions** (doses, dates, sites, values) never reach discovery.
   - **Judgment questions** ("is the testosterone in my report normal?") never reach discovery either: any verdict or advice word keeps them out.
5. **What the person sees:**
   - **Each match shows** the title, the date, a short quoted snippet and where the text came from: "Text read from the file · not a confirmed value", "Your title or note on the file" or "Your note".
   - **Tapping a match** opens the real file or record.
   - **Read aloud** says only how many may match and the closest title and date, never a snippet.
   - **The empty state** reads "No matching documents found in your record."
   - **Home's Ask ALBERT** has a new suggestion: "Find files that mention testosterone".

## Choice of embedding and store, and what was rejected

| Option | Verdict |
|---|---|
| **Apple `NLEmbedding.sentenceEmbedding(.english)`** | **Chosen.** Part of iOS: no download, no network, nothing added to the app (+0 MB). 512 numbers per passage, about 2 ms each. Present on the iPhone 14 Pro Max (iOS 27.2.1), but not in the simulator runtime. Quality is modest: on its own it ranked a cholesterol panel above the testosterone report for "free testosterone". That's why keywords lead and meaning breaks ties. |
| `NLContextualEmbedding` (iOS 17) | Not now. It gives per-token vectors that need pooling, and its assets can require a system download. Worth a look if meaning quality becomes the bottleneck. |
| Core ML embedding model (MiniLM-style) | Rejected for this slice. About 20–90 MB added to the app, plus a tokenizer to maintain. |
| sqlite-vec, SQLiteVecKit | Rejected. A C extension can't be loaded into SwiftData's store, so it would mean a second database for what is, at most, a few thousand vectors. |
| ObjectBox | Rejected. A large dependency and a second store, for the same small scale. |
| HNSW (ProximaKit-style) | Not needed. Searching every passage takes 0–3 ms at this size. Revisit above about 20,000 passages. |
| Keyword-only (BM25) | Kept as the base, and as the fallback when the sentence model isn't available. |

**Storage:** a JSON file, not SwiftData. There's no schema migration. It's derived data, so it can be deleted and rebuilt at any time and stays out of backups. Vectors are stored as packed 32-bit numbers.

## Measurements

| What | Where | Result |
|---|---|---|
| Index 4 fictional PDFs with text and 4 notes (12 passages) | Simulator, keyword-only | 24 ms |
| One discovery search | Simulator | 0–3 ms |
| First answer after launch, discovery question | Simulator | about 85 ms, the same as a structured question |
| Later answers | Simulator | 24–63 ms |
| Sentence model load, then one passage | Mac | 75 ms, then about 2 ms |
| Index on the iPhone 14 Pro Max | Real device, 2 files | 31 passages with 512-number vectors, 99 KB |
| App size | | +0 MB (no bundled model) |
| Memory | | The index is held in memory, about 3.2 KB per passage, so 500 passages is about 1.6 MB. The sentence model belongs to iOS. |

Text recognition and embedding run off the main thread. Rendering a *scanned* PDF page before recognition still happens on the main actor, as it does for Find values. That is tens of milliseconds per page, once per file: a known follow-up if a long scanned PDF ever stutters the screen.

## Tests

`DiscoveryTests` contains 19 tests, all with fictional text:
- **Ranking:** keywords lead for report language; meaning finds a file with no shared word; notes are found, and asking for a note shows the note; nicknames are spelled out; a named period ranks first.
- **Index upkeep:** removed files are gone; read text is kept when only the title changes; a new embedding keeps the text and remakes vectors; the index saves and loads; passages overlap and are capped.
- **Routing:** questions are routed correctly.
- **The confirmed/unconfirmed boundary:** discovery never answers with a value (snippet numbers never appear in the reply or the speech); precise questions stay structured; nothing-confirmed questions offer files; a file already named isn't offered twice; judgment questions never reach discovery; the empty state.
- **The real on-device embedding:** checked on fictional text (Mac).

Engine total: **404 tests**.

## Still to check on the iPhone

- **Latency of discovery** on the phone, release build.
- **A long scanned PDF:** is indexing smooth while you use the app?
- **Real questions:** your own documents, asked in your own words ("the labs from the summer", "the InBody with the note").
