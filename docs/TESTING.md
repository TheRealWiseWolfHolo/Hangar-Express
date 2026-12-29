# Testing

## Unit tests

Use the shared **Hanger Express Unit Tests** scheme. It hosts tests without
starting normal login, StoreKit, or background refresh. The reproducible setup
uses Xcode 27.2 (27B52) and an iPhone 17 / iOS 27.0 simulator.
Complete Xcode First Launch setup after updating the toolchain.

From the repository root, choose a fresh result-bundle path:

```sh
xcodebuild test \
  -project 'Hanger Express.xcodeproj' \
  -scheme 'Hanger Express Unit Tests' \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.0' \
  -derivedDataPath /tmp/hangar-unit-tests-derived \
  -resultBundlePath /tmp/hangar-unit-tests.xcresult \
  -parallel-testing-enabled YES \
  -maximum-parallel-testing-workers 2 \
  CODE_SIGNING_ALLOWED=NO
```

Add `-only-testing:'Hanger ExpressTests/FeedbackEmailTests'` to run one suite.
Individual Swift Testing method filters need parentheses, such as
`-only-testing:'Hanger ExpressTests/FeedbackEmailTests/basicFeedbackContainsNoOptionalInformationOrAttachments()'`.
Always check the reported test count; an empty run is not evidence. Failures are
not retried automatically.

## Isolated fixtures

Each test owns `TestResources`: unique preferences, temporary files, and HTTP
sessions. Missing HTTP fixtures fail locally instead of reaching a real server.
Use `resources.session`, URL-indexed response fixtures, and `request.testBodyData()`
for streamed upload bodies. Use `TestGate` for delays rather than sleep-based races.
Teardown removes owned resources.

AppModel tests inject fake repositories, authorizers, stores, and caches. StoreKit
is disabled. Automatic refresh is off unless a test explicitly enables it.
Background fakes share mutable data through locks or actors.

## Coverage

| Area | Checks |
| --- | --- |
| Account operations | Ownership, cancellation, late results, recovery, reconciliation |
| Storage | Keychain failures, save order, coalescing, deletion, protected-data retries, hashed-file migration, damaged/future files |
| App privacy | Automatic verification on launch/return, retry after cancellation, no prompt loops, background/device locking, stale unlocks, per-window state |
| Resources | Streamed response limits, hostile JSON/SVG, image pixels, bounded caches, invalid disk entries |
| Inventory | Freshness, partial refresh, groups, search, translations, image dependencies |
| Hosted feeds | Shared requests, validators, offline data, invalid responses |
| Browser security | Origins, cookies, redirects, typed messages, stale callbacks, real offline WebKit |
| Diagnostics | Redaction, bounds, error chains, missing metrics, cancellation |
| Feedback | Optional-data exclusion, private recipient validation, image metadata, attachment contents |
| Localization | Bundled action warnings and format arguments, Chinese permissions, catalog terminology with preserved names/numbers, checkout warning precedence |
| Referrals and profile | Counts, rewards, package matching, and game-license contents |

Tests that simulate ignored cancellation wait for the actual worker to finish.
Redirect tests use controlled delegate calls and dormant URLSession tasks. TLS is
not bypassed, and tests never submit live account actions or purchases.

## Keychain integration

Injected Security-adapter tests run in the unsigned suite. The real Keychain
round-trip test is intentionally skipped there because unsigned simulator hosts
lack the required entitlements.

For an explicitly signed test host, use a test-only entitlement file outside app
source and enable `HANGAR_RUN_KEYCHAIN_INTEGRATION=1`. Supply these overrides to
the normal test command with a new result path:

```sh
-only-testing:'Hanger ExpressTests/KeychainSessionStoreTests' \
-parallel-testing-enabled NO \
CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- \
CODE_SIGN_ENTITLEMENTS=/tmp/hangar-keychain-tests.entitlements \
HANGAR_RUN_KEYCHAIN_INTEGRATION=1
```

The file needs `application-identifier` and `keychain-access-groups` matching the
test host's signing prefix and bundle ID. Do not change production entitlements
or publish the signing file.

## Offline UI checks

Use the opt-in runner to test the real views with synthetic accounts:

```sh
HANGAR_BENCHMARK_UI_TEST=testEmailFeedbackPrivacyAndPreview \
  ./scripts/run_performance_baseline.sh \
  'platform=iOS Simulator,name=iPhone 17,OS=27.0' \
  /tmp/hangar-feedback-ui ui
```

The runner supplies five `.invalid` service URLs and the synthetic support address
`support@example.invalid`. Normal Release builds omit the benchmark entry point.
The feedback flow checks privacy defaults, previews, removal, cancellation,
reopening, and the Settings entry. It never sends email. Image conversion and
metadata checks run separately from real photo-library selection.

Check screenshots, runtime warnings, skips, and actual case counts separately.
A passing test does not mean warning-free UI, verified mail delivery, or proven
behavior on a signed physical device. Live RSI sign-in and payments are not fixtures.

