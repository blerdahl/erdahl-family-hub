# BrightDoor Privacy Policy

**Effective date:** December 4, 2026

BrightDoor ("the app") is built so your family's data stays yours. This policy explains what the app does and does not do with your information.

## The short version

- BrightDoor has no user accounts and keeps no database of your family's logs, lists, or calendar. Its only online pieces are a small relay that passes pantry photos to Google to identify food (see below), and the website waitlist, which stores only the email address you submit.
- Your groceries, pantry, to-dos, chores, milestones, and your own custom lists are stored with Apple CloudKit (and, only if you turn it on, copied to Apple Reminders). Your events are stored in Apple Calendar. Baby logs, measurements, and photos are stored with Apple CloudKit. All of it lives in **your own iCloud account**, synced only between devices and family members you invite.
- Sharing with a partner uses Apple's CloudKit sharing. Each parent signs in with their own Apple ID — nobody shares a login or sends their data through a third-party account.
- If you use a photo to add pantry items, that photo is sent to Google's Gemini service to pick out the food in it. That's the one time BrightDoor sends something you made to an AI provider.
- The on-device "Ask" assistant runs locally using Apple Intelligence (the Foundation Models framework). Your questions and your family's data are processed on your iPhone and are never sent to BrightDoor, Anthropic, OpenAI, or any other AI provider.
- BrightDoor does not show ads, does not use third-party analytics or advertising SDKs, and does not track you or your family across apps or websites.

## Data BrightDoor stores

| Data | Where it lives | Who can see it |
| --- | --- | --- |
| Groceries, pantry, to-dos, chores, milestones, and custom lists | Apple CloudKit, via your iCloud account (copied to Apple Reminders only if you turn on Reminders sync) | You and the family members you invite through CloudKit sharing (and anyone you've shared a synced Reminders list with) |
| Calendar events | Apple Calendar, via your iCloud account | You and anyone you've shared that calendar with |
| Baby logs (feeds, sleep, diapers), growth measurements, memories, and photos | Apple CloudKit, in your private database | You and the co-parent(s) you invite through CloudKit sharing |
| Settings, who uses this phone, appearance, and Wi‑Fi | This device only | Only this device |

None of this is sent to or stored on a BrightDoor server.

## On-device AI

BrightDoor's "Ask" feature and meal-idea suggestions use Apple's on-device Foundation Models (Apple Intelligence) when available on your iPhone. The model runs entirely on your device. Nothing you type, and none of your family's logs, calendar, or grocery data, leaves your phone to generate these answers. If Apple Intelligence isn't available or turned on, BrightDoor falls back to simple on-device matching and never substitutes a cloud AI service for these features.

## Pantry photos

When you take or pick a photo to add pantry items, BrightDoor shrinks the photo and sends it through BrightDoor's relay (a small service run on Cloudflare) to Google's Gemini API, which returns a list of the food it sees. You then choose which items to add.

- **What's sent:** the photo itself, plus a random ID made on your phone when the app is installed. The ID is only used to count how many photos each install checks per day, so the free service isn't overused. It isn't tied to your name, Apple ID, or any account.
- **What BrightDoor keeps:** nothing from the photo. The relay passes the photo along and doesn't save it. It keeps only a daily count per random ID, which is cleared each day.
- **Google:** BrightDoor uses Gemini's free tier. Under Google's terms for the free tier, Google may keep the photos and use them to improve its products, and people at Google may review them. Google's handling is covered by the [Gemini API Additional Terms](https://ai.google.dev/gemini-api/terms) and [Google's Privacy Policy](https://policies.google.com/privacy). Avoid photographing anything you wouldn't want Google to see, such as people, mail, or documents.
- **Your choice:** this only happens when you use a photo to add pantry items. You can always add items by typing or by scanning a barcode instead. If the photo can't be checked online, the app uses what your phone can find on its own.

## Website waitlist

If you join the waitlist on [brightdoorapp.com](https://brightdoorapp.com), we store the email address you type in, plus where the signup came from (for example TikTok, Instagram, X or the website link). We use it only to send you launch notes and other BrightDoor updates, including how to get 50% off your first year of Premium when the app is on the App Store. We never sell it, and we do not use it for ads or tracking.

The address is stored in BrightDoor's website database (a Cloudflare key-value store on the same account that hosts the site). It is not mixed with anything from the iPhone app, and it is not shared with other companies.

To be removed, email **brightdoorapp@gmail.com** and ask us to take you off the waitlist. We will delete your address. One email is enough.

## Location

BrightDoor asks for your location, when in use, only to show local weather on the Home tab using Apple's WeatherKit. Your location is sent to Apple to retrieve the forecast and is not stored by BrightDoor or shared with anyone else. You can deny or revoke location access at any time in iOS Settings; the weather card simply disappears.

## Contacts

If you choose a family contact (for example a doctor) so you can call or text them from the app, BrightDoor reads that contact's name and phone number from this phone's Contacts. That information stays on this phone and is never sent to BrightDoor or to any other service.

## Barcode and product lookups

When you scan a barcode in Groceries or Pantry, BrightDoor sends the barcode number to [Open Food Facts](https://world.openfoodfacts.org), a free, open database, to look up the product's name, brand, and size. Only the barcode number is sent — no personal information, account, or identifier about you or your family is included in that request. Open Food Facts is a third party and handles that request under its own privacy terms.

## No tracking, no analytics, no ads

BrightDoor does not:
- Show ads or sponsored content
- Use third-party analytics, advertising, or attribution SDKs
- Track you or your family across other companies' apps or websites
- Sell or share your data with data brokers or advertisers

BrightDoor Premium is sold through Apple's In‑App Purchase (StoreKit). Apple handles the payment; BrightDoor never sees or stores your payment details.

## Your control over your data

Settings → **Export my data** creates a JSON file with everything BrightDoor has stored for your family, which you can save or share however you like. Settings → **Delete all my data** removes BrightDoor's CloudKit data (your logs, measurements, milestones, and photos) from this phone and iCloud, and removes BrightDoor's Reminders and Calendar items. Because there is no BrightDoor account or server, deleting the app and its data from your device and iCloud is the same as deleting your account.

## Children's data

BrightDoor is a family organizer that a parent or guardian uses to track their own child's logs, growth, and milestones. This data is entered by the parent, stored only in that family's own iCloud account as described above, and is never visible to BrightDoor or any third party. BrightDoor is not directed at children and is not intended to be used directly by children.

## Changes to this policy

If this policy changes, the updated version will be posted at the link below with a new effective date.

## Contact

BrightDoor is offered by **JBJ Technologies LLC**. Questions about this policy or your data: **brightdoorapp@gmail.com**

This policy is also published at [https://brightdoorapp.com/privacy](https://brightdoorapp.com/privacy).
