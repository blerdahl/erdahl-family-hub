# Erdahl Family Hub

Erdahl Family Hub is a native SwiftUI app for iPhone (iOS 17 and later). It is a front end for the lists and calendars Ben Erdahl and his wife already share. Apple Reminders and Calendar stay the source of truth, so a change on one iPhone shows up on the other through iCloud.

The Xcode project is `ErdahlFamilyHub.xcodeproj`. The app target is **Erdahl Family Hub**, bundle identifier `com.erdahl.familyhub`, deployment target iOS 17.0.

## What stays in sync

| Tab | Stored in | Reaches her phone |
| --- | --- | --- |
| Groceries | Reminders list **Groceries** | Yes, once that list is shared in the Reminders app |
| To-Dos | Reminders lists **Erdahl House To Do’s** and **Tasks** | Yes, once those lists are shared |
| Schedule | The calendar you pick for each event | Yes, when that calendar is an iCloud calendar she can see |
| Family | The Contacts app on this iPhone | No. Choose the family and care contacts on each phone |
| Wi-Fi | This iPhone’s Keychain | No. Use **Share** on the Wi-Fi tab to send a network to her |
| Jack | Huckleberry, read-only | The same Huckleberry account, after each phone signs in. Logging stays in the Huckleberry app |

The app cannot send a Reminders or Calendar share invite. Sharing is done in Apple’s Reminders and Calendar apps, with the same Apple ID that owns the list or calendar.

Settings only remember which lists and people this phone should show. Those choices are not the shared data.

## Before you build

On the iPhone that already has the household lists:

1. Open **Settings → [your name] → iCloud** and turn on **Reminders**, **Calendars**, and **Contacts**.
2. Open **Reminders**. Confirm these lists exist:
   - `Groceries`
   - `Erdahl House To Do’s` (the apostrophe in **To Do’s** is the curly one, ’)
   - `Tasks`
3. Open each list, tap the share button, and invite his wife’s Apple ID. She accepts the invite in Reminders on her iPhone.
4. In **Calendar**, use an iCloud calendar she already shares, or share the family calendar the same way. Events saved on “On My iPhone” do not sync.

If a list name on the phone is different, leave it. The app’s Settings screen can point each slot at the real list.

## Open the project on a Mac

You need a Mac. Xcode does not run on Windows or Linux, and the iPhone cannot install this project by itself.

1. Install **Xcode** from the Mac App Store. The project opens in Xcode 15.4 or any later Xcode. Use a current Xcode if the iPhone is on a new iOS version; older Xcode builds often cannot install onto a newer phone. Installing Command Line Tools alone is not enough.
2. Copy this folder onto the Mac (clone the repo, or copy the whole directory).
3. Double-click `ErdahlFamilyHub.xcodeproj`. Xcode opens the **Erdahl Family Hub** scheme.
4. In the toolbar, set the run destination to a connected iPhone, or to any iPhone simulator, if you only want to look at the layout. The simulator has no real iCloud Reminders, so the shared-list features need a real iPhone signed into iCloud.

The project uses automatic signing and does not commit a development team. Xcode asks you to pick one.

The first build also downloads the Firebase iOS SDK (Auth and Firestore) with Swift Package Manager. The Mac needs a network connection for that. The package is pinned to Firebase **11.11.0**, which resolves in Xcode 15.2 and later. Firebase 11.12 and newer need Xcode 16.2, so leave the pin in place if the Mac is still on Xcode 15.

## Sign with a free Apple ID

A free Apple ID can install the app on a phone you plug into the Mac. It cannot upload to TestFlight or the App Store.

1. In Xcode, open the **ErdahlFamilyHub** project, select the **ErdahlFamilyHub** target, and open **Signing & Capabilities**.
2. Check **Automatically manage signing**.
3. Choose **Team** and pick the **Personal Team** for the Apple ID, or choose **Add an Account…** and sign in with the Apple ID.
4. If Xcode says the bundle identifier is not available, change **Bundle Identifier** from `com.erdahl.familyhub` to something unique, such as `com.benerdahl.familyhub`. It only has to be unique to that Apple ID. Do not add capabilities. Reminders, Calendar, Contacts, and Keychain do not need extra entitlements, which is why a free Personal Team can sign this app.
5. Connect the iPhone, unlock it, and tap **Trust** if the Mac asks. On the iPhone, turn on **Settings → Privacy & Security → Developer Mode**, then restart if iOS asks.
6. Choose that iPhone as the run destination and press **Run** (the play button).
7. The first launch may fail until the phone trusts the developer. On the iPhone open **Settings → General → VPN & Device Management**, tap the Apple ID, and tap **Trust**.
8. Press **Run** again.

