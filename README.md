# Tuckaway

Scan a receipt, and Tuckaway finds the products, purchase date, return deadline and warranty, then reminds you
before they run out. For iPhone, iOS 26 or later.

- Reads receipts on the phone, with nothing uploaded
- Uses Apple Intelligence for product names and categories where available
- Only fills in return and warranty terms that are printed, and shows where each one came from
- Reminders, search, categories, and a proof of purchase PDF
- Tracks subscriptions and free trials from screenshots, statement PDFs or by hand, with no sign-in
- Business side for freelancers: expenses by category, jobs and clients, equipment with service reminders, and a zip
  of spreadsheets and receipt photos for an accountant. Turn it on in Settings.
- Mileage log, vehicle history and due dates, US recall checks, claim messages, and a Face ID lock
- Opens PDFs and pictures from Mail and Files
- Backup to one file and restore from it

## Install it from Windows

1. Open the **Actions** tab, open the latest "Build iPhone app" run, and download **Tuckaway** under Artifacts.
2. Unzip it and install `Tuckaway.ipa` the same way as Daybook.

This build unlocks Pro, because an app installed this way can't reach the App Store to buy it.

## Before the App Store

1. Join the Apple Developer Program.
2. Check that the name is free, then replace `com.example.tuckaway` in the Xcode project with your own bundle identifier.
3. In App Store Connect, create these purchases with the prices you want:
   `tuckaway.pro.monthly` and `tuckaway.pro.yearly` (subscriptions), `tuckaway.pro.lifetime` (non-consumable), and
   `tuckaway.business.monthly` and `tuckaway.business.yearly` (subscriptions). Put all four subscriptions in one group,
   with Business at the higher level, so people can move between plans.
4. Put a privacy policy on a public web page and link it in App Store Connect. The app's Privacy screen has wording to start from.
5. Archive and upload from Xcode, and try the purchases in TestFlight. Do not upload the GitHub build.

The free version holds 10 items and 5 subscriptions. Change `freeItemLimit` and `freeSubscriptionLimit` in `ProStore.swift` to adjust them.

## Tests

The **Test** workflow checks dates and terms against sample wording, then taps through the app in a simulator,
including reading a sample receipt picture.
