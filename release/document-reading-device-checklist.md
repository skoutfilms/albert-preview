# Document reading: iPhone checklist

For the founder, on a physical iPhone. About 20 minutes. Use your own documents only on your own phone; never send real results or screenshots of them anywhere, and don't add them to the repo.

Write a result in each box: ✅ works, ⚠️ works with a problem (say what), ❌ fails (say what you saw).

## Before you start

1. Install ALBERT on the iPhone (Xcode → your iPhone → Run).
2. Have ready: your InBody photo, your InBody PDF if you have one, your lab PDF, and a plain printed page with no numbers (a letter or a receipt).
3. In ALBERT, go to Data → Records. Everything below starts from **+ → Photo**, **+ → File** or **+ → Scan a printout**.

## A. Clean InBody photo

| # | Step | Expected | Result |
|---|---|---|---|
| A1 | Attach the InBody photo from Photos, set the date to the scan day, Save | It appears in Records with a thumbnail | |
| A2 | Open it → **Find values in this file** | Within a few seconds: Weight, Body fat, Skeletal muscle mass, each with "Read from: …" and nothing selected | |
| A3 | Compare each number with the photo (**Preview original**) | All three match; each says **Clear** | |
| A4 | Check "Measured on" | The scan date, with "Date read from: …", or your chosen date if none was printed | |
| A5 | Select Weight and Body fat, tap **Add 2 Selected to My Records** | "Added to your history" with both values; Done and Undo | |
| A6 | Tap **Done**, go to **Progress** | The weigh-in is there with a small paperclip | |
| A7 | Open that weigh-in | A "From a document" card naming the photo, with the text it was read from; tapping it opens the photo | |
| A8 | Progress | The weigh-in says it came from a document | |

## B. A fresh photo of the InBody screen (glare and stripes)

Take a new photo of the InBody screen or of any monitor showing numbers, on purpose under an overhead light.

| # | Step | Expected | Result |
|---|---|---|---|
| B1 | Attach it, **Find values** | Values found, or a "Not found in this file: …" note | |
| B2 | If something is missing or marked **Check carefully** | A "For a clearer reading" section names the cause (Bright glare, Stripes from a screen, Too dark, Out of focus) with a tip | |
| B3 | Header line | "Read on this iPhone", plus "read twice for clarity" if the first reading was weak | |
| B4 | No wrong number is ever selected for you | Every value starts unselected; check each against the photo before adding | |

## C. Blurry, tilted or sideways photo

| # | Step | Expected | Result |
|---|---|---|---|
| C1 | Photograph a printout with the phone turned sideways (landscape), attach, Find values | Values read normally; the photo is not treated as rotated | |
| C2 | Photograph it slightly tilted and a little out of focus | Values read, or a tip names "Out of focus" | |

## D. Multi-page lab PDF

| # | Step | Expected | Result |
|---|---|---|---|
| D1 | Attach the lab PDF from Files, Find values | Header says "Read pages 1–4 of N" if it has more than 4 pages | |
| D2 | Lab values | Grouped under "Lab values · <lab name>", each with "Read from: …" and the value in bold; see section H for a full lab-report check | |
| D3 | If more pages remain | A "Read pages 5–8" button reads the next batch; earlier selections are kept | |
| D4 | Tap **Keep the File as a Record** (shown when nothing was found) | Back to the file, which stays in Records with its date | |
| D5 | **Open** the PDF | The whole PDF, every page, is still there | |

## E. Document with no relevant numbers

| # | Step | Expected | Result |
|---|---|---|---|
| E1 | Photograph the plain page, attach, Find values | "No weight or body composition found" (or "I couldn't read this clearly"), never an empty screen | |
| E2 | Primary button | "Keep the File as a Record" | |

## F. Corrections, Undo and deletes

| # | Step | Expected | Result |
|---|---|---|---|
| F1 | On a review, change a number before adding | The row selects itself and says **Edited** | |
| F2 | Add it, open the weigh-in | "Read from: … (read as X, corrected to Y)" | |
| F3 | Add something, then tap **Undo** on "Added to your history" | It disappears from Progress / Records; nothing else changes | |
| F4 | Delete a weigh-in that came from a file, then Find values on that file again | The value is offered again, without "Already added from this file" | |
| F5 | Delete a file that values came from | Values stay; their card says the file was deleted | |

## G. VoiceOver quick check (2 minutes)

Settings → Accessibility → VoiceOver on (or triple-click the side button if set up).

| # | Step | Expected | Result |
|---|---|---|---|
| G1 | Swipe through the review screen | Each value reads as "Weight, 200.0 lb, Not selected"; hard-to-read values add "Hard to read; compare with the original" | |
| G2 | Double-tap a value | It reads "Selected" | |
| G3 | Add | VoiceOver announces "Added 2 values to your history" | |
| G4 | Haptics (VoiceOver off is fine) | A light tap when values are added | |

## Send back

The filled tables, plus for any ⚠️ or ❌: which document type, what the screen said, and (only if comfortable) a screenshot of the review screen with numbers covered.

## H. Your own lab report and body scan (added 2026-11-23)

Use your own documents on your own phone only. Don't write any of their values in this file.

| # | Step | Expected | Result |
|---|---|---|---|
| H1 | In **Files**, open your lab PDF → Share → **ALBERT** (or "Copy to ALBERT") | ALBERT opens on "Attach", titled with the file's name | |
| H2 | Tap **Attach** | "Review values" opens by itself and reads the file | |
| H3 | Top card | "Found N values · <lab name> · collected <date>"; the date is the collection date, not the report date | |
| H4 | Every test on the report that is in ALBERT's list | Offered, with its unit; long names that wrap on the printout (e.g. white or red blood cell count) are included | |
| H5 | "Not found on the pages read: …" | Lists only key tests that really aren't on the report | |
| H6 | A row's "Read from" line | The value is bold inside the printed row | |
| H7 | **Tick all clear values**, then untick one | The Add button counts down; nothing "Check carefully" is ever ticked for you | |
| H8 | **How ALBERT read this** | How each page was read, and a "% sure" for each value | |
| H9 | Add, then ask Your Record "my current testosterone" | The value just added, with this report as its source | |
| H10 | **+ → Scan a printout**, scan a paper InBody or lab sheet | The camera finds the page edges; the scan attaches as a PDF and reads like any file | |
| H11 | Photograph an InBody printout at an angle, on a table, in normal gym light | The header says "read twice for clarity"; How ALBERT read this says "page squared up" | |
| H12 | Compare every InBody value with the printout | Each one matches and has its unit | |

Write down any test name that is **on** the report but not offered, the name only. That's the list for the next pass. Tests outside ALBERT's 48 (sodium, BUN, the differential and so on) aren't offered by design.

## I. Finding files by what they say (added 2026-11-24)

Use your own files on your own phone only. Don't write any of their values here.

| # | Step | Expected | Result |
|---|---|---|---|
| I1 | Leave ALBERT open, unlocked, for a minute after adding a file | Nothing to see: it indexes in the background | |
| I2 | Ask ALBERT: "find the file that mentions" + a test printed on one of your reports | **May match** lists that report first, with a quoted line and "Text read from the file · not a confirmed value" | |
| I3 | Ask about a note you wrote on a file, using different words | That file, showing your note | |
| I4 | Tap a match | The real file opens | |
| I5 | "When was my last" + an entry name, and "how much do I weigh" | The usual answers, with no **May match** list | |
| I6 | "Is the" + a test + "in my report normal?" | No file list; ALBERT doesn't judge | |
| I7 | Turn on read-aloud, ask I2 again | It says how many may match and the closest title, never a number from the file | |