A free provisioning profile expires after **7 days**. When the app stops opening, connect the phone and press Run again. Repeat that whenever it expires.

His wife’s phone can run the same build only if that phone is also plugged into this Mac and registered by Xcode. A free account cannot email her a lasting install.

## Sign with the Apple Developer Program ($99/year)

The [Apple Developer Program](https://developer.apple.com/programs/) is $99 USD per year. Enroll with the Apple ID that should own the app. Approval can take a day or two.

After the membership is active:

1. In Xcode, **Settings → Accounts**, sign in with that Apple ID and download the manual profiles if Xcode offers to.
2. On the target’s **Signing & Capabilities** tab, select that paid team instead of the Personal Team. Leave **Automatically manage signing** on.
3. Keep the bundle identifier, or change it once and leave it. The identifier you archive with is the one App Store Connect uses.

Paid signing does not expire every 7 days. This is also the only path to TestFlight.

## Install on his iPhone

1. Complete the signing steps above.
2. Connect the iPhone, select it in the Xcode toolbar, and press **Run**.
3. The first time each tab needs data, iOS shows a permission alert. Allow:
   - **Reminders** (full access) for Groceries and To-Dos
   - **Calendars** (full access) for Schedule
   - **Contacts** for Family
4. Wi-Fi does not ask for a location or network permission. The name and password are typed in and stored in the Keychain.

If an alert was denied, the tab offers **Open Settings**. Turn the matching switch on under **Settings → Privacy & Security**, then return to the app.

## Share the app with his wife through TestFlight

TestFlight needs the paid Developer Program. She installs Apple’s free **TestFlight** app from the App Store. She does not need Xcode.

1. Sign the app with the paid team, as above.
2. In Xcode’s toolbar, set the destination to **Any iOS Device (arm64)**. A connected phone is fine too, as long as you archive the device build and not a simulator.
3. Choose **Product → Archive**. Wait until the Organizer window opens. Fix any signing error there before continuing.
4. Select the archive and click **Distribute App → App Store Connect → Upload**. Leave the default options. The project already sets `ITSAppUsesNonExemptEncryption` to false. If App Store Connect still asks about export compliance, answer that the app does **not** use non-exempt encryption.
5. In [App Store Connect](https://appstoreconnect.apple.com), create an app with the same bundle identifier if this is the first upload. You can leave the App Store listing incomplete. TestFlight does not require a public App Store release.
6. Wait until the build finishes processing (an email arrives, or the build appears under **TestFlight**).
7. Add her as a tester:
   - **Internal testing:** add her Apple ID as a user on the App Store Connect team (Account Holder, Admin, App Manager, Developer, or Marketing). Internal builds are available without Beta App Review. This is the fastest option for one person.
   - **External testing:** create an external group, add her email, and submit the build for Beta App Review. The first external build is reviewed by Apple. Later builds of the same version are usually faster.
8. She opens the invite on her iPhone, installs **TestFlight**, and installs **Erdahl Family Hub** from there.
9. On her phone, accept the shared Reminders lists and the shared calendar, then allow Reminders, Calendars, and Contacts when the app asks. In **Settings** (the gear on any tab), point Groceries, House to-dos, and Tasks at the shared lists if the names differ, and choose the family contacts again. Wi-Fi passwords are per phone; use **Share** from his phone or type them on hers.

When you ship a fix, bump **Marketing Version** or **Current Project Version** on the target (General tab), archive, and upload again. She updates inside TestFlight.

## Using the app

The gear on every tab opens Settings.

- **Groceries.** Items come from the Groceries list. Add from the bottom field, check an item off, swipe or use the menu to delete, and clear completed items. Checked items are completed reminders, so they complete on her phone too.
- **To-Dos.** Shows **Erdahl House To Do’s** and **Tasks**. Filter with All, Erdahl House, Tasks, or Overdue. Add a to-do, set a due date with or without a time, edit, or check it off. A date-only reminder becomes overdue after that calendar day. A timed reminder becomes overdue at that time.
- **Schedule.** Day view shows one day with a week strip. Week view shows seven columns. Add an event with the plus button, or tap an event to edit it. Pick the calendar before saving. Repeating events change or delete the one occurrence you opened.
- **Family.** In Settings, show either a Contacts group or a hand-picked set of people. Tap a person to call or text. Doctors and pediatricians are chosen from contacts and listed in their own section. Removing someone there only clears the label in this app.
- **Wi-Fi.** Add the network name and password. Show or hide it, copy it, or share it through the system share sheet. Deleting a row removes it from this iPhone’s Keychain.
- **Jack.** A read-only summary of Jack’s diapers and feeds from Huckleberry. See below.

## Jack and Huckleberry

Jack was born October 23, 2026. Ben and Jordyn log his diaper changes and feeds in the [Huckleberry](https://huckleberrycare.com/) app. The Jack tab shows a summary of that data. It does not log anything. A new diaper or feed is still entered in Huckleberry, and this app only reads it.

The summary shows:

- how long since the last diaper, and whether it was pee, poo, or both
- how many diapers were logged today
- how long since the last feed, and whether it was nursing, a bottle, or solids
- today’s bottle total, in the ounces or milliliters saved on the Huckleberry account
- how many feeds were logged today
- a short list of today’s recent diapers, feeds, and pumps

“Today” follows the iPhone’s time zone. On their phones that is America/Chicago. Pull to refresh, bring the app back to the front, or leave it open. A live listener also updates the tab when Huckleberry changes. The “12 min ago” labels tick forward about once a minute while the tab is open.

### Sign in

1. Open **Jack**, or the gear on any tab, and find **Jack · Huckleberry**.
2. Enter the email and password for the Huckleberry account that has Jack.
3. Tap **Sign In**.

The email, password, refresh token, and ID token are stored in this iPhone’s Keychain. They are not stored in UserDefaults and they are not in this repo. **Sign Out** removes that Keychain item and the Firebase session. His and her phones each sign in on their own. The Hub does not sync the Huckleberry password through iCloud.

### This connection is unofficial

Huckleberry does not offer a public API. The Hub talks to Huckleberry’s Firebase project (`simpleintervals`) the way the community clients do: email and password sign-in, then read-only Firestore reads through the official iOS SDK. Plain REST reads are blocked by Huckleberry’s security rules, so the SDK is required. The field names for diapers (`pee`, `poo`, `both`, `dry`), nursing, bottles (`amount` and `units`), and pumps come from those clients and can change whenever Huckleberry ships an update.

If sign-in fails, the network drops, or the data no longer matches, the Jack tab shows the problem and the rest of the Hub keeps working. Groceries, to-dos, the schedule, family, and Wi-Fi do not depend on Huckleberry.

There is no `GoogleService-Info.plist`. The Firebase API key, project id, and app id are the public client values already published by the Huckleberry apps, and they are hardcoded in `HuckleberryFirebaseConfig.swift`. They are not secrets. The iOS SDK refuses an app id whose platform segment is `android`, which is the id the other clients publish, so this app passes the same project number and hash with an `ios` segment. If Huckleberry starts requiring a registered iOS app id, or restricts the API key to their own bundle id, sign-in will fail until that config is updated. No Huckleberry password belongs in the repo.

An in-progress nursing or pump timer shows up here after it is saved in Huckleberry, not while the timer is still running.

The day’s totals, the time-since labels, and the ounce/milliliter conversion are covered by the **ErdahlFamilyHubTests** target. On a Mac, **Product → Test** runs them.

## List names

The house list default is the name `Erdahl House To Do’s`, including the curly apostrophe (Unicode U+2019). Matching ignores capitalization and treats a straight apostrophe the same way. If the list was renamed, choose it under Settings → Reminders. **Reset to default names** clears a saved choice and looks up the original names again.

## Troubleshooting

**Xcode will not sign.** Select a Team. If the bundle id is taken, change it. A free account must be the Apple ID signed into Xcode; a paid team must show as active, not “pending”.

**The phone says the developer is not trusted, or Developer Mode is off.** Trust the Apple ID under **Settings → General → VPN & Device Management**, and enable **Developer Mode** under **Privacy & Security**.

**The app opens and then refuses to launch a week later.** The free profile expired. Connect the phone and press Run again. TestFlight builds from a paid account do not do this.

**Reminders or Calendar says access is denied.** Open iOS Settings from the button on that tab and allow full access. Write-only Reminders access is not enough, because the app has to read the lists.

**A list is missing.** Create it in Reminders, or use the create button on that tab. A list created into iCloud still has to be shared from the Reminders app. A list created “On My iPhone” will not appear on the other phone. Then pick the shared list in Settings.

**She does not see a grocery item or event.** Confirm the list or calendar is shared with her Apple ID and that both phones have iCloud Reminders or Calendars turned on. Items added to an unshared or local list stay on one phone. Pull to refresh on Groceries or To-Dos after the other person edits.

**Call or text does nothing.** The contact needs a phone number, and the iPhone needs a carrier plan or Wi-Fi Calling for phone calls. Messages needs to be signed in.

**Jack won’t sign in, or the summary is empty.** Use the same email and password as the Huckleberry app, and confirm the phone is online. A wrong password stays on the Jack tab. The other tabs still work. If Huckleberry has changed its data, the Jack tab says so. Sign out and back in after a password change. Logging a diaper still happens in Huckleberry. Pull to refresh after saving it there.

**Dark mode.** The app follows the iPhone’s appearance. No separate theme switch.
