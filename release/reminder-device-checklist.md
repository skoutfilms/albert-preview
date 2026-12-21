# Reminder checklist (physical iPhone)

The simulator proved the rules and the real iOS queue (see "Verified in the simulator" below). Only a real, locked phone proves delivery, the lock-screen tap, Focus, Time Sensitive and snooze. Use fictional entries. Record build, iOS version and result for each step.

Build: ______  iOS: ______  Date: ______

## Setup

1. Install the build. Add three fictional entries in Doses: "Test A" daily, "Test B" 5 on / 2 off starting today, "Test C" weekly on today's weekday. Give Test A a usual time 3 minutes ahead (Edit entry → Usual time).
2. Data → Reminders → turn Reminders on. Expect ALBERT's own explanation first, then the iOS prompt. Allow.
3. On Test A's screen tap the star. Expect "Priority peptide" under Next scheduled.

## Priority and modes

| # | Step | Expected | Result |
|---|------|----------|--------|
| 1 | Mode: Priority peptide only. Lock the phone and wait for Test A's time | One alert: "ALBERT reminder" / "An entry in your plan is scheduled. Open ALBERT to review it." No name anywhere on the lock screen | |
| 2 | Star Test B instead | Test A's row reads Off; Test B's reads "Next: …"; Test A sends nothing next time | |
| 3 | Mode: All active peptides | Every peptide shows "Next: …"; none on Test B's off days | |
| 4 | Mode: Choose individually, switch only Test C on | Only Test C reminds; the star stays on Test B | |

## Tapping a reminder

| # | Step | Expected | Result |
|---|------|----------|--------|
| 5 | Tap a delivered reminder on the lock screen (after Face ID) | ALBERT opens the log sheet for that entry with "Scheduled <day> · Today"; amount, time and site can be reviewed before Log | |
| 6 | Log the dose in the app, then tap an older delivered reminder for the same day (if still in Notification Centre) | "Already logged" with the saved values; normally the old alert has already been cleared from Notification Centre | |
| 7 | Long-press a reminder → "Remind me in 15 minutes" | A second alert 15 minutes later; log before then and it never arrives | |

## Delivery conditions

| # | Step | Expected | Result |
|---|------|----------|--------|
| 8 | Force-quit ALBERT, wait for a reminder | Arrives with the app closed | |
| 9 | Airplane Mode | Arrives (local only) | |
| 10 | Focus that does not allow ALBERT, Time Sensitive off | Held by Focus, shown afterwards | |
| 11 | Same Focus, Time Sensitive on, ALBERT allowed Time Sensitive in Settings | Breaks through and is labelled Time Sensitive | |
| 12 | Lock screen: Show peptide name | "Test A is scheduled" / "Your plan has an entry scheduled for today. Tap to review and log." | |
| 13 | Send test reminder | Arrives in about 5 seconds with the chosen wording; the screen says "Sent" | |

## Permission denied

| # | Step | Expected | Result |
|---|------|----------|--------|
| 14 | iOS Settings → ALBERT → Notifications off; reopen Reminders | "Turned off in iOS Settings", an Open iOS Settings button, the schedule still on Home | |
| 15 | Turn notifications back on, reopen ALBERT | Queue refills without touching any plan | |

## Verified in the simulator (iPhone 18 Pro, 2026-11-22)

- Migration: an existing per-entry reminder carried over as "Choose individually" with that entry on; nothing queued before permission.
- Explanation sheet before the iOS prompt; Don't Allow → denied state with Open iOS Settings (`design/screens/122`).
- Star on the entry screen; "Priority peptide · No reminders" while that entry was not switched on (`123`).
- Priority only: 25 real pending requests, all for the starred 5 on / 2 off entry, Tue–Sat at the default 9:00, none on its off days, last one Sat Dec 26 before its Dec 28 end (`124`).
- All entries: 48 pending (the cap), weekly entry at its own 8:00, two entries sharing 9:00 on a shared day; identical after two relaunches, 48 unique occurrences (no duplicates).
- Private wording in settings preview, in-app banner and Notification Centre (`125`–`127`). Normal interruption level by default.
- Opening a reminder (via the same router a tap sets): open occurrence → log sheet with "Scheduled Sun, Nov 22 · Today" (`128`); after logging → "Already logged" (`129`); plan no longer schedules that day → "No longer scheduled" (`130`); deleted entry → "Entry deleted".
- After logging, that occurrence's delivered alerts were removed from Notification Centre; only the test reminder remained.
- Not proven in the simulator: the OS tap from the lock screen into the app, the snooze action, Focus, Time Sensitive, delivery with the app force-quit.
