# App Store submission checklist

Status as of November 21, 2026 (America/Chicago). App Store Connect app **BrightDoor**, id 6828502011, bundle id `com.erdahl.familyhub`, SKU `erdahl-family-hub`, primary locale en-US. iOS version **1.0** exists in **Prepare for Submission** (version id `780b87a2-8f71-4767-a4a6-aeea4712f4b0`, created October 29, 2026). Marketing version in the Xcode project is 1.0.0.

Items marked **Done** are already true in the repo or in App Store Connect. Items marked **Missing** still need work, and several of those need a decision or a click from Ben.

## Listing copy

| Item | Status | Notes |
| --- | --- | --- |
| App name | **Partial** | App Store Connect name is `BrightDoor`. Draft listing in `docs/app-store-metadata.md` recommends `BrightDoor: Family Organizer` (25 characters). Ben should pick one. |
| Subtitle | **Missing** | Not set. Recommended: `Household & Baby, Together` (26 characters). |
| Promotional text | **Missing** | Not set. Draft is in `docs/app-store-metadata.md`. |
| Description | **Missing** | Not set. Draft is in `docs/app-store-metadata.md`. |
| Keywords | **Missing** | Not set. Draft: `family,baby,chores,grocery,parenting,newborn,todo,calendar,reminders,household,planner,kids` (91 characters). |
| What's New | **Missing** | Not set. Draft is in the metadata doc. |
| Category | **Missing** | Primary and secondary categories are empty. Suggestion: **Lifestyle** primary, **Productivity** secondary. Avoid "Made for Kids." |
| Copyright | **Missing** | Suggested: `© 2026 Ben Erdahl`. |
| Support URL | **Missing in ASC; page exists** | `https://brightdoorapp.pages.dev/support` loads. Set this in the 1.0 localization. |
| Marketing / website URL | **Missing in ASC; page exists** | `https://brightdoorapp.pages.dev` loads. Optional custom domain — see `docs/domains.md`. |
| Privacy Policy URL | **Missing in ASC; page exists** | `https://brightdoorapp.pages.dev/privacy` loads. **Republish** after the November 21 privacy/terms updates (the live page still mentioned a removed Huckleberry import and the old $4.99 / $39.99 prices). Deploy uses `python3 site/build.py` then Cloudflare Pages; do not deploy until Ben says to. |
| Privacy policy content | **Done in repo** | `docs/privacy.md` updated November 21, 2026. Needs the site republish above. |
| Terms of Use | **Done in repo** | `docs/terms.md` updated with $7.99 / $49.99 / $119.99 and the 14-day yearly trial. Apple also requires a terms (EULA) link for auto-renewing subscriptions — use `https://brightdoorapp.pages.dev/terms` or Apple's standard EULA plus this URL. |

## Screenshots and preview

