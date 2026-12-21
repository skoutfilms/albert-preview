# Body composition (Hume-aware MVP)

Built on 2026-11-25 from the "Body-Composition MVP (Hume-aware)" brief, which came with a metrics research report. Checked against `docs/pil-guardrails.md`. Screens: `design/screens/206`–`208`.

## What was inspected first (commit `213ad36`)

| Area | Files | What existed |
|---|---|---|
| Models | `Models.swift` (`BodyMeasurement`, `LabValue`, `WeightEntry`, `WeightSource`, schema V12) | Body fat % and skeletal muscle mass as `BodyMeasurement`. Lean body mass, fat mass, visceral fat level, total body water, BMR and more as body-composition `LabValue`s in `LabCatalog`. All carry a source file or "Entered by hand", plus the exact printed text. |
| Document confirmation | `Extraction.swift`, `AlbertCore/Extraction.swift`, `Labs.swift` | **Find values** already reads InBody, DEXA and Hume-style printouts. Nothing is written until the person ticks it. |
| Hand entry | `ReadingEntrySheet` | Body fat % and skeletal muscle mass, plus any catalog value. |
| Apple Health | `HealthSources.swift`, `HealthStore.swift` | Weight, steps and workouts, read-only, opt-in per type, kept in a separate cache that is never written into the record. |
| Progress | `ProgressTab.swift` | Weight only. |

So most of the model already existed. The gaps were a screen that brings it together, Apple Health body composition, recording which device a hand entry came from, and mixed-source wording in Ask ALBERT.

## What was built

- **No schema change.** Provenance is derived from what each record already holds, so existing data is untouched and no migration is needed:
  - **Source:** a document (its title), entered by hand (with the device, if named) or Apple Health (with the app or device that wrote it).
  - **Method:** the device, or the document.
  - **Unit and date:** as recorded.
  - **Estimate:** everything but weight is labelled an estimate.
  - **Confirmed:** documents only after ticking; hand entries are the person's own; Apple Health readings are labelled **Imported** and are never confirmed into the record.
- **Hand entry: "Measured with" (optional),** with one-tap choices: Hume Body Pod, InBody, DEXA scan, Smart scale, Clinic. It's kept with the number ("entered by hand · Hume Body Pod"), shown in Your Record, and searchable. Lean body mass and visceral fat level were added to the sheet's Body section.
- **Apple Health:** body fat percentage (`bodyFatPercentage`) and lean body mass (`leanBodyMass`) only. Both are opt-in in Data › Connected Sources, read-only, and kept in the separate cache. The permission text now names them. A maker's own scores (Metabolic Age, Pace of Aging, Health Score) aren't Apple Health types, so they are not read.
- **Progress › Body composition:**
  - **Latest:** for weight, body fat, lean body mass, skeletal muscle mass and visceral fat, each with its date, source, **Estimate** and **Imported** labels. A metric with no reading shows "No confirmed measurement yet".
  - **Source filter:** All, or one device.
  - **90-day charts:** weight, body fat and lean mass.
  - **Add a reading by hand.**
- **Sources are never merged.** Same source, same day: only the latest reading counts. Different sources: always separate. Each chart draws **one line per source** with its own marker and a legend, so readings from different devices are never joined.
- **Ask ALBERT** already found these values. Comparing a body-composition estimate across different sources now adds: "These are device estimates from different sources (…). Each uses its own method, so the two numbers aren't measured the same way." Apple Health imports stay out of Ask ALBERT, as weight imports already did.
- **Colour, a little pop:**

  | Series | Colour | Light | Dark |
  |---|---|---|---|
  | Weight | blue (Facebook blue, a shade deeper in light mode so it also passes as text) | `#1466D8` | `#5B9DFF` |
  | Body fat and visceral fat | purple | `#6B3FA0` | `#B69CF0` |
  | Lean and muscle mass | gold | `#8C6A0C` | `#E8C55A` |

  - **Contrast:** at least 4.2:1 on cards in light mode and 6.2:1 in dark.
  - **Never alone:** colour names a series; it is always paired with its label and line style (solid for measured, dashed for estimated). No colour means good or bad.

## Tests

- **`BodyCompositionTests`, 6 tests, fictional data:** only weight is direct; provenance strings; same-source same-day de-duplication with no cross-source merging; latest and filter; unit conversion that never converts percentages; mixed-source wording with no verdict words.
- **`everyReadingCarriesMethodThenStatus`:** each reading's two tags, and no tag wording that judges (good, optimal, normal, risk…).
- **Engine total:** 434 tests (as of the 2026-11-28 stack additions).

## Evidence

| Where | Result |
|---|---|
| **Simulator** (`-albertDemoCase body`) | Hand entries "Sample Body Pod" and a sample smart scale through the fixture Health source. Checked: the screen, the filter, per-source lines and Ask ALBERT, in dark mode. |
| **iPhone** | Installed. Hume's Apple Health output is still unverified; see the real-device section below. |

## Approved decisions (2026-11-25)

- **No schema change.** Keep building on `BodyMeasurement` and the `LabCatalog` body-composition values.
- **Visceral fat** stays as the device's "level", labelled Estimate, and is never compared across sources.
- **Age scores** (Metabolic Age, biological age, Pace of Aging and the like) are not stored or shown.
- **Apple Health** stays read-only and opt-in, for body fat % and lean body mass only.
- **Sources** are never merged, in charts or in Ask ALBERT.
- **"Measured with"** keeps its list: Hume Body Pod, InBody, DEXA scan, Smart scale, Clinic.
- **Not in scope** unless asked: segmental readings, sleep, HRV and age scores.

