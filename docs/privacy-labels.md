# App Privacy (App Store "Privacy Nutrition Label") Worksheet

Answers to use when filling out **App Store Connect → App Privacy** for BrightDoor. These reflect what the app actually does, based on `docs/privacy.md`. BrightDoor has no account system and no data server (its only online piece is the pantry photo relay, covered below): everything a user creates is stored in that user's own iCloud account (Reminders, Calendar, CloudKit), which Apple's guidance treats as **not collected by the developer**, since BrightDoor never has access to it.

This worksheet is a best-effort mapping to Apple's categories, not legal advice — re-check it against the current App Store Connect questionnaire (Apple updates the wording periodically) before submitting.

## Data types, by Apple's category

| Apple category | Collected by BrightDoor? | Notes |
| --- | --- | --- |
| Contact Info (name, email, phone, address) | No | No account. Contacts you choose to show (e.g. a doctor) are read from the device's own Contacts and never leave it. |
| Health & Fitness | No | Feeds, sleep, diapers, growth, and milestones are stored only in the user's own CloudKit private database — BrightDoor has no access to it. |
| Financial Info | No | Payment for Premium is handled entirely by Apple's StoreKit; BrightDoor never sees card details or billing address. |
| Location | **Yes — Precise or Coarse Location** | Sent to Apple's WeatherKit to fetch the forecast shown on the Home tab. Purpose: **App Functionality**. Not linked to the user's identity (no account). Not used for tracking. |
| Sensitive Info | No | Not collected. |
| Contacts | No | Read on-device only, to let the user call/text a saved contact; never transmitted. |
| User Content (photos, videos, audio, other content) | No | Milestone photos and other user content sync only through the user's own CloudKit private database. |
| Browsing History | No | Not collected. |
| Search History | No | Not collected. |
| Identifiers (user ID, device ID) | No | No account, no advertising identifier, no analytics SDKs. |
| Purchases | No (handled by Apple) | StoreKit reports subscription status to the app for feature gating; BrightDoor does not operate its own purchase records server-side. |
| Usage Data | No | No analytics SDK of any kind is included. |
| Diagnostics (crash data, performance data) | No, unless the user opts into sharing with Apple | If you don't link a crash-reporting SDK, leave this "Not Collected." If Xcode Organizer / App Store Connect crash reports are the only diagnostics (standard Apple-collected, not app-collected), that's outside this disclosure. |
| Other Data | No | Not collected. |

## Edge cases worth a second look before submitting

- **Pantry photos (Google Gemini via BrightDoor's relay).** A photo the user chooses for pantry intake, plus a random per-install ID, goes through BrightDoor's Cloudflare relay to Google's Gemini API (free tier). BrightDoor doesn't store the photo; the relay keeps only a daily count per random ID. But on Gemini's free tier Google may retain photos and use them to improve its products, so the photo is available to a third-party partner beyond the real-time request. The honest answer is likely: **User Content → Photos or Videos: Collected**, purpose **App Functionality**, **Not linked** to the user, **not used for tracking**. The random install ID is used only for rate limiting and isn't linked to identity; Apple may still count it as **Identifiers → Device ID (Not linked, App Functionality)**. Decide before submitting; moving to Gemini's paid tier (where Google doesn't use the data to improve products) would change the first answer.
- **Open Food Facts barcode lookups.** The app sends only the scanned barcode number to the free Open Food Facts API to resolve a product name. A barcode number isn't a personal identifier and isn't one of Apple's listed data types, so no disclosure line is required for it — but note it in review notes (see `docs/app-store-metadata.md`) for transparency.
- **Optional Huckleberry import.** If a user opts into Settings → "Import from Huckleberry," their Huckleberry email and password go directly from their device to Huckleberry's own servers (via the official Firebase SDK) to read their existing logs — not to BrightDoor. Because this is off by default and only activates with the user's explicit action and their own third-party account, BrightDoor does not store or receive these credentials. If Apple's current questionnaire asks about data shared with linked third-party SDKs, declare **Contact Info (email)** and **Identifiers**, purpose **App Functionality**, collection optional/user-initiated, not used for tracking. If in doubt, consult Apple's current App Privacy guidance for third-party SDK disclosures before submitting.
- **WeatherKit.** Confirm the WeatherKit entitlement is attached to the App ID in App Store Connect; the Location disclosure above assumes it's in use.

## Tracking

**"Do you or your third-party partners use data collected from this app to track users?" → No.**

BrightDoor has no advertising SDKs, no analytics SDKs, and does not share data with data brokers or ad networks. Nothing in the app meets Apple's definition of tracking.

## Summary answer for App Store Connect

- **Data Used to Track You:** None.
- **Data Linked to You:** None (no account exists to link data to).
- **Data Not Linked to You:** Location (used only for App Functionality — the weather card); likely also Photos (pantry photo identification) and possibly Device ID (the random install ID used for the daily photo limit) — see the pantry photos edge case above.

Re-verify this worksheet against the live App Privacy questionnaire in App Store Connect at submission time, since Apple occasionally renames or regroups categories.
