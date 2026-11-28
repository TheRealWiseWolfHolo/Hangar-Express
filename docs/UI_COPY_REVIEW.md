# UI text cleanup

Version 1.1.2. English and Simplified Chinese copy were updated together.
This pass removes repeated instructions and uses controls, status rows and section
headings to explain the screen. It keeps data, errors, privacy choices, prices,
subscription terms and irreversible-action warnings.

## Sign-in and verification

- Remove the sign-in tagline and large unofficial-app information card.
- Keep one short non-affiliation footer.
- Shorten CAPTCHA guidance to “Enter the characters shown.”
- Remove the repeated Keychain-deletion explanation from Advanced. The confirmation
  still explains what is deleted and that signing in again is required.
- Keep password-storage and read-only explanations behind their information buttons.

## Account and tools

- Remove the paragraph explaining Refresh Account versus Full Refresh. Their buttons
  and per-section refresh timestamps remain.
- Shorten the experimental WBCCU notice while retaining the instruction to verify
  items and prices on RSI before paying.
- Character Repair: remove the account-verification instruction above the account
  name; shorten the optional reason label, blank-reason explanation and device-auth
  hint. Keep the cooldown, account name and irreversible-action warning.
- Device Management: remove repeated introductions to trusted devices/sessions.
  Keep verification, current-session labels and removal confirmations.
- Profile background: shorten the Automatic description to its highest-MSRP rule.
- Game-access packages: combine the two saved-data/refresh footers into one.

## Hangar, Fleet and catalog

- Shorten the Hangar action hints for missing saved credentials, required device
  authentication and unsupported pledges.
- Keep the full gift, melt and upgrade confirmations, recipient checks and permanent
  entitlement-loss warnings.
- Remove the second loading sentence from the ship catalog.
- Replace repeated “send the developer a screenshot” messages with short incomplete-
  details labels. Warning icons remain; stored ship data is unchanged.

## Hangar Log

- Remove the search-and-filter tutorial below the controls.
- Shorten the Standard/Early Access entry-limit notice.
- Shorten the empty-state refresh guidance in the log and refresh-log viewer.

## CCU and WBCCU

- Hide the empty Calculation section until source and destination are selected.
  This removes the repeated Select Ships heading/instruction.
- Shorten the all-copy exclusion hint and unavailable-CCU warning.
- Remove the WBCCU source-picker sorting explanation. Prices and sorting remain.

## Referrals

- Shorten the RSI attribution/progress-refresh footer.
- Remove the explanation repeated beneath View Only. The View Only status remains.
- Shorten the refresh instruction when the saved referral count is unavailable.

## Settings

- Shorten Local/Cloud translation explanations. Cloud copy explicitly names catalog
  terms and Early Access status, excludes RSI credentials/account IDs, and explains
  that unapproved names remain in English.
- Shorten saved-account limits; retain the oldest-account replacement warning.
- Remove the auto-refresh tutorial and shorten worker defaults/limits.
- Remove the Advanced settings summary that repeats the toggle labels.
- Shorten the loading-bar preview note, retaining that it closes Settings.
- Remove the storage summary repeated in the cache-clear confirmations. Those
  confirmations still explain deletion and reload effects.
- Remove the sponsor-ranking explanation; keep every sponsor and their order.
- Remove the long legal paragraph repeated in the linked documents. Privacy Policy,
  Terms of Use and repository links remain.
- Remove the extra missing-term count below the approved/total count and progress bar.

## Translation method chooser

- Remove the outdated New in 1.0.9 badge and repeated heading/introduction.
- Shorten both method descriptions, retaining upload and language-model disclosures.
- Shorten the shared approved-dictionary footer and remove Settings navigation advice.

## Early Access and plans

- Shorten the Settings plan summary so it does not truncate.
- Remove repeated See Plans, Access verified and generic plan-name captions.
  Actual product, lifetime, renewal and expiry information remains.
- Remove the explanation below the Show Early Access Badge toggle.
- Shorten the support message and app-only/Labs notices. The app remains optional
  support; the page does not imply a purchase of Star Citizen items or game access.
- Shorten Apple subscription-management guidance. Prices, restore controls, purchase
  terms and legal links remain.

## Privacy and diagnostics

- Replace the app-preview paragraph with one compact App Previews / Hidden row.
- Combine the lock timing and authentication explanations into one footer; remove
  the separate explanatory card. Default-off state and authentication rules remain.
- Shorten copied-report alerts on sign-in, loading and dashboard screens to
  “Review before sharing.”

## Reviewed and retained

Feedback, Buy Back, event-calendar/detail, ship-content/detail, browser verification
and checkout screens keep their useful labels, data and actionable errors. Feedback
opt-ins/previews, uncertain event-date notices, payment status, browser boundaries,
subscription terms and destructive confirmations were not removed.

Offline UI checks cover sign-in/Advanced, main inventory tabs, Hangar details/logs,
Account tools/background selection, game packages, Settings/privacy/feedback,
translation choices, referrals, plans, and CCU in English and Chinese. Live RSI and
Apple-owned payment/verification sheets were not submitted during this review.
