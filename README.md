# VaultCard

VaultCard is a privacy-first prepaid Visa/Mastercard gift card manager. The active iOS implementation is native SwiftUI in `ios-native/`; the earlier Flutter scaffold remains as a cross-platform reference.

## Current State

The native iOS app currently includes:

- adaptive light/midnight-blue SwiftUI design with iOS 26 Liquid Glass controls and iOS 17 material fallbacks
- camera scanning with explicit card number, expiration, and CVV confirmation
- bulk card capture from grid photos, uploaded images, CSV/TSV files, or pasted rows, with editable review and one-tap saving
- Keychain-backed credentials with authenticated full-number and CVV reveal
- home-screen unused funds total across active cards, with unknown and stale balance indicators
- user-initiated Visa/MyGift and Mastercard balance checks on the current MyCardWallet portals
- WebKit capture of confirmed balances and transactions back into the local vault
- SwiftData metadata storage plus unit and Simulator UI coverage

## Required Local Setup

Before the app can be run or platform projects can be generated, install:

- Flutter 3.x
- Dart 3.x
- JDK 17
- Android Studio + Android SDK

The native app builds and runs locally with Xcode. Physical-device validation is still required for camera capture, Face ID, embedded GiftCardMall checks, and final signing behavior.

## Suggested Bootstrap Commands

Once Flutter is installed, run:

```powershell
flutter create . --platforms=android,ios --project-name vaultcard --org com.vaultcard.app
flutter pub get
flutter test
```

`flutter create .` should be run carefully so the generated platform files are added around the existing Dart code instead of replacing it.

## Architecture Notes

- Sensitive card credentials are modeled separately from card metadata.
- Parser config is local for MVP but accessed through an interface so it can move to remote config later.
- Telemetry is intentionally no-op by default.
- GiftCardMall checks are foreground-only: Check Balance opens the embedded site directly, autofills saved credentials, and persists confirmed balances and transactions immediately.

## Bulk card capture

Choose **Add Multiple Cards** from the add-card flow. Photograph a grid, select photos,
import an image or delimited text file, or paste spreadsheet rows. Columns should be
card number, expiry (one column or separate month and year), then optional CVV/PIN.
Table headings are used to locate credentials and ignore extra columns such as balance
and last-updated dates. English month names and abbreviations are case insensitive; numeric months and
2- or 4-digit years (including apostrophe-prefixed years) are supported. A PIN header
selects PIN automatically; each reviewed row can also switch its code to PIN.

Review and correct every captured row, remove unwanted rows, then tap **Confirm & Add**.
Missing CVVs do not prevent saving. Open the saved card and choose **Add CVV** before
managing its balance. Recognition runs locally; credentials use the existing secure store.

## Search, card edits, and transaction exports

Home search includes archived cards in a labeled Archived section. Archived Cards also
has its own search by card name, network, or last four digits. Tap outside home search,
scroll, or submit the search to dismiss the keyboard; the clear button resets the query.

On a card, use the pencil button to authenticate and edit its number, expiry, or CVV.
Saving changed credentials marks the card Needs refresh and allows an immediate balance
check. Existing balances and transaction history remain saved until refreshed.

Use Export in Activity to export the currently filtered and sorted transactions, or
Export beside Transactions on a card for that card's history. Choose CSV or Excel
(.xlsx), then share/save the file or compose an email with the attachment. Remember this
email saves the recipient locally for subsequent exports; turning it off forgets it.
The in-app composer requires a configured Apple Mail account. Other mail apps are
available through the system share sheet. Exports include only the last four digits,
not the full card number or security code.

In Activity, Top Merchants lists up to ten merchants by purchase spend for the selected
date range, cards, and amount filters. Search this list and tap a merchant to filter
transactions and exports to that merchant. The merchant chip or Reset all clears that
selection. Merchant totals exclude credits and initial loads; matching names are grouped
ignoring case and extra whitespace.
Hide initial loads is available directly beside Top Merchants in Activity and applies immediately.

Transaction capture handles both text and JSON-mode XHR responses and buffers parsed
rows until a trusted Available Balance summary arrives. History is then merged into
saved transactions, including when the confirmed balance is zero. It does not scrape
transaction rows from the rendered page.

Refresh diagnostics retain the latest 200 metadata events in the app's protected
`Library/Caches/RefreshDiagnostics/events.jsonl` file. Events identify the card and
refresh session by UUID and record capture/save stages, row counts, and HTTP status.
They do not contain credentials, merchant names, amounts, URLs, or response bodies.
Diagnostics begin with this version; earlier failed refreshes cannot be reconstructed
from this log.

After issuer login, VaultCard selects the visible Transactions tab when needed before
applying the transaction date range. It leaves an already selected tab alone and stops
automation when you explicitly change tabs or dates. Card sorting is available by tapping
the list heading above recent cards instead of a toolbar icon.

Manual additions, scans, bulk imports, and card-number edits reject an exact saved card
number, including archived cards. Matching suffixes alone are allowed. The vault audits
existing records once per unlocked app launch, and Settings → Check for Duplicate Cards
shows a fresh report. Audit results retain names, IDs, and last-four digits only in a
protected local cache; they do not remove cards or histories. Existing checked copies
should be reviewed before deletion.

Compose in VaultCard uses the native in-app Mail composer only when iOS has a configured
mail account. It no longer silently opens the share sheet when email is unavailable.
Account-independent direct sending requires a separately configured delivery service or
an authenticated email-provider integration.
