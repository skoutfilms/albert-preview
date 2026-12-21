# Apple Health import: iPhone checklist

The simulator demo uses sample records. Only a real iPhone proves live import.
Record build number, iOS version, and the result of every step. Use your own Health data; nothing is written to it.

Build: ______  iOS: ______  Date: ______  Wearable or app tested: ______

## Before you start

1. In Xcode, select the AlbertTracker target → Signing & Capabilities and choose your team. The bundle ID (`app.albert.preview`) and the HealthKit entitlement are already set; HealthKit should appear in the capability list once a team is chosen. If Xcode shows a HealthKit signing error, click **Try Again** or remove and re-add **+ Capability → HealthKit**.
2. Run the app on the iPhone. A real install has no sample data and uses Apple Health itself.
3. In the Health app, note today's steps, your latest weight and its source, and how many workouts you see for the last 7 days. Write them here: steps ______ weight ______ (source ______) workouts ______

## A. Connect and choose

| # | Step | Expected | Result |
|---|------|----------|--------|
| 1 | Data → Connected Sources | "Not connected". No permission sheet yet | |
| 2 | Tap Connect Apple Health | Three switches, all off. Still no permission sheet | |
| 3 | Turn on Weight | Apple's sheet asks for Weight only. Allow it | |
| 4 | Look under Weight | A count, a date range inside the last 30 days, and the source name you noted | |
| 5 | Progress | "Latest came from Apple Health · (source)" if that reading is newer than your last manual weigh-in. Compare value and date with Health | |
| 6 | Turn on Daily steps, allow | A "days with data" count | |
| 7 | Progress → tap the steps line | Yesterday's total equals Health's total for yesterday | |
| 8 | Turn on Workouts, allow | Session count matches what you noted, or is lower if two devices recorded the same session | |

## B. Phone and watch (or another wearable) together

| # | Step | Expected | Result |
|---|------|----------|--------|
| 9 | Walk 10 minutes carrying the iPhone and wearing the watch or ring. Wait for the wearable to sync | — | |
| 10 | Connected Sources → Read again now | "Last read changed" shows an update, not an added duplicate day | |
| 11 | Compare today's steps in ALBERT with the Health app's total | Equal. Not the two devices added together | |
| 12 | Record that walk as a workout on the watch and, at the same time, in a phone app that writes to Health | One session in ALBERT, marked "also recorded by" | |
| 13 | For Oura, WHOOP, Google Health or Nike Run Club: turn on Apple Health sharing in that app first, then repeat 10 | Its name appears as a source. Note any delay: ______ | |

## C. Refresh, delete, decline

| # | Step | Expected | Result |
|---|------|----------|--------|
| 14 | Tap Read again now twice | Second read: 0 added, 0 updated, 0 removed | |
| 15 | In Health, delete one weight sample. Read again | "1 removed"; it is gone from ALBERT | |
| 16 | In Health → your picture → Privacy → Apps → ALBERT, turn Weight off. Read again | Weight shows "No weight data available to ALBERT". No "denied" message, no crash | |
| 17 | Turn it back on, read again | Weights return | |
| 18 | Fresh install, tap Don't Allow on the first sheet | Same quiet "no data" wording; the rest of the app works | |
| 19 | If the sheet offers limited history, grant a short window | Only that window is imported. Note what you see: ______ | |

## D. Stop and clear

| # | Step | Expected | Result |
|---|------|----------|--------|
| 20 | Add a manual weigh-in with a photo first | — | |
| 21 | Connected Sources → Clear imported data | Imported counts go to zero. The manual weigh-in and its photo are still in Progress | |
| 22 | Stop importing | Switches off. Health data unchanged in the Health app | |
| 23 | Save a backup, open the file as text | No steps, workouts or imported weights inside | |

## E. Edges

| # | Step | Expected | Result |
|---|------|----------|--------|
| 24 | Leave the phone a day, open ALBERT without touching Connected Sources | Home and Progress show the new day | |
| 25 | Change the phone's time zone, read again | Day totals may move to a neighbouring date but are not doubled | |
| 26 | Lock the phone, wait a minute, unlock and open ALBERT straight away | No error. If "could not read" appears, earlier data is still shown | |
| 27 | iPad, if you have one | Either works, or says Apple Health is not available | |

## Known limits in this build

- ALBERT reads when the app opens or when you tap Read again. There is no background delivery.
- Reads the last 30 days only.
- The Health app menu path shown in the app was taken from Apple's support page, not checked on a current iPhone. Correct the wording if step 16 shows a different path.
- Workouts recorded by two devices are matched by time overlap; an unusual pairing may show as two.
