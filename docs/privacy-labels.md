# App Privacy (App Store "Privacy Nutrition Label") Worksheet

Final answers for **App Store Connect → App Privacy**, based on an audit of the BrightDoor code on November 21, 2026 (America/Chicago). This is a best-effort mapping to Apple's categories, not legal advice. Re-check the live questionnaire wording before submitting, because Apple sometimes renames categories.

BrightDoor has no account system and no data server of its own, except one small relay for pantry photos. Lists, logs, photos of milestones, and family sharing live in the user's own iCloud (CloudKit, and optionally Reminders and Calendar). Apple treats data stored only in the user's iCloud, which the developer cannot read, as **not collected by the developer**.

The three things that *do* leave the phone, and therefore belong on the label, are:

1. **Location**, sent to Apple WeatherKit for the Home weather card.
2. **Pantry photos**, sent through BrightDoor's Cloudflare relay (`https://brightdoor-pantry-photo.brightdoor.workers.dev/v1/pantry-photo`) to Google's Gemini API, only when the user chooses photo intake.
3. **A random per-install ID**, sent with those pantry photos so the relay can enforce a daily limit. It is a UUID created on the phone, stored in UserDefaults, and not tied to a name, Apple ID, or advertising identifier.

## Tracking

**"Do you or your third-party partners use data collected from this app to track users?" → No.**

There are no advertising, analytics, or attribution SDKs. Nothing is shared with data brokers or ad networks. The pantry-photo install ID is used only to count photo checks per day and is not used to track people across apps or websites.

`PrivacyInfo.xcprivacy` sets `NSPrivacyTracking` to false and lists no tracking domains.

## Data used to track you

**None.**

## Data linked to you

**None.** There is no BrightDoor account to link data to. The install ID is not tied to a person's identity.

## Data not linked to you

Declare all three of the following. Purpose for each: **App Functionality**. Not used for tracking.

### Location — Precise Location *and* Coarse Location

- **Collected?** Yes.
- **Purpose:** App Functionality (the Home weather card).
- **Linked to the user?** No.
- **Used for tracking?** No.
- **Optional / user can deny?** Yes. The app requests **When In Use** location only. If the user denies it, the weather card is hidden. Location is not needed for any other feature.

**Why both Precise and Coarse:** `WeatherStore` sets `desiredAccuracy` to `kCLLocationAccuracyThreeKilometers` (coarse, about 3 km), which is enough for a forecast. It may still *receive* a more precise cached Core Location fix (it reuses `locationManager.location` for up to 30 minutes) and it sends that `CLLocation` to WeatherKit. Apple defines Precise Location as three or more decimal places of latitude/longitude. To match what the code can actually send, declare both. Location is not stored on a BrightDoor server and is not shared with anyone but Apple WeatherKit.

### Photos or Videos

- **Collected?** Yes — only pantry/shelf photos the user chooses for "identify food."
- **Purpose:** App Functionality.
- **Linked to the user?** No.
- **Used for tracking?** No.
- **Optional?** Yes. The user can add pantry items by typing or by scanning a barcode instead. The in-app review screen says photos are sent to an online service and are not saved by BrightDoor.

The photo is resized and compressed on the phone, posted to BrightDoor's Cloudflare Worker, and forwarded to Google Gemini (free tier). BrightDoor's relay does not store the photo; it keeps only a daily count per install ID, cleared each day. Under Google's free-tier terms, **Google may keep the photos, use them to improve its products, and may have people review them.** Milestone photos, recipe photos used only on-device, and other user content stay in the user's own iCloud and are not declared here.

The Camera and Photo Library permission strings were updated so they no longer say every photo "stays on this phone."

### Device ID

- **Collected?** Yes — a random UUID (`PantryPhotoRelayInstallID`), not IDFA and not the Vendor ID.
- **Purpose:** App Functionality (daily pantry-photo rate limit).
- **Linked to the user?** No.
- **Used for tracking?** No.

