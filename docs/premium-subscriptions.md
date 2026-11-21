# BrightDoor Premium — App Store Connect plan

This is the exact plan for creating the in-app purchases the app already expects. **Nothing in this document has been created in App Store Connect.** A companion script, `scripts/create_premium_products.py`, can do the API calls later, but it is dry-run by default and must not be run with `--execute` until Ben says so.

Read-only check on November 21, 2026 (America/Chicago), app id **6828502011**, bundle id `com.erdahl.familyhub`:

- In-app purchases (`/v1/apps/6828502011/inAppPurchasesV2`): **none**.
- Subscription groups (`/v1/apps/6828502011/subscriptionGroups`): **none**.
- That is why TestFlight shows "Subscriptions are currently unavailable." The paywall code is fine; Apple has nothing to sell yet.

## Product IDs the code already expects

From `ErdahlFamilyHub/Services/Entitlements.swift`, `EntitlementStore.swift`, `PaywallView.swift`, and `ErdahlFamilyHub/Products.storekit`:

| Product ID | Type | US price | Duration | Trial | StoreKit family sharing |
| --- | --- | --- | --- | --- | --- |
| `com.erdahl.familyhub.premium.yearly` | Auto-renewable subscription | $49.99 | 1 year (`P1Y`) | 14 days free (`P2W`, payment mode free, 1 period) | Off |
| `com.erdahl.familyhub.premium.monthly` | Auto-renewable subscription | $7.99 | 1 month (`P1M`) | None | Off |
| `com.erdahl.familyhub.premium.lifetime` | Non-consumable | $119.99 | One-time | None | Off |

Subscription group **reference name:** `BrightDoor` (this must match `Entitlements.subscriptionGroupID`).

`SubscriptionStoreView` only lists the yearly and monthly IDs (yearly first, so it is the highlighted plan). The lifetime product is a separate row under that picker. Do not put the lifetime product in the subscription group.

Older docs and the live Terms page said $4.99 / $39.99. The **app and StoreKit file are the source of truth**: $7.99 / $49.99 / $119.99. Repo docs were updated to match. If Ben would rather sell at the lower prices, change the StoreKit file, the fallback string in `PaywallView` (`$49.99/year`), the comments in `Entitlements.swift`, and the legal docs *before* creating the products. Prices are hard to lower later without a new product.

## Suggested App Store Connect setup

**Group**

- Reference name: `BrightDoor`
- Localization (en-US): display name `BrightDoor Premium`, description `Unlock BrightDoor Premium.`

**Yearly subscription**

- Product ID: `com.erdahl.familyhub.premium.yearly`
- Reference name: `BrightDoor Premium Yearly`
- Duration: 1 year
- Group level: 1 (same service level as monthly — they unlock the same Premium features)
- Family Sharing: **Off** (matches `Products.storekit`)
- Introductory offer: 14-day free trial, one period, for new subscribers
- Localization (en-US): display name `BrightDoor Premium Yearly`; description `BrightDoor Premium, billed yearly.`

**Monthly subscription**

- Product ID: `com.erdahl.familyhub.premium.monthly`
- Reference name: `BrightDoor Premium Monthly`
- Duration: 1 month
- Group level: 1
- Family Sharing: **Off**
- No introductory offer
- Localization (en-US): display name `BrightDoor Premium Monthly`; description `BrightDoor Premium, billed monthly.`

**Lifetime**

- Product ID: `com.erdahl.familyhub.premium.lifetime`
- Type: Non-consumable
- Reference name: `BrightDoor Premium Lifetime`
- Family Sharing: **Off**
- Localization (en-US): display name `BrightDoor Premium Lifetime`; description `BrightDoor Premium, forever. One-time purchase.`

Availability: all App Store territories, unless Ben wants to launch US-only at first.

## Family Sharing (Apple's) vs in-app household sharing

Leave Apple Family Sharing **off**, unless Ben decides otherwise. The app already shares a verified Premium purchase with the co-parent through the family's own CloudKit record (`householdPremium`). Turning on Apple Family Sharing would also cover people in the buyer's Apple Family (for example a grandparent on the same Family Sharing group) and is a separate decision.

## Review screenshot and review notes (for the products)

Apple requires a review screenshot for each subscription / in-app purchase. Use a crop of the in-app paywall that shows the plan names and prices (a 6.7" or 6.9" iPhone screenshot is fine). The script will not invent this image; it should be passed in with `--screenshot` if Ben later approves creation.

Suggested review note for the products:

```
BrightDoor Premium unlocks optional extras (looking-ahead forecasts, recaps, pediatrician and baby-book PDFs, Tonight's plan, mental-load balance, extra caregivers, unlimited Ask, smart grocery/pantry suggestions, themes, and history beyond 7 days). Everyday logging, lists, calendar, partner sharing, charts, milestones, and export stay free.

There is no BrightDoor account or login. Purchases go through StoreKit 2. Yearly includes a 14-day free trial. A purchase on one parent's phone can also cover the household through the family's own iCloud share; Apple Family Sharing is not enabled.
```

## What Ben has to do himself (the API cannot do these)

1. **Paid Apps Agreement.** In App Store Connect, open **Business → Agreements** (this used to be called Agreements, Tax, and Banking). Accept the Paid Apps agreement. The public App Store Connect API has no working agreements endpoint (`GET /v1/agreements` returns 404), so this status has to be checked in the website. The Account Holder has to accept it.
2. **Banking.** Add a bank account for proceeds under Business → Payments and Financial Reports / Banking.
3. **Tax.** Complete the tax forms (for Ben in the United States, typically a W-9) under Business → Tax.
4. Until the Paid Apps agreement is **Active** (not "New" or "Pending User Info"), Apple will not let anyone create paid subscriptions, and the paywall will keep saying they are unavailable.
5. After the products are created (and only after Ben says to create them), each product still needs to be submitted for review, usually with the first app version. Ben should confirm the prices and the 14-day yearly trial on the form before that.

Legal seller remains **Ben Erdahl** until he forms a business.