| Item | Status | Notes |
| --- | --- | --- |
| iPhone screenshots | **Missing** | No screenshot sets in App Store Connect. A plan is in `/workspace/brightdoor-marketing/screenshot-plan.md` (6.9" 1320×2868, fictional family Sam / Alex / Theo — never real photos of Ben's family without an explicit OK). The first three frames show in search results. |
| iPad screenshots | **Missing** | The app supports iPad, so iPad screenshots are required. The plan lists a shorter iPad set. |
| App preview video | Optional | Not started; not required to submit. |
| Demo data in screenshots | Plan only | Use the fictional names in the screenshot plan, not family names from the code or from real photos. |

## Age rating

| Item | Status | Notes |
| --- | --- | --- |
| Age rating questionnaire | **Missing** | The declaration exists but every question is still empty, so there is no computed rating yet. Override is `NONE`. The app is **not** Made for Kids (`isOrEverWasMadeForKids` is false). Keep it that way. |

Suggested answers (Ben should confirm, especially the medical question):

- Ads, contests, dating, gambling (real or simulated), loot boxes, guns, alcohol/tobacco/drugs, profanity, horror, mature themes, sexual content, unrestricted web access, social media, chat between users, shared location with other users, parental-controls feature, age assurance: **None / No**.
- User-generated content in the *public* sense: **No**. Families share lists and logs only with people they invite in their own iCloud, not in a public feed.
- **Medical or treatment information:** recommended **Infrequent**. The app shows feeding, sleep, diaper, and growth logs and can build a pediatrician PDF. The Terms say this is not medical advice. Answering Infrequent may add a Medical/Treatment Information descriptor and can raise the age rating. Answering None is only reasonable if Ben is comfortable treating this as purely organizational logging. This is a decision for Ben.
- Health or wellness topics: if the form asks this separately, same judgment as above.

## Privacy and compliance

| Item | Status | Notes |
| --- | --- | --- |
| App Privacy nutrition label | **Ready to enter; not entered yet** | Final answers are in `docs/privacy-labels.md`. Declare Precise Location, Coarse Location, Photos or Videos, and Device ID, all not linked and not used for tracking, purpose App Functionality. Tracking: No. |
| Privacy manifests | **Done in repo** (unbuilt) | App and widgets already had `PrivacyInfo.xcprivacy`. The app manifest now lists the collected types above. The Watch target was missing a manifest; `BrightDoorWatch/PrivacyInfo.xcprivacy` is added and registered in the Xcode project. |
| Export compliance | **Done in the app; confirm in ASC** | `ITSAppUsesNonExemptEncryption` is `false` in the iOS Info.plist (standard HTTPS only). |
| Uses IDFA | **Missing in ASC** | Set **No**. `usesIdfa` is still empty on the 1.0 version. The app does not use the advertising identifier. |
| Content rights | **Missing** | `contentRightsDeclaration` is empty. BrightDoor does not include third-party licensed media of its own; user photos stay in the user's iCloud. |
| Camera / photo permission strings | **Done in repo** (unbuilt) | They no longer claim every photo stays on the phone. Pantry photo intake is disclosed. |

## Sign-in, accounts, and review

| Item | Status | Notes |
| --- | --- | --- |
| Sign in with Apple | **Not required** | There is no BrightDoor account and no third-party login (the old Huckleberry import was removed). |
| Account deletion / data export | **Done in the app** | Settings has **Export my data** and **Delete all my data**. Mention both in review notes. |
| Review notes | **Drafted; not entered** | Draft is in `docs/app-store-metadata.md`. No login for the reviewer. They need an iCloud account on the device for CloudKit, Reminders, and Calendar. |
| Review contact / demo account | **Not required** | No demo login. Add a contact email (`brightdoorapp@gmail.com`) and phone in the review details form. |
| Review details in ASC | **Missing** | `appStoreReviewDetail` is empty. |
| Build attached to 1.0 | **Missing** | The 1.0 version has no selected build. A later TestFlight build (after Ben approves a build that includes this work) must be attached before submit. |

## Premium / business

| Item | Status | Notes |
| --- | --- | --- |
| Subscription group and products | **Missing** | None exist in App Store Connect. Exact plan and product IDs are in `docs/premium-subscriptions.md`. Do not create them until Ben approves. Script: `scripts/create_premium_products.py` (dry-run only unless Ben says otherwise). |
| Paid Apps agreement, banking, tax | **Unknown via API; Ben must check** | `GET /v1/agreements` is not available. Ben (Account Holder) should open App Store Connect → **Business → Agreements** and complete Paid Apps, banking, and tax. Until Paid Apps is Active, paid products cannot be created and the paywall stays unavailable. |
| Subscription terms in the app / site | **Done in repo** | Terms updated to the prices the code already uses. Republish the site. |
| Legal seller | **Done** | Ben Erdahl, until he forms a business. |

## App icon

| Item | Status | Notes |
| --- | --- | --- |
| 1024×1024 App Store icon | **Done** | `AppIcon.png` is 1024×1024 RGB, no alpha channel. Dark and tinted 1024 variants are also RGB with no alpha. |

## Domain

| Item | Status | Notes |
| --- | --- | --- |
| Custom domain | **Optional; not bought** | See `docs/domains.md`. `brightdoorapp.com`, `brightdoor.app`, `brightdoorfamily.com`, and `brightdoor.family` appear available. `getbrightdoor.com` is already registered. The pages.dev URLs are enough to submit. |

## Suggested order of work that still needs Ben

1. Confirm Premium prices ($7.99 / $49.99 / $119.99 and the 14-day yearly trial) and whether Apple Family Sharing stays off.
2. Accept the Paid Apps agreement and finish banking and tax.
3. Confirm the privacy label answers and the age-rating medical question.
4. Pick the App Store name (`BrightDoor` vs `BrightDoor: Family Organizer`) and category.
5. Say when to republish the privacy and terms site, and whether to buy `brightdoorapp.com` (and maybe `brightdoor.app`).
6. Say when to create the subscription products (the script is ready, unused).
7. Approve a TestFlight build that includes the privacy-manifest and permission-string changes, then attach that build to version 1.0.
8. Screenshots, listing copy pasted into App Store Connect, review notes, and submit.