## Data types that are *not* collected (leave these off the label)

| Apple category | Why it is not collected |
| --- | --- |
| Contact Info (name, email, phone, address) | No BrightDoor account. |
| Health & Fitness | Feeds, sleep, diapers, growth, and milestones are stored only in the user's CloudKit private database. BrightDoor cannot read that database from a server. |
| Financial Info | Premium is sold through Apple StoreKit. BrightDoor never sees card details or a billing address. |
| Sensitive Info | Not collected. |
| Contacts | Read on this phone only, so the user can call or text a contact they chose (for example a doctor). Names, phone numbers, and thumbnails never leave the device. |
| Other User Content (milestone photos, lists, logs) | Syncs only through the user's own iCloud / optional Reminders and Calendar. |
| Browsing History | Not collected. |
| Search History | Not collected. |
| User ID | No account. |
| Purchases | StoreKit reports subscription status on the device for feature gating. BrightDoor has no purchase-records server. (A Premium expiration may be synced to the family's own CloudKit so a partner's purchase can cover the household. That stays in the family's iCloud.) |
| Usage Data | No analytics SDK. |
| Diagnostics (crash or performance data) | No crash-reporting SDK. If a tester opts into sharing crash reports with Apple, that is Apple's collection, not BrightDoor's. Leave this "Not Collected." |
| Other Data | Barcode numbers sent to Open Food Facts are not a personal identifier and are not one of Apple's listed types. Note this in App Review notes only. |

## On-device pieces that do *not* go on the label

- **CloudKit / iCloud sharing.** Family data and partner sharing use the user's iCloud account.
- **Reminders and Calendar (EventKit).** Optional list sync and the schedule. Data stays in the user's Apple accounts.
- **Ask, meal ideas, and similar.** These use Apple's on-device Foundation Models (Apple Intelligence) when available, and otherwise simple on-device matching. Questions and family data are not sent to BrightDoor or to any cloud AI for these features.
- **Huckleberry import.** This feature has been **removed**. Do not declare Huckleberry, email, or a third-party login. (The live privacy page still mentioned it until these docs were updated; republish the site before submission.)

## Required-reason APIs (`PrivacyInfo.xcprivacy`)

| Target | File | APIs declared |
| --- | --- | --- |
| App (`com.erdahl.familyhub`) | `ErdahlFamilyHub/PrivacyInfo.xcprivacy` | UserDefaults reasons **CA92.1** (this app) and **1C8F.1** (App Group, including widgets). Collected types: Coarse Location, Precise Location, Photos or Videos, Device ID, as above. |
| Widgets (`com.erdahl.familyhub.widgets`) | `BrightDoorWidgets/PrivacyInfo.xcprivacy` | UserDefaults **CA92.1** and **1C8F.1**. No collected types — the widget extension does not send location, photos, or the install ID. |
| Watch (`com.erdahl.familyhub.watchkitapp`) | `BrightDoorWatch/PrivacyInfo.xcprivacy` | UserDefaults **CA92.1** only (standard defaults for the nursing timer and queued logs). No App Group and no collected types. |

File-timestamp, system-boot-time, disk-space, and active-keyboard APIs are not used in a way that requires a reason. `EKReminder.creationDate` is EventKit, not the file-timestamp API. FileManager is used to create, copy, and delete files, not to read file creation or modification dates.

## Summary to type into App Store Connect

- **Data Used to Track You:** None.
- **Data Linked to You:** None.
- **Data Not Linked to You:** Precise Location; Coarse Location; Photos or Videos; Device ID. Each is for App Functionality only, and is not used for tracking.

Export compliance is already declared in the app's Info.plist: `ITSAppUsesNonExemptEncryption` is `false` (standard HTTPS only). In App Store Connect, "uses IDFA" should be **No** (`usesIdfa` is still empty on the 1.0 version record and needs to be set).
