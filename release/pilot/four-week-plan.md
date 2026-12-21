# Four-week pilot plan

Goal: **ten people using ALBERT on their own iPhones for four weeks without help**, including at least 3 weekly-only users and at least 4 with overlapping cycles. Feature work is frozen except for stop-the-test fixes. [T] marks a proposed threshold.

## Week 0: make it installable and safe (the founder, about 3–4 hours of account work)

| Day | Who | Task | Done when |
|---|---|---|---|
| 1 | The founder | Enroll in the Apple Developer Program; sign in to Xcode; choose the team (`release/distribution.md` steps 1–3) | Xcode shows a signing team for `app.albert.preview` |
| 1 | The founder | Create the app record in App Store Connect; archive and upload build 2 (steps 4–6) | Build 2 is "Ready to Test" in TestFlight |
| 1–2 | The founder | Install on his own iPhone through internal TestFlight; enter his real stack | Today is correct for every entry |
| 2–4 | The founder | Run `release/reminder-device-checklist.md` (15 steps) and the upgrade test (install build 2, add records, install build 3 over it) | All pass, or a stop-the-test fix is filed |
| 1–5 | The founder | Send the screener (tester kit §1) to his network; ask each contact for 2 referrals; contact one coach or clinic | 15+ screener responses |
| 3 | The founder | Publish a one-page privacy policy and support page; add the external tester group (step 7) | Beta App Review submitted |
| 5 | The founder | Pick 10 testers: at least 3 weekly-only, at least 4 with overlapping cycles, at least 1 large-text or less app-confident user | 10 confirmed, calls booked |

## Week 1: onboarding (observed)

- **Day 0, for each tester:** a 20-minute call or visit. They install from the TestFlight invite and set up their real routine while thinking aloud; we don't help unless they stall for 10 seconds. Record the setup measures in the scorecard.
- **Day 1:** send the three asks (tester kit §3).
- **Day 3:** a two-minute message check-in (tester kit §5).
- **End of week:** a triage pass. Fix only stop-the-test issues and anything that blocks setup for two or more people. Ship as build N+1, after the upgrade test.

## Weeks 2–3: independent use

- No prompts beyond ALBERT's own reminders.
- **Day 7:** 10-minute call. The tester reads their **By schedule, last 4 weeks** counts aloud, does the "find an older record" task, and answers the trust questions.
- **Day 14:** two-minute message check-in.
- The founder reviews the scorecard weekly (the Founder Pulse doc, section 2.5).

## Week 4: outcomes and willingness to pay

- **Day 28:** 20-minute call:
  - the "correct a mistake" and "export your history" tasks;
  - the final By schedule counts;
  - the trust and double-tracking questions;
  - the visit-summary mock-up;
  - the neutral pricing questions (no offer or money unless the founder has approved one; decision memo, "Willingness to pay").
- **Days 29–30:** fill in the scorecard summary and write a dated entry in `docs/decisions.md` that applies the criteria:
  - continue;
  - change focus to multi-schedule;
  - rethink setup;
  - or stop and fix.

## Freeze rules

- Allowed during the pilot: fixes for any stop-the-test issue, setup blockers hit by two or more testers, and crashes.
- Not allowed: new features, new screens, or copy changes that alter a task testers are measured on.
- Every build is installed over the previous one, with real-shaped data, before upload (`release/testflight-prep.md`, B5).
