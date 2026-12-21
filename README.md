# ALBERT

**The personal record for people who run more than one peptide.**

Serious users are flying blind. A notes app, a camera roll of screenshots, a tracker that handles one compound, and memory for the rest. Sites get guessed. A mid-cycle start invents doses you "missed" before you ever opened the app. Fixing last Tuesday feels like breaking something. A year in, nobody trusts the history.

ALBERT replaces all of it with one record on your iPhone: what is due, what is done, what is resting and what comes next, across every protocol you run. Log in seconds. Correct anything, and see what it said before. Keep years of history you can still believe.

## Why everything else fails

Medication trackers were built for one weekly shot. They break on overlapping schedules, on/off cycles, mid-cycle starts, blends and site rotation across a stack.

Many peptide apps fail the other way: they try to advise. ALBERT never does. It records what you did, shows where every entry came from, and keeps every correction.

No account. No server. No analytics. The record stays on your iPhone.

## What ALBERT Delivers

- One clear view of today across multiple protocols
- True multi-compound support with independent schedules and cycle dates
- Injection site history that works across the entire stack
- Full correction history, receipts, and Undo
- Mid-cycle starts that do not invent false “missed” doses
- Weight, optional photos, and clean export
- Local-first. No account required. Your data stays on your device

## Non-Negotiables

- We record what you enter. We do not give medical advice.
- Every important action is correctable and traceable.
- Privacy is the default, not a feature.
- The daily experience must stay calm and fast. Complexity is a failure.

## Current Status

ALBERT is under active development.

The core system works: multi-protocol scheduling engine, logging, site history, corrections, Your Record, document attachments with confirmation, priority reminders, and a strong first-run experience for real stacks.

Live device verification (HealthKit and locked-phone notifications) and broader TestFlight observation are the next gates.

All demo data is fictional.

## For Builders

- Product decisions and principles live in `docs/decisions.md`
- Schedule engine (pure Swift, no UI): `ios/AlbertCore/`
- App: `ios/AlbertTracker/`

Run the engine tests:

```bash
ios/AlbertCore/test.sh
```

Run the app: open `ios/AlbertTracker/AlbertTracker.xcodeproj` in Xcode, pick an iPhone simulator and press Run.

---

If a serious multi-protocol user still prefers Notes + Photos after a week with ALBERT, we are not done.

This is not another tracker.

This is the personal record that should have existed already.
