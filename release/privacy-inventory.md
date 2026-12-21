# Privacy inventory — version 0.1 (build 1)

Last corrected 22 November 2026: notifications, documents, supplements and frameworks brought up to date with the build.

Written from the source code on 21 November 2026. Update it whenever a dependency, permission or data flow changes, and answer App Store Connect's App Privacy questions from this file, not from memory.

## Code that ships

| Component | Source | Network access |
|-----------|--------|----------------|
| AlbertTracker app | this repo | None |
| AlbertCore package | this repo, local | None |
| Apple frameworks | SwiftUI, SwiftData, Charts, ImageIO, UserNotifications, HealthKit (read only), Vision (on-device text recognition), PDFKit, PhotosUI, QuickLook, CryptoKit (SHA-256 backup fingerprint), UniformTypeIdentifiers, Foundation | None used by the app |

No third-party SDKs. No analytics. No crash reporter other than what Apple provides to developers through App Store Connect when a user has opted in on their device.

## Data the app stores

| Data | Where | Leaves the device? |
|------|-------|--------------------|
| Entry names, units, usual amounts, blend components | SwiftData store in the app container | Only in a file the user exports |
| Plans: start and end dates, cadence, reminder time, time zone | same | same |
| Log records: amount, unit, time, time zone, site, note, skip flag | same | same |
| Site names | same | same |
| Weight entries: value, unit, time, time zone, note | same | same |
| Daily check-ins: feeling, energy, appetite, note | same | same |
| Supplements and medications: names, schedules, log records | same | same |
| Attached documents (lab PDFs, scan photos, notes) and values the person confirmed from them, with the text each was read from | Files in Application Support; records in the store | Only inside a backup file the user saves; also in the phone's own device backup. Text recognition runs on the device; no file is uploaded |
| Reminder choices (on/off, mode, starred entry, chosen entries, default time, lock-screen wording, Time Sensitive) and the profile name | UserDefaults | Not in CSV; in the phone's own device backup |
| Records read from Apple Health, if the user connects it: weight, daily steps, workouts, with source name | A separate cache file, excluded from device backup | Never. Not in exports, ALBERT backups or device backups |
| Progress photos chosen by the user, and each photo's capture date | JPEG files in the app's Application Support folder | Only inside a backup file the user saves (embedded, unencrypted); never in CSV. Also in the phone's own device backup |

The app has no account, collects no contact details, and has no identifier for the user or device.

## Ways data can leave the device

1. **Export history (CSV)**, **Export progress (CSV)** and **Save a backup (JSON)** — the user chooses where the file goes. Files are plain text and not encrypted. The Data tab says so.
2. **The phone's own backup** — iOS includes the app's container in iCloud Backup or a computer backup if the user has those turned on. This is Apple's backup of the user's device, under the user's Apple account. It is not a transfer to the developer. Decided 22 November 2026: the store, photos and documents stay in the device backup (excluding them would mean a lost or replaced phone loses the record), and the Data tab says so. Apple Health records are excluded. The privacy policy must say the same.

Nothing else. There are no network calls in the app.

## Permissions requested

| Permission | When | If refused |
|------------|------|------------|
| Apple Health (read only), per category | When the user switches on Weight, Daily steps or Workouts in Connected Sources | That category shows "No data available to ALBERT"; everything else works |
| Notifications (alert, sound, badge) | When the person first turns reminders on in Data › Reminders, after an in-app explanation | Reminders show "Turned off in iOS Settings" with a link to Settings; everything else works |

Photos are chosen through the system picker, which needs no permission: the app receives only the image the user picks and cannot see the library. No Health, camera, location, contacts or tracking permission is requested.

## Notifications

Local only, scheduled on the device; there is no push server. At most 48 are queued, up to 60 days ahead.

- **Private (default):** title "ALBERT reminder", body "An entry in your plan is scheduled. Open ALBERT to review it."
- **Show name (the person's explicit choice):** title "<entry name> is scheduled", body "Your plan has an entry scheduled for today. Tap to review and log."
- Neither wording includes an amount or a site. When iOS hides previews on the lock screen, the placeholder is "ALBERT reminder".
- Normal interruption level by default, so Focus applies. Time Sensitive is used only if the person turns it on; the entitlement is declared for that reason.

## Required-reason APIs

`UserDefaults` is read for debug launch arguments (debug builds only). The bundled `PrivacyInfo.xcprivacy` declares it with reason CA92.1, declares no tracking and no collected data. Re-check the manifest rules in Apple's current documentation before submission; this was written against what the project uses, not against a fresh reading of the rules.

## Suggested App Privacy answers (verify at submission)

- Reading Apple Health on the device and keeping it there is not "collection" in the sense of leaving the device, but confirm against App Store Connect's current definitions, and disclose the specific types read (weight, steps, workouts) in the privacy policy, which HealthKit apps must have.
- Data collection: **Data Not Collected**. This holds only while there is no analytics, no account, and no server. Adding any of those changes the answer.
- Tracking: **No**.

## Open decisions

- File protection level for the store (see audit D8).
- ~~Whether the store is included in device backups.~~ Included; stated on the Data tab.
- Retention: records are kept until the user deletes them or uses Data › Erase all data.
- Who handles a privacy request or incident, and the contact address to publish.