## CI and Release builds

GitHub Actions compiles the unsigned Debug app and tests once on the
`xcode-27` runner. The build script explicitly clears the five remote URL
settings and the support address, checks the resulting Info.plist, and packages
only the simulator app (including its test plug-in) and the test manifest.
No private settings or signing credentials are required. The build artifact
expires after one day.

Four independent jobs use that bundle with `test-without-building` on fresh
iPhone 17 simulators running iOS 27.0. Each boots its simulator before testing
and uses a single simulator without parallel clones. Security, WBCCU checkout,
and Event Rewards each run in their own job because they use WebKit. The unit
job runs the rest of the scheme. Keep the matrix in `.github/workflows/ios-tests.yml`
and the suite list in `scripts/ci_ios_test.sh` in sync. A job with no passing
tests fails. Test logs and result bundles are retained for 14 days.

To reproduce the CI split locally with Xcode selected and iOS 27.0 installed,
run the following from the repository root. The script deletes only the
simulator it creates for each job. Local results stay in the temporary folder.

```sh
export RUNNER_TEMP="$(mktemp -d)"
bash scripts/ci_ios_build.sh
for suite in unit RSISecurityWebViewTests WBCCUCheckoutScriptTests EventRewardsTests; do
  bash scripts/ci_ios_test.sh "$suite" || break
done
```

Normal Release builds require the six private settings listed in
[Build and configuration](BUILDING.md). Public settings stay blank. Missing or malformed support
addresses fail Release validation; Debug feedback stays disabled until configured.
Never upload private build settings, real support addresses, or local test artifacts.

Performance workloads are excluded from normal unit CI. See [performance](PERFORMANCE.md).

## Device privacy checks

Simulator tests cover the app-lock state machine, offline unlock UI, and retained
Settings/feedback sheets. The offline UI authenticator is compiled only with
`HANGAR_BENCHMARKS` and requires its explicit privacy fixture flag; shipping builds
use LocalAuthentication.

Hangar Log checks cover refresh on each page opening with saved entries, search
preservation during refresh, and retaining log data/freshness through a general
refresh. Action reconciliation verifies affected inventory without requesting logs.

The Arrow reveal UI check holds a test-only frame for screenshot review, confirms
the screen cannot be tapped through it, and interrupts it with background/return.
The normal privacy flow also exercises the real transition duration and completion.

Fighter checks cover Gladius, F7C Hornet Mk II, Sabre, Vanguard Warden and Esperia Blade at a held
frame, background interruption and return. Ship selection is checked through the
real Settings → Privacy & Security controls, directly below App Lock. Ship, color
and speed checks cover navigation and saved values in that location. Geometry tests verify full-width bounds and clear reveal
masks inside every internal cutout. Locked-launch/ship overrides require the explicit
offline privacy fixture and are absent from shipping builds.

Color checks cover opaque RGB storage, invalid input, persistence without changing
authorization, and replacing preloaded graphics after a color change. The eight
Settings presets are checked through selection, checkmarks and reopening Settings,
all six ship previews, and the colored Blade reveal. Translation sequencing remains
covered by the held-reveal regression.

WBCCU gesture checks use the real scroll view with empty, single-offer and failed
initial loads, then repeat the pull-to-refresh gesture to verify new results.
Cancellation checks cover both Swift cancellation and URL loading cancellation,
retained deals, a working next refresh, and no false failure alert. Controller tests
also cancel the gesture caller, coalesce overlapping refreshes, reject a late result
after leaving the screen, and preserve real network failures.
Payment handoff tests use offline WebKit and test URL openers. They cover embedded
frames, payment popups, and HTTPS links that can open a wallet app. The tests
verify that opening or closing a popup preserves the cart. Installed wallet
handoff and return still require a physical device.

Before release, use a signed device to check biometric and passcode success,
cancellation and unavailable authentication. Check automatic prompts on launch and
return, Face ID failure followed by system passcode verification, and a single
retry option after cancellation. Also check device locking during saves/unlocks;
task-switcher snapshots above a sheet, checkout and Mail; and VoiceOver access while
locked. Check file protection after migration and atomic replacement. Simulator
filesystems can omit Data Protection attributes and cannot prove locked-device
inaccessibility. Test pending account actions without repeating a submitted action.

## Local translation models

In Chinese with Local translation selected, Settings → Item Translation →
Translation Model shows the English-to-Chinese model status and requests Apple's
system download approval. The existing download prompt opens the same screen.
Readiness is rechecked after preparation and when returning to the app; requesting
a download alone does not mark the model installed. Shared model removal belongs
to iOS Settings → Apps → Translate → Downloaded Languages (requires Apple's
Translate app).

`TranslationModelDownloadsTests` covers availability changes, interrupted and failed
downloads, retries, and results arriving after leaving the page. Offline UI fixtures
cover the Chinese Settings entry, ready, unavailable, and download-error screens.
These fixtures do not download Apple models. Verify actual system consent,
download completion, removal, and offline translation on a supported iPhone.

