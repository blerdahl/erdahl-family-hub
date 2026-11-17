# BrightDoor

BrightDoor is a native SwiftUI app for iPhone (iOS 17 and later). It is a front end for the lists and calendars a family shares. Apple Reminders and Calendar stay the source of truth, so a change on one iPhone shows up on the other through iCloud.

The Xcode project is `ErdahlFamilyHub.xcodeproj`. The app target is **Erdahl Family Hub**, bundle identifier `com.erdahl.familyhub`, deployment target iOS 17.0. The phones get the app through TestFlight. Codemagic supplies the Mac that builds it.

## Install with TestFlight (no Mac)

The developer starts a build. Testers install it with Apple’s TestFlight app. The workflow file is `codemagic.yaml` (workflow id `testflight`). The steps it runs are in `scripts/testflight_codemagic.sh`.

GitHub Actions is not the build path. `.github/workflows/testflight.yml` is disabled and kept only as a record of the signing steps. Do not turn it back on.

Use these exact values when App Store Connect asks:

| Field | Value |
| --- | --- |
| App name | BrightDoor |
| Bundle ID | `com.erdahl.familyhub` |
| SKU | `erdahl-family-hub` |
| Apple team | `R6WDL985SY` |

### One-time setup

1. Sign in to [App Store Connect](https://appstoreconnect.apple.com) with the Apple ID enrolled in the Apple Developer Program.
2. The API key has to be an **Admin** team key. The build creates the distribution certificate and the App Store profile, and Apple only lets an Admin key do that. An App Manager key can upload a finished build, but it cannot create the certificate, so the job stops before the compile. Check **Users and Access → Integrations → Team Keys**. If the key says App Manager, generate a new one with Access set to **Admin**, download the `.p8` once, and update `ASC_KEY_ID` and `ASC_API_KEY_P8`. Update `ASC_ISSUER_ID` too if Apple shows a different issuer. The team id stays `R6WDL985SY`. Revoke the old key after the new values are saved.
3. In [Codemagic](https://codemagic.io/apps), add this repository and choose the `codemagic.yaml` configuration. Open the app’s **Environment variables** tab and create a group named `app_store_connect`. Add these four variables and mark each one **Secret**:
   - `ASC_ISSUER_ID` — the issuer ID on the Integrations page
   - `ASC_KEY_ID` — the 10-character key ID
   - `ASC_TEAM_ID` — `R6WDL985SY`
   - `ASC_API_KEY_P8` — the full `.p8` text, including the `BEGIN PRIVATE KEY` and `END PRIVATE KEY` lines
   If the private key was pasted as one long line, the build puts the line breaks back before it writes `AuthKey_<key id>.p8` in a private folder. The log does not print the key. Keep the `.p8` out of pull requests, issues, and chat. The values stay in the Codemagic UI. They are not in the repository.
4. Create the app record. The build registers the bundle ID, and it cannot create the App Store Connect app itself. Choose **Apps → Add Apps** (the + button) and enter: platform **iOS**, name **BrightDoor**, primary language **English (U.S.)**, bundle ID **com.erdahl.familyhub**, SKU **erdahl-family-hub**, full access. The App Store listing can stay blank. TestFlight does not need a public release.
   The first build registers the bundle ID if it is missing. You can also register it yourself at [Identifiers](https://developer.apple.com/account/resources/identifiers/list) with the same ID and the name **Erdahl Family Hub**, then create the app record. Create the app record before the upload step, or the upload stops and asks for it.

### Run a build

A push to `main` does not upload. Start the workflow when a change should go to TestFlight.

1. Open the app in [Codemagic](https://codemagic.io/apps) and choose **Start new build**.
2. Pick the branch (usually **main**) and the workflow **BrightDoor TestFlight** (`testflight`).
3. Start the build. The machine is a Mac mini with Xcode 26.6. It signs with an App Store distribution profile, which does not need any iPhone registered to the Apple account. The marketing version stays **1.0.0**. The build number is `7000 + PROJECT_BUILD_NUMBER * 100 + 1`. Codemagic’s project build number starts at 1, so the first upload is **7101**, then **7201**, and so on. That stays above the last GitHub Actions TestFlight build, **6701**.
4. When the build is green, wait for Apple to finish processing. The build usually shows under the app’s **TestFlight** tab 10 to 30 minutes later.

The build downloads Swift packages, so it still builds after the Huckleberry tab adds the Firebase package.

### Add family members as internal testers

Internal testers skip Apple’s beta review.

1. App Store Connect → **Users and Access** → **People** → **+**. Invite the tester’s email. Developer, Marketing, App Manager, or Admin is enough. They accept the email.
2. Open **Apps → BrightDoor → TestFlight → Internal Testing**.
3. Open the internal group. Create one named **Family** if the list is empty. Add the testers. Turn on automatic distribution for that group when the switch is there, so each new build reaches them on its own.
4. On the tester’s iPhone, install **TestFlight** from the App Store, open the invite, accept it, and install **BrightDoor**.
5. The first launch asks for Calendars, Reminders, and Contacts. Shared lists are still shared from the Reminders and Calendar apps, as described in **Before you build**. Notifications, the camera, and the photo library are asked later, when a reminder or a recipe photo needs them.

### Builds last 90 days

A TestFlight build stops opening 90 days after upload. Codemagic does not start this workflow on a timer or on a push. Before day 90, start a build from **Start new build** so testers can update. The current build keeps working until it expires.

Each run creates a fresh Apple Distribution certificate and an App Store provisioning profile. An App Store profile does not list iPhones, so nobody registers a device. The private key exists only on that temporary Mac. Apple only allows a few distribution certificates, so the next run deletes the previous one and makes another. Leave distribution certificates to this workflow.

If TestFlight shows **Missing Compliance** on a build, open the build and answer that the app does not use non-exempt encryption. The project already sets that. The app uses the Keychain and ordinary HTTPS, which are exempt.

### If the build fails

- **HTTP 403** while registering the bundle ID or the certificates: the API key is not an Admin key. Generate an Admin team key and update the Codemagic variables, then start the build again.
- **No suitable application records**: the app record is missing. Add it with the name, bundle ID, and SKU above, then start the build again.
- **Bundle ID is unavailable**: `com.erdahl.familyhub` belongs to another developer account. Pick a new ID before creating the app record, and use that same ID in the Xcode project.

## What stays in sync

| Tab | Stored in | Reaches the other phone |
| --- | --- | --- |
| Home | Not stored. It summarizes the other tabs | The lists and calendars underneath do |
| Groceries | Reminders list **Groceries**. Who an item is assigned to is a line in the notes (`Assigned: <adult id>`). An aisle override is a line such as `Aisle: Produce` | Yes, once that list is shared in the Reminders app. The assignment and aisle lines sync with the notes. The grouped-or-flat switch stays on this iPhone |
| Pantry | Reminders list **Pantry**, one incomplete reminder per item. Optional `Qty:`, `Unit:`, and `Category:` lines in the notes | Yes, once that list is shared. The app creates it the first time it is needed. Share it from the Reminders app the same way as Groceries |
| Ask | Not stored. It reads the lists, calendars, and the Huckleberry summary already on this phone | No. Each phone asks on its own |
| To-Dos | the **House** and **Tasks** lists (starter lists you can rename or delete), plus any lists you add, with the same assignment line in the notes. Repeating chores are reminders on the house list, with a repeat rule and notes lines such as `Chore-ID` and `Rotate: alternate` | Yes, once those lists are shared |
| Milestones | Reminders list **Milestones**. Each entry is a completed reminder with structured notes. A doctor visit is also a calendar event | Yes, once that list is shared, and once the calendar for the visit is shared |
| Schedule | Every calendar turned on in Settings | Yes, once that calendar is on the iPhone (a shared iCloud calendar, or an account such as Google) |
| Family | The Contacts app on this iPhone | No. Choose the family and care contacts on each phone |
| Wi-Fi | This iPhone’s Keychain | No. Use **Share** on the Wi-Fi tab to send a network to the other phone |
| Kids | Huckleberry, read-only, for diapers and feeds. Milestones are separate and live in Reminders | The same Huckleberry account, after each phone signs in. Logging a diaper or feed stays in the Huckleberry app. Milestones sync through the Milestones list |

Who uses this phone (which parent), night mode, the grocery aisle grouping switch, the notification switches, and the digest time stay on that iPhone. They are not the shared lists.

The app cannot send a Reminders or Calendar share invite. Sharing is done in Apple’s Reminders and Calendar apps, with the same Apple ID that owns the list or calendar.

Settings only remember which lists, calendars, and people this phone should show. Those choices are not the shared data.

## Before you build

On the iPhone that already has the household lists:

1. Open **Settings → [your name] → iCloud** and turn on **Reminders**, **Calendars**, and **Contacts**.
2. Open **Reminders**. Confirm these lists exist:
   - `Groceries`
   - `House To-Dos`
   - `Tasks`
   - `Milestones` (created from the Kids page the first time you log one; share it the same way)
   - `Pantry` (created the first time you open Pantry or check off a grocery; share it the same way)
3. Open each list, tap the share button, and invite the other parent’s Apple ID. They accept the invite in Reminders on their iPhone.
4. In **Calendar**, share your partner’s calendar with you, or add their account on your iPhone. The steps are in the next section, **A partner’s calendar**. Events saved on “On My iPhone” do not sync.

If a list name on the phone is different, leave it. The app’s Settings screen can point each slot at the real list.

## A partner’s calendar

The schedule can show more than one calendar. Each event keeps that calendar’s color, and the calendar name sits under the title. If the same event is on two calendars (same name, same start, and same end; extra spaces and capitalization don’t count), it is listed once and both names are shown.

The first time the app runs, it turns on every calendar except Birthdays and read-only calendars whose names contain “holiday” (such as US Holidays). Those fill the week with contact birthdays and public holidays. Turn them back on in Settings if you want them. When a new calendar appears later, it turns on by itself unless it looks like holidays or birthdays, so a partner’s calendar does not need another visit to Settings. The choice is saved on that iPhone.

The Hub cannot send a calendar invite. A partner’s events reach your phone only after their calendar is on your phone. Either of these works. Checked against Apple’s iPhone User Guide (Share iCloud calendars, and Set up multiple calendars).

**Share an iCloud calendar.** This is the one to use when their calendar is in iCloud. On their iPhone, open the **Calendar** app, tap **Calendars** at the bottom, tap the info button next to that iCloud calendar, tap **Add Person**, and enter the other parent’s Apple Account email. They accept the invite. The calendar then shows up under iCloud on their phone. **Add Person** is only there for iCloud calendars. A Google calendar does not offer it.

**Add their Google account.** On your iPhone, open **Settings → Apps → Calendar → Calendar Accounts → Add Account → Google**, and sign in to their Google account. On iOS 17 the same screen is **Settings → Calendar → Accounts → Add Account → Google**. Their Google calendars then appear in the Calendar app and in the Hub. Turn off any you do not want under the gear → **On the schedule**.

iCloud Calendar has to be turned on for a shared iCloud calendar. On iOS 17 and later: **Settings → [your name] → iCloud → See All** (or **Show All**) **→ iCloud Calendar**, then turn on **Use on this iPhone**.

## Open the project on a Mac

A Mac is optional. TestFlight is how the phones get the app. Use this section when a phone is plugged into a Mac.

Xcode does not run on Windows or Linux.

1. Install **Xcode** from the Mac App Store. The project opens in Xcode 15.4 or any later Xcode. Use a current Xcode if the iPhone is on a new iOS version; older Xcode builds often cannot install onto a newer phone. Installing Command Line Tools alone is not enough.
2. Copy this folder onto the Mac (clone the repo, or copy the whole directory).
3. Double-click `ErdahlFamilyHub.xcodeproj`. Xcode opens the **Erdahl Family Hub** scheme.
4. In the toolbar, set the run destination to a connected iPhone, or to any iPhone simulator, if you only want to look at the layout. The simulator has no real iCloud Reminders, so the shared-list features need a real iPhone signed into iCloud.

The project uses automatic signing. The team is `R6WDL985SY`, the same team the TestFlight workflow signs with. On a Mac signed into a different Apple ID, pick that team instead. Leave the bundle ID as `com.erdahl.familyhub` so the build stays the TestFlight app.

The first build also downloads the Firebase iOS SDK (Auth and Firestore) with Swift Package Manager. The Mac needs a network connection for that. The package is pinned to Firebase **11.11.0**, which resolves in Xcode 15.2 and later. Firebase 11.12 and newer need Xcode 16.2, so leave the pin in place if the Mac is still on Xcode 15.

## Sign with a free Apple ID

A free Apple ID can install the app on a phone you plug into the Mac. It cannot upload to TestFlight or the App Store.

1. In Xcode, open the **ErdahlFamilyHub** project, select the **ErdahlFamilyHub** target, and open **Signing & Capabilities**.
2. Check **Automatically manage signing**.
3. Choose **Team** and pick the **Personal Team** for the Apple ID, or choose **Add an Account…** and sign in with the Apple ID.
4. If Xcode says the bundle identifier is not available, change **Bundle Identifier** from `com.erdahl.familyhub` to something unique, such as `com.yourname.familyhub`. It only has to be unique to that Apple ID. Do not add capabilities. Reminders, Calendar, Contacts, and Keychain do not need extra entitlements, which is why a free Personal Team can sign this app.
5. Connect the iPhone, unlock it, and tap **Trust** if the Mac asks. On the iPhone, turn on **Settings → Privacy & Security → Developer Mode**, then restart if iOS asks.
6. Choose that iPhone as the run destination and press **Run** (the play button).
7. The first launch may fail until the phone trusts the developer. On the iPhone open **Settings → General → VPN & Device Management**, tap the Apple ID, and tap **Trust**.
8. Press **Run** again.

A free provisioning profile expires after **7 days**. When the app stops opening, connect the phone and press Run again. Repeat that whenever it expires.

A second phone can run the same build only if that phone is also plugged into this Mac and registered by Xcode. A free account cannot email anyone a lasting install.

## Sign with the Apple Developer Program ($99/year)

The [Apple Developer Program](https://developer.apple.com/programs/) is $99 USD per year. Enroll with the Apple ID that should own the app. Approval can take a day or two.

After the membership is active:

1. In Xcode, **Settings → Accounts**, sign in with that Apple ID and download the manual profiles if Xcode offers to.
2. On the target’s **Signing & Capabilities** tab, select that paid team instead of the Personal Team. Leave **Automatically manage signing** on.
3. Keep the bundle identifier, or change it once and leave it. The identifier you archive with is the one App Store Connect uses.

The paid membership is what TestFlight uses. The Codemagic workflow signs with team `R6WDL985SY`. Start a new build before the 90-day TestFlight limit. The steps are in **Install with TestFlight** above.

## Install on your iPhone

TestFlight is the install path for both phones. The steps below are for a phone plugged into a Mac.

1. Complete the signing steps above.
2. Connect the iPhone, select it in the Xcode toolbar, and press **Run**.
3. The first time each tab needs data, iOS shows a permission alert. Allow:
   - **Reminders** (full access) for Groceries and To-Dos
   - **Calendars** (full access) for Schedule
   - **Contacts** for Family
   - **Notifications**, when you choose who uses this phone or turn reminders on in Settings
   - **Camera** and **Photos**, if you photograph a recipe, a barcode, or a shelf for the pantry
4. Wi-Fi does not ask for a location or network permission. The name and password are typed in and stored in the Keychain.

If an alert was denied, the tab offers **Open Settings**. Turn the matching switch on under **Settings → Privacy & Security**, then return to the app.

## Share the app with your family

Follow **Install with TestFlight** above. That is the build testers install. On a Mac already signed into team `R6WDL985SY`, **Product → Archive → Distribute App → App Store Connect** still uploads, and the project already answers the export-compliance question.

On the other phone, accept the shared Reminders lists and the shared calendar, then allow Reminders, Calendars, and Contacts when the app asks. In **Settings** (the gear on any tab), point Groceries, House to-dos, and Tasks at the shared lists if the names differ, and choose the family contacts again. Under **On the schedule**, turn on any calendar that should show in the week. Birthdays and read-only holiday calendars start off. Wi-Fi passwords are per phone; use **Share** from one phone or type them on the other.

A new build is a new Codemagic run of the TestFlight workflow. The workflow raises the build number. Testers update inside TestFlight.

## Using the app

The gear on every tab opens Settings.

- **Home.** A grid of glanceable cards: overdue count, groceries left, tasks done today, and the baby’s feeds, plus the next few events. Tap a card to open that tab.
- **Groceries.** Items come from the Groceries list. Type in the bottom field and return to add, check an item off, and swipe to delete. Checked items are completed reminders, and checking one off adds or merges it into Pantry. A row that is already stocked shows **In pantry**. Assign a parent from the menu; the row shows a colored initial. Filter with All, Mine, or a parent’s name. Unassigned is in the filter menu. The grid button groups open items by aisle, with an icon on each section. Pick a section from the item menu to override it. That writes `Aisle: Produce` (or another section) into the notes. Automatic removes the line. The box button opens Pantry. **Add from recipe** takes a link, pasted text, or a photo. Lines already in the pantry start unchecked and show **In pantry**. **Cooked it** takes every matching pantry item down. **Used ingredients** does that for the checked lines.
- **Pantry.** One open reminder per item on the shared Pantry list, grouped by aisle. Search, type to add, and swipe **Used up** to remove. The barcode button scans a package or reads shelf photos. Nothing is saved until you tick the review list. See **Pantry intake** below.
- **Ask.** A chat tab. On a phone where the on-device model is available, it can check tasks, groceries, the pantry, the schedule, and the baby’s latest summary, and it can add a task or a grocery. Otherwise it answers a few set phrases. See **Ask** below.
- **To-Dos.** A single field at the top: type and return to add. Open items are grouped into a section per Reminders list, each with that list's calendar color dot and name, sorted by due date within the section. The assignee shows as a colored initial. Filter by list or by person; Unassigned is in the person menu. Swipe to complete, edit, or delete. Due dates and notes are in the edit sheet. Completed items stay collapsed. Assignment is still `Assigned: <adult id>` in the notes. **Chores** are repeating reminders on the house list. Add one from the menu. See **Recurring chores** below. House and Tasks are starter lists: rename or delete them from each section’s ⋯ menu. **New list** at the bottom adds your own (Costco, Packing, Projects, anything); each shows as its own section below the others and works exactly the same way. They sync to the other phone the same as everything else.
- **Schedule.** Day view shows one day with a week strip. Week view shows seven columns. The color on an event is its calendar’s color, and the calendar name is under the title. Choose which calendars appear under Settings → On the schedule. They are grouped by account. Add an event with the plus button, or tap an event to edit it. Pick the calendar before saving. Repeating events change or delete the one occurrence you opened. If the same event is on two calendars, saving changes the copy you can edit.
- **Family.** In Settings, show either a Contacts group or a hand-picked set of people. Tap a person to call or text. Doctors and pediatricians are chosen from contacts and listed in their own section. Removing someone there only clears the label in this app.
- **Wi-Fi.** Add the network name and password. Show or hide it, copy it, or share it through the system share sheet. Deleting a row removes it from this iPhone’s Keychain.
- **Kids.** A dashboard of the baby’s diapers and feeds from Huckleberry, plus milestones you log here. See below.
- **Siri.** Shortcuts for groceries, overdue tasks, new tasks, and the baby’s last feed. See **Siri and Shortcuts** below.
- **Notifications.** In Settings, choose who uses this phone. Due reminders and a daily digest can each be turned off. The digest defaults to 6:00 PM Central. See **Task reminders** below. Night mode is in Settings too. See **Appearance** below.

## Kids and Huckleberry

Parents can log diaper changes and feeds in the [Huckleberry](https://huckleberrycare.com/) app. The Kids tab shows a summary of that data. It does not log anything. A new diaper or feed is still entered in Huckleberry, and this app only reads it.

The summary shows:

- how long since the last diaper, and whether it was pee, poo, or both
- how many diapers were logged today
- how long since the last feed, and whether it was nursing, a bottle, or solids
- today’s bottle total, in the ounces or milliliters saved on the Huckleberry account
- how many feeds were logged today
- the average gap between feeds over the last 7 days, once two feeds are in that window
- charts for the last 7 days: feeds per day, bottle milk per day when a bottle has an amount, and diapers per day as wet, dirty, or both
- a short list of today’s recent diapers, feeds, and pumps

A diaper logged as both is counted once, in both, not also as wet and dirty. Dry diapers appear on the chart only when Huckleberry logged one. Nursing has a duration, not a volume, so it is not turned into ounces. If the week has no bottle amount, the milk chart is left out.

“Today” follows the iPhone’s time zone. On their phones that is America/Chicago. Pull to refresh, bring the app back to the front, or leave it open. A live listener also updates the tab when Huckleberry changes. The “12 min ago” labels tick forward about once a minute while the tab is open.

### Sign in

1. Open **Kids**, or the gear on any tab, and find **Huckleberry**.
2. Enter the email and password for the Huckleberry account that has your child.
3. Tap **Sign In**.

The email, password, refresh token, and ID token are stored in this iPhone’s Keychain. They are not stored in UserDefaults and they are not in this repo. **Sign Out** removes that Keychain item and the Firebase session. Each phone signs in on its own. The Hub does not sync the Huckleberry password through iCloud.

### This connection is unofficial

Huckleberry does not offer a public API. The Hub talks to Huckleberry’s Firebase project (`simpleintervals`) the way the community clients do: email and password sign-in, then read-only Firestore reads through the official iOS SDK. Plain REST reads are blocked by Huckleberry’s security rules, so the SDK is required. The field names for diapers (`pee`, `poo`, `both`, `dry`), nursing, bottles (`amount` and `units`), and pumps come from those clients and can change whenever Huckleberry ships an update.

If sign-in fails, the network drops, or the data no longer matches, the Kids tab shows the problem and the rest of the Hub keeps working. Groceries, to-dos, the schedule, family, and Wi-Fi do not depend on Huckleberry.

There is no `GoogleService-Info.plist`. The Firebase API key, project id, and app id are the public client values already published by the Huckleberry apps, and they are hardcoded in `HuckleberryFirebaseConfig.swift`. They are not secrets. The iOS SDK refuses an app id whose platform segment is `android`, which is the id the other clients publish, so this app passes the same project number and hash with an `ios` segment. If Huckleberry starts requiring a registered iOS app id, or restricts the API key to their own bundle id, sign-in will fail until that config is updated. No Huckleberry password belongs in the repo.

An in-progress nursing or pump timer shows up here after it is saved in Huckleberry, not while the timer is still running.

The day’s totals, the time-since labels, the ounce/milliliter conversion, the 7-day charts, the assignment line, aisle names, chore rotation, milestone notes, ingredient parsing, recipe JSON-LD extraction, the Ask phrase parser, pantry merge and decrement, pantry-aware grocery dedupe, Open Food Facts parsing, and photo-candidate dedupe are covered by the **ErdahlFamilyHubTests** target. On a Mac, **Product → Test** runs them.

## Siri and Shortcuts

Ten shortcuts (Apple's maximum) are registered with the system, so they show up in Shortcuts and Siri without a separate setup step. Each phrase includes the app name. After a new TestFlight install, iOS can take a few minutes to index them.

- **Add to Groceries.** “Add to groceries in BrightDoor.” Siri then asks what to add. It writes that item on the Groceries list. A title that matches an open item, using the same comparison as recipe import, is skipped.
- **What’s overdue.** “What’s overdue in BrightDoor” reads incomplete House to-dos whose due date has passed, including chores. “What’s overdue for me in BrightDoor” is the same shortcut with **For: Me**, and keeps only the person chosen under **Who am I** on this phone. The Only Mine switch in the Shortcuts app does the same thing. If Who am I is not set, that one asks you to set it.
- **Add a task.** “Add a task in BrightDoor” asks for the title, then adds a House to-do with no due date.
- **Add to a custom list.** “Add to Costco in BrightDoor” (or “Add to my Packing list in BrightDoor”) names one of your own lists, then Siri asks “What should I add?” “Add to a list in BrightDoor” asks which list first. Apple only allows one spoken value per phrase, so “Add milk to Costco” in one sentence isn’t possible. Lists themselves are created and renamed in the **Your lists** section on the To-Dos tab; new or renamed lists can take a moment before Siri recognizes the name.
- **When did the baby last eat.** “When did <child> last eat in BrightDoor” speaks the last feed from the Huckleberry summary this phone has loaded. Open the Kids tab once so that summary exists. It does not log a feed, and it does not call Huckleberry at the moment you ask. Pull to refresh on the Kids tab after a new feed in Huckleberry.

Siri speaks the answer. The Shortcuts app also gets the same text back as the result. The shortcut uses this phone’s Reminders access and this phone’s Who am I. It does not change the other phone’s settings.

## Grocery aisles

Open groceries can be grouped into Produce, Meat & Seafood, Dairy & Eggs, Bakery, Pantry, Frozen, Beverages, Household, Baby, and Other. The group is chosen from words in the item name. “Frozen broccoli” stays in Frozen. “Chicken broth” stays in Pantry. “Eggs” are dairy and “eggplant” is produce. Anything the list doesn’t recognize goes in Other.

Checking a grocery off stocks Pantry under the same item name. “2 cups milk” and “milk” are the same item. A recipe line that matches the pantry is left unchecked, with an **In pantry** badge.

The guess is not stored. Both phones classify the same title the same way. An override is stored, as one line in the reminder notes:

```
Aisle: Produce
```

The menu on an item writes that line, or **Aisle: Automatic** removes it. The line is kept when you change the assignee. Recipe items are classified from the ingredient line the same way. The grid button on Groceries turns grouping off and shows one flat list, with the section name under each item. That choice is saved on this phone only.

## Pantry

Pantry is a Reminders list named **Pantry**. The app creates it if it is missing. Share it from the Reminders app so both phones see the same stock. Each item is one incomplete reminder. Quantity, unit, and category are notes lines:

```
Qty: 2
Unit: cup
Category: Dairy & Eggs
```

No category line means the aisle is guessed from the name, the same way groceries are. Checking off a Groceries item merges it in. A later check of the same item adds to the quantity when the units match. **Used up** deletes the reminder. **Cooked it** on a recipe takes every matching item down, and **Used ingredients** does that for the lines you checked. A counted item goes down by the recipe amount, or by one when the line has no amount. It is removed at zero. An item with no quantity is removed. A cup is not subtracted from a can.

### Pantry intake

The barcode button on Pantry scans a package, or takes photos of the fridge or cabinets (camera or the photo library, several at a time). You review a checklist and tick, edit, or add names. Nothing is written to Pantry until you save.

What it can recognize, all on this phone except the barcode name:

- A barcode the camera can see, or a barcode in a photo, when the free Open Food Facts catalog has that product. The lookup is `https://world.openfoodfacts.org` and needs no key.
- Printed words on a package, from the on-device text reader. When the on-device model is available it may turn that text into a list of item names. Otherwise the app keeps short lines and drops nutrition panels and slogans.
- A coarse food label from the on-device image classifier, and only when that label is food and the score is at least 0.2. Banana, pizza, and ice cream can show up. A plate, a store, or a car does not.

What it cannot recognize:

- A jar, leftover container, or bag of produce with no readable words, no barcode, and no food label the classifier knows.
- A product Open Food Facts has never seen. The code is not saved as an item.
- A reliable brand, quantity, or “we are out” from a blurry shelf photo.
- Anything that would need a paid or keyed cloud model. There isn’t one.

## Ask

The Ask tab is a short chat. When the on-device model is available it can look up overdue and open tasks (optionally for a parent, or you), add a task, add a grocery without duplicating one already on the list, list groceries, check the pantry, read today or this week, and read the baby’s latest summary: last feed, last diaper, and today’s counts. It only repeats what those lookups return. Replies stream in when they can.

When that model is off, still downloading, not supported on the phone, or the system is older, Ask uses a few fixed phrases instead, with suggestion chips: “add eggs”, “add milk and bread to groceries”, “add task take out trash for <name>”, “what’s overdue”, “what’s overdue for me”, “do we have eggs”, “when did <child> last eat”, and “today’s schedule”. One line on the screen says why the full chat is off. The chat is not shared between phones.

## Recurring chores

Chores are real repeating reminders on the House list. The repeat rule is an EventKit recurrence rule, daily or weekly on a chosen weekday, so the Reminders app shows them as repeating too. Notes carry the template:

```
Chore-ID: …
Rotate: alternate
Assigned: <adult id>
```

`Rotate: alternate` is omitted when the chore does not swap. Checking a chore off in the Hub completes that occurrence and creates the next one with the same repeat rule. If alternate is on, the next occurrence is assigned to the other person. The first parent goes to the second, and back. Nobody stays nobody unless you turn alternate on in the editor, which starts the series with the first parent. A line `Rotated-From:` records which completion already caused a swap, so a refresh does not swap twice. If the chore is completed in the Reminders app and the next copy still has the same person, the next time the Hub reloads it moves the assignee once.

The suggestions are Wash bottles (daily), Laundry (Saturday), Trash night (Thursday at 7:00 PM), and Change crib sheets (Sunday). Add any of them from the To-Dos menu, or use **New chore**. Edit a row to change the title, the day, the time, the person, or alternate. Delete removes the upcoming reminder. Completed turns stay on the list in Reminders. Open chores sit in the date groups with the other to-dos, and completed chore turns stay out of the collapsed completed section.

A date without a time is due that day and, if it is assigned to this phone or to nobody, notifies at 9:00 AM. A time notifies at that time. That is the same rule as other to-dos.

## Milestones

Milestones are not in Huckleberry. They are completed reminders on a Reminders list named **Milestones**, so they sync once that list is shared the same way Groceries is shared. The app can create the list from the Kids page. If it lands in iCloud, share it from the Reminders app. Each reminder’s notes are the record:

```
Milestone: weight
Date: 2026-10-29
Value: 8 lb 6 oz
Note: checkup
```

The kind is `weight`, `length`, `head`, `doctor`, `vaccine`, or `first`. A date is `yyyy-MM-dd`. A doctor visit uses `yyyy-MM-dd HH:mm`. The value is the weight, length, head size, visit name, vaccine, or the first. The note is optional. A doctor visit also stores `Event-ID:` after the calendar event is saved.

Weight can be written as `8 lb 6 oz`, `8.4 lb`, `3.8 kg`, `3800 g`, or a bare number of pounds. The chart converts everything to pounds. 8 lb 6 oz is 8.375 lb. Length, head size, vaccines, and firsts stay as the text you typed.

A doctor visit is added to the calendar chosen under Settings → New events, titled with the child’s name, `·`, and the visit name, lasting one hour, with a Calendar alert 24 hours before the start. That alert is the Calendar app’s alarm, so calendar notifications have to be allowed. If the calendar can’t be written, the milestone is still saved and the Kids page says the event was not added. Deleting the milestone removes the reminder and, when the event id is still in the notes, the calendar event.

## Appearance

The palette is warm: terracotta, cream, and a dim gold, with a color for each parent from Settings > Family. Those colors are the assignee chips, the Home to-do bars, and the stripe on a schedule event whose calendar is named for that parent. A calendar named for both, or for neither, keeps that calendar’s own color.

Dark mode uses a near-black warm background, a slightly lighter card, and muted versions of the same colors, meant to be readable at 3 AM without a bright white screen. It follows the iPhone’s appearance. **Night mode** in Settings forces that dark palette even when the iPhone is set to light. Night mode stays on this phone.

The app icon is a house and a heart on a terracotta field. It is a 1024×1024 PNG with no transparency.

## Task reminders

Reminders are local notifications on this iPhone. There is no server.

In Settings, set **Who am I** to yourself. **Mine** and the reminders use that choice. The other phone sets its own.

- **Due reminders.** An incomplete reminder assigned to this phone, or assigned to nobody, with a due date, gets a notification at that time. A date without a time notifies at 9:00 AM on that day. If the Reminders app already has an alarm on that item, this app does not add a second one. A reminder assigned to the other person does not notify this phone. An unassigned reminder can notify both phones, because each phone treats “nobody” as its own list.
- **Daily digest.** Once a day, at the time in Settings (6:00 PM Central unless you change it), a notification lists overdue and due-today reminders assigned to this phone. Unassigned reminders are not in the digest.

The list inside those notifications is rebuilt when the app launches, when it comes back to the front, when Reminders changes, and when iOS runs a background refresh. iOS decides whether a background refresh runs. It is best-effort. A day the phone does not open the app and does not get a refresh can show a digest from the last rebuild, or skip it if nothing was scheduled. Turning the switches off removes the notifications this app scheduled. iOS allows only a limited number of pending notifications, so the soonest due reminders are the ones that get a time.

## List names

The house list’s Reminders mirror default is the name `House To-Dos` (older installs keep matching their original list name). Matching ignores capitalization and treats a straight apostrophe the same way. If the list was renamed, choose it under Settings → Reminders. **Reset to default names** clears a saved choice and looks up the original names again.

## Troubleshooting

**Xcode will not sign.** Select a Team. If the bundle id is taken, change it. A free account must be the Apple ID signed into Xcode; a paid team must show as active, not “pending”.

**The phone says the developer is not trusted, or Developer Mode is off.** Trust the Apple ID under **Settings → General → VPN & Device Management**, and enable **Developer Mode** under **Privacy & Security**.

**The app opens and then refuses to launch a week later.** The free profile expired. Connect the phone and press Run again. A TestFlight build lasts 90 days. Start the Codemagic TestFlight build again and update inside the TestFlight app.

**Reminders or Calendar says access is denied.** Open iOS Settings from the button on that tab and allow full access. Write-only Reminders access is not enough, because the app has to read the lists.

**A list is missing.** Create it in Reminders, or use the create button on that tab. A list created into iCloud still has to be shared from the Reminders app. A list created “On My iPhone” will not appear on the other phone. Then pick the shared list in Settings.

**The other parent does not see a grocery item or event.** Confirm the list or calendar is shared with their Apple ID and that both phones have iCloud Reminders or Calendars turned on. Items added to an unshared or local list stay on one phone. Pull to refresh on Groceries, To-Dos, or Schedule after the other person edits. The schedule also refreshes when Calendar changes on the phone.

**Your schedule is missing a partner’s events.** Their calendar has to be on your iPhone first: an iCloud calendar they shared with **Add Person**, or their Google account under **Settings → Apps → Calendar → Calendar Accounts** (on iOS 17, **Settings → Calendar → Accounts**). Then open the Hub’s Settings and check that their calendar is on under **On the schedule**. Birthdays and read-only holiday calendars stay off until turned on.

**Call or text does nothing.** The contact needs a phone number, and the iPhone needs a carrier plan or Wi-Fi Calling for phone calls. Messages needs to be signed in.

**Huckleberry won’t sign in, or the summary is empty.** Use the same email and password as the Huckleberry app, and confirm the phone is online. A wrong password stays on the Kids tab. The other tabs still work. If Huckleberry has changed its data, the Kids tab says so. Sign out and back in after a password change. Logging a diaper still happens in Huckleberry. Pull to refresh after saving it there. A missing milk chart means the feeds in the last 7 days did not include a bottle amount.

**A to-do is assigned on one phone and not the other.** The assignment is the notes line `Assigned: <adult id>`. Both phones need the shared list, and a pull to refresh. Editing the notes in Reminders can remove that line.

**No reminder at the due time.** Set **Who am I** in Settings, leave **Due reminders** on, and allow notifications. A reminder that already has an alarm in the Reminders app is left to that alarm. A date without a time uses 9:00 AM. The daily digest is Central time. iOS may not run a background refresh every day.

**Add from recipe found nothing.** The link needs a schema.org Recipe on the page. Some sites only draw the ingredients in the layout and don’t publish that data. Paste the ingredient list, or take a clearer photo. Uncheck anything you already have, then add the rest. An item already on the open Groceries list is skipped.

**An aisle looks wrong.** Open the item’s menu and pick the section. That stores `Aisle: Produce` (or whichever section) in the notes. Automatic goes back to the guess. The other phone shows the same override after the notes sync.

**A chore didn’t swap.** Alternate has to be on. Checking it off in the Hub assigns the next occurrence to the other person. Checking it off in Reminders is picked up the next time the Hub reloads, if the next reminder still has the previous person. The house list has to be the shared one.

**The other parent doesn’t see a milestone.** Share the **Milestones** list from the Reminders app, the same way as Groceries. Doctor visits also need the calendar to be one they can see. The day-before alert is a Calendar alarm, so their phone notifies them if that calendar alerts them.

**Siri doesn’t know the shortcut.** The phrase has to include “BrightDoor”, for example “Add to groceries in BrightDoor.” Siri asks for the grocery item, the list item, or the task title. A new install can take a few minutes before Shortcuts lists them. Reminders access has to be allowed. “When did <child> last eat” needs the Kids tab opened once on that phone so a Huckleberry summary has been loaded.

**Dark mode.** The app follows the iPhone’s appearance. Settings → Night mode forces the dim warm dark palette. Night mode stays on this iPhone.
