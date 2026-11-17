# App Store Metadata

Field-by-field copy for the App Store Connect listing. Character counts noted are Apple's hard limits.

## App name (30 char max)

```
BrightDoor: Family Organizer
```
(25 characters)

## Subtitle (30 char max)

```
Household & Baby, Together
```
(26 characters)

## Promotional text (170 char max, editable without a new build)

```
Free forever for daily logging, lists, and calendar. Premium adds forecasts, recaps, a pediatrician PDF, and AI planning.
```
(121 characters)

## Description

```
BrightDoor is the calm, private home for running your household and your baby, together with your partner, from one app.

Most families juggle two or three apps: one for groceries and chores, one for the baby's feeds and sleep, maybe a shared calendar on top. BrightDoor puts all of it — groceries, pantry, chores, calendar, and baby logs — in a single Today view, so you always know what's next without switching apps.

PARTNERS, NOT ONE SHARED LOGIN
Each parent signs in with their own Apple ID. BrightDoor uses Apple's CloudKit sharing to keep both of you in sync — nobody has to share a password, and every item shows who added it or did it. A handoff card sums up the last few hours so the next parent on duty isn't starting from zero.

BUILT ON APPS YOU ALREADY TRUST
Groceries, pantry, chores, milestones, and your own lists sync through your own iCloud account, with optional Apple Reminders sync. Your schedule lives in Apple Calendar. Baby logs, growth, and photos sync through your own iCloud account. There's no BrightDoor account to create, and BrightDoor doesn't keep your data on its own servers — it's your data, in your iCloud.

A BABY LOG THAT KEEPS UP
Log a feed, a diaper, or a nap in a couple of taps from the Home tab, a widget, a Live Activity, or Siri. Track growth and milestones, and keep a running memory book, all in the same place as the rest of your family's day.

ON-DEVICE AI, NOT CLOUD AI
Ask BrightDoor a quick question about your family's schedule or logs, or get a meal idea for what's already in your pantry, powered by Apple Intelligence running right on your iPhone. Your family's data never leaves your device to generate an answer.

PRIVATE BY DESIGN
No ads. No third-party analytics or trackers. No account required. Export your data as a file anytime, or delete everything from this phone and iCloud with one tap.

ALWAYS FREE
Logging, lists, the full calendar (not just 30 days), partner sharing, charts, milestones, and data export are free forever — no paywall on the daily habit.

BRIGHTDOOR PREMIUM (OPTIONAL)
- Looking-ahead forecasts
- Monthly recaps
- A pediatrician-ready PDF
- Tonight's auto-plan, with chores balanced fairly between parents
- The mental-load balance view
- Extra caregivers beyond two parents
- Unlimited Ask and meal ideas
- Themes & app icons

Scan a grocery barcode and BrightDoor looks up the product name for you using the free, open Open Food Facts database. Snap a photo of your pantry and BrightDoor picks out the food for you to add. Check the weather for your day right on the Home tab, powered by Apple WeatherKit.

BrightDoor Premium is an auto-renewing subscription (monthly or yearly) managed through your Apple ID. See Terms of Use in the app for full subscription details.
```

## Keywords (100 char max, comma-separated)

```
family,baby,chores,grocery,parenting,newborn,todo,calendar,reminders,household,planner,kids
```
(91 characters)

## What's New (this version)

```
Welcome to BrightDoor! This first release brings the shared Today view, grocery and pantry lists, chores, calendar, baby logging (feeds, sleep, diapers), on-device Ask, data export, and BrightDoor Premium.
```

## URLs

| Field | Value |
| --- | --- |
| Support URL | `https://brightdoorapp.pages.dev/support` |
| Marketing URL | `https://brightdoorapp.pages.dev` |
| Privacy Policy URL | `https://brightdoorapp.pages.dev/privacy` |
| Copyright | `© 2026 Ben Erdahl` |

Support can also be reached directly at **brightdoorapp@gmail.com**.

## App Review notes

```
BrightDoor has no account system and no login screen — there is nothing for the reviewer to sign into. All data is stored in the reviewer's own iCloud account via Apple Reminders, Calendar, and CloudKit, so the app is fully usable immediately after granting permissions.

- Onboarding asks for a household name and the baby's birthdate, then offers to invite a partner via CloudKit sharing (optional — the app works solo).
- Reminders, Calendar, and Contacts access are requested at first use (Groceries/Pantry/Chores/Milestones, the Calendar tab, and tapping a contact to call/text), not at launch.
- The "Ask" tab uses Apple Intelligence (on-device Foundation Models) when available on the test device/OS. If Apple Intelligence is off or unavailable, Ask falls back automatically to a simple on-device command parser — this is expected, not a bug.
- The Home tab's weather card requires Location (When In Use) and the WeatherKit entitlement; if location is denied, the card simply doesn't appear.
- Grocery/Pantry barcode scanning calls the free, public Open Food Facts API to look up a product name; no API key is required and no personal data is sent.
- Pantry photo intake sends the user's (downscaled) photo through BrightDoor's relay (a Cloudflare Worker at brightdoor-pantry-photo.brightdoor.workers.dev) to Google's Gemini API to identify food items. The relay holds the API key, doesn't store photos, and enforces a per-install daily limit using a random install ID. The app tells the user photos are sent online, and falls back to on-device recognition if the relay is unavailable.
- Settings has an optional "Import from Huckleberry" toggle (off by default) for families who already track their baby in the Huckleberry app. It requires the reviewer's own Huckleberry account; it is not required to review any other part of BrightDoor and can be left off.
- BrightDoor Premium uses StoreKit 2 with a monthly ($4.99) and yearly ($39.99) auto-renewing subscription in one subscription group; both are configured in the attached StoreKit testing setup for sandbox review. Free features (logging, lists, calendar, partner sharing, charts, milestones, export) are never gated.
- Settings → "Export my data" and "Delete all my data" implement Apple's data access/deletion expectations without needing a server, since there is no BrightDoor account.
```