## Polish audit (2026-11-25)

- **Every reading on the screen** shows its value, date and source, and (since the presentation pass below) two tags: **Measured** or **Estimate**, then **Confirmed** or **Imported**.
- **Ask ALBERT's mixed-source line** states the sources and that each device uses its own method. It contains no ranking, no "better" and no interpretation (`comparingEstimatesFromDifferentSourcesSaysSo` checks for verdict words).
- **Apple Health imports never enter the record.** `RecordBuilder`, Ask ALBERT, document search and the record packet never read `HealthStore`. Records are created only by confirming a document, by hand entry, or by putting a removed entry back.

## Real-device verification: Hume → Apple Health

**Status: on hold. There is no Hume device yet.** The first real check will be an InBody PDF through Find values. The Apple Health steps below apply once a Hume (or any scale that writes to Apple Health) is in use. On 2026-11-25 the iPhone 14 Pro Max showed:

| Setting or cache | State |
|---|---|
| Apple Health | Connected |
| Imports on | Weight, steps and workouts |
| Body fat % and Lean body mass | Not on yet |
| Weights from any scale in the 30-day import window | None, although weight import is on |

So Hume is not writing weight to Apple Health right now, whether because there were no recent scans or because Hume's own Health permission is off. Only the settings and per-source counts were read from the phone, then deleted; no values.

To finish:
1. In the Hume app, check that Apple Health sharing is on (Health app › Sharing › Apps › Hume).
2. Do a Body Pod scan.
3. In ALBERT, go to Data › Connected Sources and turn on **Body fat %** and **Lean body mass**.
4. Open Progress › Body composition. Then record here which of weight, body fat % and lean body mass arrived, and the source name shown.

If nothing arrives, the Hume path for ALBERT is a screenshot or PDF with Find values, or hand entry with **Measured with: Hume Body Pod**.

## Presentation pass (2026-11-25)

Built from the "Premium Record Presentation" brief: borrow the calm, scannable presentation of the best consumer health apps, and none of their verdicts, ranges, ages or protocols. Screens: `design/screens/209`–`212`.

| Area | Change | Stayed the same |
|---|---|---|
| **Provenance tags** (`ProvenanceTag`, `BodyReading.tags`) | Every number carries two quiet tags: how it was obtained (**Measured** ● or **Estimate** ◌, the dashed circle echoing the dashed chart line), then where it stands (**Confirmed** ✓ or **Imported** ↓). Neutral ink, a glyph and a word: tags never borrow a series colour and never read as good or bad. | The rules: only weight is measured; Apple Health readings are imported, never confirmed. |
| **Body composition › Latest** | A tile overview. Weight, the one direct measurement, is a full-width hero tile with a large serif number. The four estimates sit in a 2×2 grid (one column at accessibility text sizes). Number first, then date, source and tags. A faint wash of the series colour in one corner names the metric; it never changes with the value. | Source, date and labels on every number; one reading per kind, the latest. |
| **Empty tiles** | Dashed outline, muted icon, "No confirmed measurement yet", and **Add**, which opens the hand-entry sheet on that reading. With a source filter on: "None from this source". | No placeholder number, ever. |
| **Source filter** | The selected chip is filled blue (white text in light mode, near-black in dark: 5.6:1 and 7:1). | Sources are filtered, never combined. |
| **Charts** | Imported lines are a lighter tint (75%) of the series colour, still 3:1 or more on the card in both modes. | One line, marker and legend entry per source; dashed for estimates. |
| **Progress** | Body composition is the first card: the five metrics' icons in their colours, a serif title and a soft three-colour wash. It shows no values, so no number appears without its source. The weight summary leads with a large latest value, its date and source, and its tags. | The 7-day average, change and footer wording. |
| **Your Record and Ask ALBERT** | Any body-composition value (lean mass, visceral fat, body fat and the rest of `estimateKeys`) carries the **Estimate** tag wherever its row appears. An answer's sources sit in a quiet inset with hairline dividers. | Answer wording, including the mixed-source line. |

**Not done, by design:** no ranges or "in range" colours, no scores, no age, no new metrics, no schema change, no change to confirmation or provenance rules.

## Residual risks and founder decisions

1. **The Apple Health permission text changed** ("weight, body fat, lean body mass, steps and workouts"). iOS asks again only for the new types, when you turn them on.
2. **Visceral fat** is shown in the MVP as the device's "level". Makers use different scales, so it's labelled an estimate and never compared across sources.
3. **No Hume API or export** exists for third-party apps (per the research). For now, a Hume number gets in through Apple Health, a screenshot or PDF and Find values, or by hand.
4. **Age scores** (metabolic age, biological age, Pace of Aging) are not stored or computed. Storing a vendor's number later, labelled with its source, would be a separate decision.
5. **Segmental readings, sleep and HRV** are out of scope.
6. **Hume** is named only as a device choice for hand entry. Nothing imitates the brand.
7. **Lab surfaces** (Your Record's lab rows and lab answers) got the shared row and answer polish only. A lab-marker overview in the tile style would be its own pass, and it would show values with no ranges or "in range" colours.