Readiness checks also run an installed-only session against fixed synthetic text.
They do not read saved item translations, request a download, or use account text.
An installed availability flag alone cannot produce Ready Offline. Missing assets
show Not Downloaded; an unverified/busy engine shows Unable to Check. Leaving the
app clears the previous readiness result, and old checks cannot overwrite a newer
result after return. Completed download sessions are released.

Offline removal fixtures cover Check Status and returning from another app. They
verify app state handling, not iOS asset deletion. A real-device deletion/return test
is still required; if Apple's installed-only engine genuinely continues translating,
Ready Offline reflects engine usability rather than the Translate app's list.

Checkout origin regressions include an actual first WebKit navigation before any
page has loaded and a message from an opaque document. They use synthetic HTML
and no RSI requests. Boundary tests reject invalid schemes/hosts/ports and retain
trusted wallet sources, lookalike rejection, and non-default-port restrictions.

`WBCCUCheckoutScriptTests` runs the shipping checkout script in real offline
WebKit, intercepting every fetch. It covers an existing authenticated cart,
repeated attempts with fresh upgrade-auth contexts, retry after partial insertion,
already-empty carts, rejected/null clearing, missing/invalid counts, read-after-
clear failure, and authentication/permission errors. No live RSI cart is changed.

Profile tests cover the RSI Account Dashboard card and its structured data
fallback, including the difference between no organization and missing data.
Account refresh repairs an email display name even when the saved handle already
matches, preserving the session ID, account key and credentials. The offline
Account UI fixture shows the dashboard display name and organization.

The offline Chinese checks `testChineseSettingsLocalization`,
`testChineseFeedbackLocalization`, and `testChineseHangarBulkActionLocalization` use `HANGAR_UI_CHINESE` in the opt-in
benchmark host. Only this fixture seeds synthetic credentials and enables multi-select.
They open confirmation sheets and leave before authentication or submission. Normal
fixtures and shipping startup do not enable it. Chinese error summaries preserve the
original technical error in the existing diagnostic path where one is collected.

### Event Rewards

The calendar list accepts version 1 public event metadata. A valid empty list
means there are no calendars. If the list cannot be refreshed, the app shows a
retry notice and retains the open list or falls back to the bundled 2956 event.
Pull down on the list to refresh it. Each open calendar keeps its own event.
Check the Active Events and Past Events sections for empty lists, start and
end boundaries, and newest-ended-first ordering. The optional `endsAt` is
exclusive and separate from the last gift release. Calendars appear at their
first release. The app uses the 2956 widget expiry for the original 2956 feed
and otherwise defaults to one day after the last gift when no end is provided.

Exercise a different year and gift count using the local WebKit fixtures. Verify
that changing a widget ID works, that a second widget or replaced root blocks
claims, and that gift and pledge matches belong to the selected event. Dates
describe the daily schedule. Within the active window, only RSI card states
determine eligibility. The hidden browser skips image, media and font loads.
Check that a parsed document with two stable calendar reads still rejects
loading and disabled-only placeholders, and that redeemed artwork URLs are readable.

Past events are view-only. Verify that an expired event opens without a browser,
reload link, single claim or Claim All button. The archive combines matched Hangar
pledges with confirmed days saved for that account and event. Days without a
matching pledge can still appear, including delayed deliveries. Missing records
do not prove a gift went unclaimed. Check account removal and cache clearing.
With a calendar left open across expiry, verify that no further claims start,
including from a previously enabled card. Never submit live test claims.

Use the EventRewardsTests suite for the local WebKit calendar, account operation
guards, refresh sequencing and error handling. The HTML fixture has a restrictive
content security policy and no network resources. The official URL is the base
URL for local HTML. No account cookies are installed.

PerformanceUITests/testOfflineEventRewards uses the UI benchmark scheme, an
isolated account with no cookies, local HTML and the preview repository. It covers
the Chinese acknowledgement, an archived gift, cancellation, individual claim
progress and the remaining Claim All count. The unit suite verifies that
individual and batch claims in one visit trigger one Hangar refresh on dismissal,
including refresh failures.
The simulator uses a bundled image stand-in for claimed gifts and checks that the
Day 5 name appears only after redemption. It opens the new gift before any
Hangar refresh, returns to the same calendar and claims the remaining four
fixture gifts. Reloading the fixture would reset that count to five.
In the live app, opening an unmatched gift checks the first page of recent
pledges without saving inventory. Only a unique event and day match opens the
Hangar item. The calendar picture and name remain available for delayed gifts.
Local WebKit tests verify matching
popup days, unopened cards, and artwork URL restrictions. The
HANGAR_REWARDS_FIXTURE path is excluded from normal Release builds.

Opening the real tool does not click any gift. Confirming even a single day in
a normal build submits a real redemption. Never use a live account for automated
tests. If RSI changes its widget or an operation is uncertain, stop and check the
official calendar. Check account review before further claims.
