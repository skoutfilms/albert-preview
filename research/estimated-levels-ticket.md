# Research ticket: "Estimated Levels"

Status: open, not started. Written 21 November 2026.
Owner: the founder. This is research only. Nothing here is approved for build.

## Why this ticket exists

A reference app shows a "Drug Saturation" curve: a smooth line that rises at each logged dose and decays between doses, with a readout such as "6.7 mg" for a chosen day and a projection to the next dose. The founder likes being able to pick a range, move through dates and see what happened around a dose.

ALBERT now ships that interaction as the **Dose Timeline**, built only from logged events. This ticket asks whether a modelled curve should ever be added, and what it would take to do it honestly.

## What we know so far

- The reference app's own guide describes the curve as an estimated medication level computed from the user's dose log and "published half-life data". (Source: its how-to page, read 21 Nov 2026. Its formula is not published.)
- A competitor's store listing describes its similar "plasma level" chart as informational and not medical guidance.
- The reference chart's y-axis is in mg, the same unit as the dose. That suggests it tracks "amount remaining from logged doses" under a decay rule, not a concentration in blood. This is an inference from the screenshot, not something the vendor states.
- The reference app removed its mixing and syringe calculations in a November 2026 release. Reason not stated.

## Questions to answer

### 1. What does the reference chart actually claim?

- Exact wording in the app and listing for what the number means. Is it called an estimate everywhere it appears, including on shared images?
- Does it model absorption, or only decay from the moment of logging?
- One half-life per compound, or more? Where does each value come from, and is the source cited in the app?
- What does it show for a custom entry with no published half-life?
- Label each finding observed, documented or unknown, with link and date.

### 2. What would a compound-specific model need?

For each compound we would consider, a pharmacology reviewer should establish:

- Whether peer-reviewed human pharmacokinetic data exists at all, for the route used. Many of the peptides people track have little or none.
- Whether a single half-life is a fair summary, or whether absorption and multi-phase elimination make a one-number curve misleading.
- How much real people vary, and so how wide the honest uncertainty band is.
- Whether the product a person is using matches the studied one. Compounded or research-grade material may differ in ways no model can know.
- What independent check would show the model is right. Without measured levels to compare against, there is none.

Expected outcome: for most entries the honest answer is "no validated model exists". Decide in advance what the app does then (most likely: show nothing).

### 3. How would the interface keep an estimate distinct from a measurement?

- The word "estimated" in the title, the axis, the readout and any exported or shared image.
- A different visual treatment from logged data: for example a band, not a single crisp line, and never drawn through the logged dose marks as if they were the same kind of thing.
- No readout to a precision the model cannot support.
- A plain statement of what it is computed from, with the source for each parameter one tap away.
- No colour, verdict or wording that implies a target, a "low" level, or a reason to change a dose.
- Off by default, per entry, and absent for entries without a reviewed model.

### 4. Regulatory and store review

- Does a modelled level, or a projection to the next dose, change how the app is classified by Apple (health and medical guidelines) or by regulators in the launch territories? Needs qualified advice, not an engineering opinion.
- Does it conflict with the product rule that ALBERT does not calculate or recommend doses? A projection that invites the user to time or size a dose is close to that line.

## Not in scope

Building any model. Choosing half-life values. Any change to the Dose Timeline's wording that says marks are amounts logged.

## Deliverable

A short written recommendation: build, do not build, or build only for a named short list, with the evidence table for question 2 and mock-ups for question 3. A specialist review is a likely cost; estimate it.
