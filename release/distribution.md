# Distribution: from this Mac to ten iPhones

Status at build 2 (22 November 2026):
- **Ready:**
  - an app icon (placeholder);
  - the export-compliance key (`ITSAppUsesNonExemptEncryption = NO`);
  - a privacy manifest;
  - `release/archive.sh`, which runs the engine tests, archives and exports or uploads;
  - `ExportOptions-export.plist` and `ExportOptions-upload.plist`;
  - an **unsigned Release archive with build number 2** that succeeds on this Mac.
- **Blocked on the founder:** this Mac has **no signing identity** (`security find-identity -v -p codesigning` shows 0 valid identities). Nothing can be signed until an Apple account is added to Xcode.

## Two ways onto an iPhone, and which one the pilot needs

| | **Personal Team** (free Apple ID) | **Apple Developer Program** ($99/year) |
|---|---|---|
| Installs on | Only iPhones connected to *this Mac* through Xcode | Anyone's iPhone, through TestFlight |
| Needs a cable? | Yes, at least to pair the iPhone with Xcode the first time (later runs can be over Wi-Fi) | No. Testers install from TestFlight |
| How long the app works | **7 days**, then it stops opening until rebuilt from Xcode | **90 days** per TestFlight build |
| TestFlight / external testers | Not available | Yes: up to 100 internal and 10,000 external testers |
| Capabilities | Limited. Xcode may refuse HealthKit or Time Sensitive Notifications for a Personal Team; if so it says so in Signing & Capabilities | All the capabilities ALBERT uses |
| Good for | The founder seeing it on his own phone today | **The pilot.** Ten people, four weeks, no cable |

**For the pilot, only the Developer Program works.** A Personal Team build can't reach anyone else's phone and expires within a week. Your iPhone 14 is waiting on a Lightning cable, and the TestFlight route needs no cable at all.

## the founder's account checklist

Do these in order. Each step says where to go and what you should see when it's done.

1. **Enroll.** developer.apple.com/programs › **Enroll** › sign in with your Apple ID › choose **Individual / Sole Proprietor** › pay $99.
   - **Expected:** an email saying "Welcome to the Apple Developer Program", and Account › **Membership details** showing a 10-character **Team ID**. Approval is often immediate for individuals, but can take up to 48 hours.
2. **Add the account to Xcode.** Xcode › Settings › **Accounts** › **+** › Apple ID › sign in.
   - **Expected:** your name with a team underneath whose role is "Account Holder", not "(Personal Team)".
3. **Agreements.** appstoreconnect.apple.com › **Business** › accept the **Free Apps Agreement** if it is shown as pending.
   - **Expected:** status "Active". TestFlight builds can't be processed while an agreement is pending.
4. **Create the app record.** App Store Connect › **Apps** › **+** › **New App**:
   - iOS;
   - Name "ALBERT", or "ALBERT Record" if taken;
   - language English (U.S.);
   - Bundle ID **app.albert.preview** (choose it from the list; if it isn't listed, do step 5 first and come back);
   - SKU `albert-ios`;
   - User Access: Full.

   **Expected:** the app page opens with a TestFlight tab.
5. **Tell me your Team ID** (from step 1), or run it yourself:

   ```bash
   release/archive.sh YOURTEAMID 2
   ```

   **Expected:** "ARCHIVE SUCCEEDED", "EXPORT SUCCEEDED", a signed `.ipa` and an Authority line naming Apple Distribution. Automatic signing registers the bundle ID with HealthKit and Time Sensitive Notifications. If Xcode stops to ask for a keychain password or for agreements, that is yours to answer.
6. **Upload:**

   ```bash
   release/archive.sh YOURTEAMID 2 upload
   ```

   **Expected:** "Upload succeeded"; within about 15–30 minutes, App Store Connect › TestFlight shows build 2 as **Ready to Submit** or **Missing Compliance**. Compliance is already answered in the build; if asked anyway, choose "None of the algorithms mentioned above".
7. **Your first install (internal testing).** TestFlight tab › **Internal Testing** › **+** › group "Founder" › add yourself. On your iPhone, install **TestFlight** from the App Store and accept the email invitation.
   - **Expected:** ALBERT installs with the green "A". Internal builds need no Beta App Review.
   - Then run `release/reminder-device-checklist.md` and the upgrade test (install build 3 over build 2 with real-shaped data).
8. **Privacy policy page.** The text is ready in `release/privacy-policy.md` (fill in the contact email). Publish it at a public URL.
   - **Expected:** a public URL that opens without signing in.
9. **External pilot group.** TestFlight › **External Testing** › **+** › group "Pilot". Fill in **Test Information**:
   - beta app description;
   - feedback email;
   - privacy policy URL;
   - contact name, phone and email;
   - "Sign-in required: No";
   - review notes from `release/review-notes.md` (fictional data only).

   Add build 2 or later › **Submit for Review**.
   - **Expected:** "Waiting for Review", then "Approved", usually within a day or two. The first build of each version needs this review; later builds of the same version often don't.
10. **Invite testers.** Add the 10 by email, or create a **public link** limited to 10 testers.
    - **Expected:** each tester gets an email or link that opens TestFlight.

## What I do once the team exists

Run `release/archive.sh TEAMID 2` and confirm:
- the archive is signed by Apple Distribution with your Team ID;
- the entitlements in the signed app match `HealthKit.entitlements`;
- the `.ipa` contains the icon and the privacy manifest.

Then hand you the upload command, or run it if you ask. **Uploading sends the build to Apple, so I won't do that without your say-so.**

## Every later build

- Raise the build number (`release/archive.sh TEAMID 3 …`).
- Before uploading, install it over the previous build with real-shaped data and check nothing is lost (`release/testflight-prep.md`, B5).
- A build that changes how anything is counted gets a line in `release/pilot/measurement.md`.
