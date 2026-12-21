# Health and fitness integrations: provider matrix

Researched 21 November 2026 from vendors' own pages. Each line is tagged:
**V** read on an official page · **S** secondary (search snippet of an official page, or a non-official source) · **U** not confirmed.
Re-check before building anything beyond Apple Health; several of these changed this year.

## Recommendation

1. **Ship first: Apple Health only, read-only** — weight, daily steps, workouts. One integration, no account, no server, and it already carries Apple Watch, Oura, WHOOP, Google Health (Fitbit), Nike Run Club, Garmin, Withings and Strava data for anyone who has turned on sharing in those apps.
2. **First expansion: sleep, still through Apple Health.**
3. **One direct integration worth researching next: Oura.** It is the only one here whose API documents a sign-in flow that needs no server-side secret, and its readiness and sleep scores are the proprietary numbers people most often ask for. Research only: the flow is limited (see below) and it would be ALBERT's first network connection and first account, which changes the privacy story.
4. **Do not pursue now:** WHOOP and Google Health direct APIs (both need a backend to hold a client secret; Google also needs annual third-party security assessment). The old Fitbit Web API is switched off.

## Matrix

| Provider | Reaches Apple Health | Stays with the vendor | Direct API, and would users notice? | Test on a real device |
|---|---|---|---|---|
| **Apple Watch / Fitness** | Native source for steps, workouts and sleep stages (S). Weight comes from a scale or manual entry. | Activity rings, awards (U) | None needed. HealthKit is the API. | Phone + watch step overlap; duplicate workouts; sleep sample shapes |
| **Oura** | Writes steps, weight, workouts, sleep with stages, heart rate and more; user enables it in Oura → Settings → Data sharing → Apple Health. Gen3+ needs an active membership. iOS only. (V) | Readiness, sleep score, resilience, stress, cardiovascular age (V) | API v2, OAuth2. A client-side flow with no secret exists but gives a 30-day token with no refresh. Apps are limited to 10 users by default. Calls fail if the user's membership lapses. Personal access tokens were withdrawn in December 2025. (V) Users would notice the scores. | Step double-counting with iPhone |
| **WHOOP** | Writes workouts, sleep, steps if enabled, resting heart rate and more; does not send HRV (S: the official page would not load). Whether sleep stages arrive: U. | Recovery, Strain, sleep performance, HRV (V) | API v2, OAuth2; refresh needs a client secret; 100 requests/min, 10,000/day; 10 users without review. (V) Needs a backend. | Whether sleep arrives staged |
| **Fitbit → Google Health** | The Fitbit app is now the Google Health app. On iOS 16.4+ it writes steps, exercise, sleep with stages, weight and more to Apple Health; enabled in Google Health → Connections → Apps and services → Apple Health; needs an adult Google Account. (V) About a 3-hour delay (S). | HRV and skin temperature are not written to Health (V). Scores: U. | **Fitbit Web API: end of support 30 Sep 2026, turned off 2 Nov 2026.** Replacement is the Google Health API with Google OAuth: restricted scopes, verification plus an annual third-party assessment, 100-user cap until verified, web-server client with secret. (V) Not viable without a backend. | Sync delay; daylight-saving gaps (S) |
| **Nike Run Club** | Writes workouts, distance, active energy, heart rate. No weight or sleep. (V) | Run levels, achievements (U) | No public developer API found (U). | Runs occasionally missing from Health (S) |
| **Garmin Connect** | Push-only: steps, sleep, weight, workouts; the app must be opened to sync. (S, source about four years old) | Body Battery etc. (U) | Not researched | Foreground-only sync |
| **Withings** | Exports weight, steps, sleep; not automatic; accounts created after 13 Oct 2026 need Withings+ to export. (S) | — | Not researched | Manual refresh |
| **Strava** | Writes workouts with type, distance, time, calories. (S) | — | Not researched | — |

## What Apple's rules mean for ALBERT

All V unless marked. Sources are Apple's HealthKit documentation and the App Review Guidelines.

- **An app cannot tell whether read access was declined.** Granted-with-no-data and declined look identical. ALBERT therefore says "No weight data available to ALBERT" and never "access denied". A person can also grant only a recent window of history.
- **Steps:** Apple Health's statistics queries merge overlapping sources, using the source order the person sets in Health. ALBERT's HealthKit adapter uses that query for daily totals.
- **Workouts are not merged by those queries**; apps process them themselves. ALBERT treats two workouts overlapping by at least half the shorter one as one session.
- **Guideline 5.1.3(ii): an app may not store personal health information in iCloud.** Imported records are kept in a folder excluded from device backup, and are never put in ALBERT's backup files.
- **5.1.3(i) and 5.1.2(vi):** HealthKit data may not be used for advertising, marketing or data mining. **5.1.2(i):** sharing personal data with third parties, "including with third-party AI", needs clear disclosure and explicit permission. ALBERT sends imported data nowhere.
- A privacy policy is mandatory for a HealthKit app. The app must disclose the specific health data it reads.
- **5.1.1(ix):** apps in highly regulated fields, healthcare included, should be submitted by a legal entity. Worth settling before choosing individual or company enrolment.
- **Setup:** the HealthKit entitlement and a read-purpose string. Apple's capability table lists HealthKit as available to free developer accounts as well as paid.
- Simulator: no documentation found; developer-forum answers say sample data can be added by hand in the Simulator's Health app (S).

## Sleep, the first expansion

- One HealthKit type, sleep analysis, with values in bed, awake, core, deep, REM and unspecified asleep. (V)
- "In bed" samples overlap the stage samples, and different sources write different shapes, so a nightly total needs its own overlap rule, the same problem as steps. (V)
- Writers: Apple Watch (S), Oura with stages (V), Google Health with stages (V), WHOOP sleep (S; stages U).
- Suggested first cut: one "time asleep" figure per night with its source, no stage breakdown, no score.

## Could not confirm

- WHOOP's official Apple Health help page would not load; its row rests on search snippets.
- The last part of the App Review Guidelines page was not read, and no "last updated" date was seen.
- Health app menu labels were taken from Apple's support page, not checked on a current iPhone.
- Google Fit and Health Connect were not checked.

## Sources

Apple: developer.apple.com/documentation/healthkit (authorizing-access-to-health-data, hkstatistics, hkstatisticscollectionquery, protecting-user-privacy, hkcategoryvaluesleepanalysis, setting-up-healthkit); developer.apple.com/help/account/reference/supported-capabilities-ios; developer.apple.com/app-store/review/guidelines; support.apple.com/en-us/108779.
Oura: support.ouraring.com/hc/en-us/articles/360025438734; cloud.ouraring.com/docs/authentication; cloud.ouraring.com/v2/docs.
WHOOP: developer.whoop.com/api; developer.whoop.com/docs/developing/oauth; .../rate-limiting; .../app-approval.
Google: developers.google.com/health/about; .../app-verification; .../setup; .../migration; support.google.com/googlehealth/answer/17037331.
Nike: nike.com/help/a/connect-nrc-health-app.
