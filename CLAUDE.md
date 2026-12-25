# Working on Tuckaway

iPhone app (SwiftUI, SwiftData, iOS 26+). The owner works on a PC, installs the GitHub build on an iPhone, and is
aiming for the App Store with a paid plan.

## Product rules
- Receipts are read on the phone. Nothing is uploaded, and no feature asks for a sign-in to another service.
  The only download is the public recall list, and only if the person turns it on.
- Never present a guess as fact. A date or length that isn't printed stays blank, and unclear ones are flagged.
- Fixed rules decide dates and money. The on-device model only names things, and its answers are checked against the text.
- Free, Pro and Business limits live in `ProStore.swift`. The GitHub build unlocks everything (`SIDELOAD`).

## Before changing storage (`Models.swift`)
- People have real data. New values need a default or must be optional. Never rename or remove one.
- After a release, copy that version's `Models.swift` into its own folder like `UpgradeTest/Old13`, with a `main.swift` that
  saves the same data, and add the folder to the loop in `build.yml`. Never edit an old copy.
- Raise `version` in `Backup.swift` when a file holds something an older app would drop.
- Add the new value to `Backup.swift` as an optional, and to its check in `UpgradeTest/main.swift`.

## Checking work
1. There is no Swift compiler in the cloud workspace. Parse the files with tree-sitter first, then push.
2. The build workflow runs on every push (about 5 minutes): dates, money, storage upgrade, export and backup.
   Put every rule that can be tested without a screen there. It is quick and has not been flaky.
3. The test workflow runs on request, once per batch of changes, not once per change. Its groups run side by side.
4. When a group fails, look at its `99-failed-…` screenshot before changing code. Rerun only failed groups:
   `gh run rerun RUN --failed`, or start the workflow with `only` set to one group after changing the code.
5. "Timed out while evaluating UI query" and "failed to initialize for UI testing" are the slow machine, not the app.
   If a test finds the wrong element, check whether the wording would confuse a person too.
6. `macos-26` machines were often unavailable in December 2026, so the workflows use `macos-26-intel`.

## Navigation
- Inside a tab, every link uses `NavigationLink(value:)` with a model or a `Page`. Mixing in links that hold their page
  directly made the next page open underneath (versions 1.2 and 1.3). Tests must open a row, not just reach its list.

## Yearly
- Add new US mileage rates to `Mileage.swift` and the wording in `RateEditor`. The 2027 rate wasn't out on December 25, 2026.

## Known gaps
- Widgets and a share extension need an App Group, which needs a paid Apple Developer account. The owner installs an
  unsigned build, so neither can be added yet. Opening PDFs uses document types instead.
- Apple Intelligence reading has only been seen failing in the simulator. It is unconfirmed on a real iPhone.
- Reminders arriving, the camera, restoring through the Files picker and App Store purchases need a real device.
- If the saved data can't be opened, the app stops at launch (`AppData.container`).
