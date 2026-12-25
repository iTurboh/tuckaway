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

The launch plan document has the full checklist. For the "Send to App Store Connect" workflow, open the repository's
Settings > Secrets and variables > Actions and add:

- Secret `ASC_KEY`: the whole contents of the App Store Connect API key file (.p8), made with the Admin role
- Variables `ASC_KEY_ID` and `ASC_ISSUER_ID`: shown beside that key in App Store Connect
- Variable `TEAM_ID`: on the Membership page of your Apple Developer account
- Variable `BUNDLE_ID`: the bundle ID you registered

Before the first upload, change the name, the purchase IDs in `ProStore.swift` and the privacy link in `ProView.swift`.
Purchase IDs can never be reused, so settle the name first. Never upload the "Build iPhone app" file: it unlocks everything.

The "App Store screenshots" workflow makes pictures with invented records, at a size Apple accepts.

## Tests

The **Test** workflow checks dates and terms against sample wording, then taps through the app in a simulator,
including reading a sample receipt picture.
