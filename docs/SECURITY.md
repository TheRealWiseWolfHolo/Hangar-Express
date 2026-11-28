# App security

Version 1.1.2 adds checks around sign-in, checkout, cookies, redirects, and support
logs. These are client protections, not a guarantee that every connected service
is secure.

## Credentials and browser pages

`RSISecurityPolicy` permits native credentials only on HTTPS
`robertsspaceindustries.com` and `www.robertsspaceindustries.com`, with the default
HTTPS port and no username or password in the URL. Cookie-domain membership alone
does not grant credential privileges.

Login autofill checks both the WebView URL and the actual document. It runs in
`WKContentWorld.defaultClient`, without credential globals or persistent page
timers. Its retry task stops on navigation, completion, or dismissal. Values
entered into the trusted page's form remain visible to that page's own scripts.

Checkout automation runs only on recognized RSI cart routes. It checks the current
document before injection and authenticated requests. Its page-world script uses
only the token/device fallbacks needed by the helper; it does not inject the native
account-auth cookie. System cookie handling supplies HTTP-only cookies.

Checkout messages must match the WebView, main frame, origin, document, checkout
ID, and document ID. Messages and fields have size limits. Log text cannot report
a successful purchase, and completion is accepted only once.

## Payment navigation

Supported Alipay and WeChat Pay pages and the allowlisted live Adyen and Stripe
payment hosts may stay inside checkout. Up to two payment windows can stay open.
Each keeps its WebKit opener and history, with the original checkout underneath.
Payment pages receive no native RSI credential or checkout automation privileges.

Alipay and WeChat schemes require an actual trusted WebKit source in any frame.
For a supported HTTPS wallet link, iOS tries to open the associated app. The
original WebKit request continues if iOS cannot open it. Launching a wallet by
scheme or universal link does not confirm a purchase. If a scheme cannot open,
the checkout offers an error message.

Open RSI Cart in Browser opens the public RSI cart URL in the system browser.
The browser uses its own sign-in session. This action sends no in-app cookies,
payment URLs, or form submissions. Checkout diagnostics record policy blocks and
network error codes without paths, queries, or payment payloads.

Other supported payment providers open externally. User-followed HTTPS links may
also open externally; unexpected redirects and unsafe main-frame schemes are
blocked. A compromised trusted RSI page remains outside the protection offered
by an origin allowlist.

## Cookies and redirects

Cookie checks cover domain, host-only status, path, expiry, names, and values.
Refreshed deletion cookies remove matching saved cookies. Browser stores are
nonpersistent and separate; checkout never imports the shared system cookie jar.
Detach cancels browser tasks, clears native credentials, and rejects stale callbacks.

`RSIAuthenticatedRedirectDelegate` permits at most ten redirects and keeps the
original trusted HTTPS origin. It rebuilds scoped cookie/RSI headers and removes
inherited authorization headers. Redirected GET/HEAD requests do not replay a
request body. System certificate validation remains enabled.

## Diagnostics and feedback

`DiagnosticPrivacy` filters known credentials, account fields, private endpoints,
unsafe URL parts, and email addresses. Raw account HTML, arbitrary error
dictionaries, and raw authentication responses are omitted. Error chains and
fields are bounded; exported reports are capped at 64 KiB.

Copied diagnostics use the local-only clipboard option and expire after ten
minutes. This cannot retract copies already saved elsewhere. Activity, inventory
identifiers, timestamps, and other support details may remain: review before sharing.

Feedback logs and app/device details start off. Users select screenshots, preview
attachments, and send through their mail app. Images are re-encoded without
original filenames or location metadata. Pixels are not automatically redacted.
Temporary share files are protected and excluded from backup.

The support address is read from private build configuration. Public settings are
blank; tests use a synthetic address. See [feedback](FEEDBACK.md) and
[network diagnostics](NETWORK_DIAGNOSTICS.md).

## Saved account data

Account snapshots and recovery copies use iOS Complete File Protection and are
excluded from device backups. Every atomic replacement reapplies these settings.
Existing files, including inactive accounts, migrate to SHA-256 filenames that
conceal account names; hashing a filename is not encryption. Corrupt originals are
preserved, future-format snapshots are not overwritten, and recovery copies are
limited to two and 64 MiB per account.

Reads are capped at 64 MiB and JSON nesting is checked before decoding. When the
device is locked, storage reports a failure rather than claiming a save succeeded.
The latest pending save is retried after unlocking while the app remains running.
Deleting an account or clearing storage supersedes pending writes. An app terminated
before retry can lose those unsaved changes; refresh after returning if needed.

## Screen privacy and App Lock

Inactive and background windows show a privacy cover, including above sheets,
checkout and mail. The underlying views and accepted account operations remain in
place. Covering the screen does not cancel a submitted RSI action.

App Lock is optional and starts off. **Settings → Privacy & Security** offers the lock
switch. Each window locks independently when it enters the background, including
a quick device lock/unlock. Cold launches require an unlock too. System
authentication interruptions cover the screen without triggering another lock. Backgrounding or locking the device invalidates pending app unlocks.

When a locked window becomes active, verification starts automatically. Face ID or
Touch ID uses Apple's device-passcode fallback if needed. Cancelling or failing
verification keeps the app covered and shows **Try Again**; closing the system
prompt does not immediately reopen it. A new return from the background starts a
fresh attempt. Enabling the lock does not re-prompt the window just verified.

After successful verification, a local ship silhouette sweeps upward to reveal
the screen. The transition does not authorize access and never runs after a failed
or cancelled attempt. Interaction stays blocked until it finishes. Backgrounding,
device locking or losing the scene immediately restores the opaque cover and
invalidates the transition. Reduce Motion uses a short fade instead.

Ship layers and cutout masks are prepared while the window is locked. These local
graphics stay hidden, noninteractive and excluded from accessibility until successful
verification and scene activation. The prepared view is reused for the reveal;
backgrounding, unavailable protected data and scene removal discard unused graphics.
This does not capture account screenshots. Native Face ID prompt dismissal is still
controlled by iOS.

Text translation wipes wait until the window is visible and the ship reveal has
finished. Translation work can continue while covered; only its presentation is
deferred. Interrupted wipes resume with the latest text after the next reveal.

The Unlock Animation section sits directly below App Lock in Privacy & Security.
**Settings → Privacy & Security → Unlock Ship** selects Arrow, Gladius, F7C Hornet Mk II,
Sabre, Vanguard Warden or Esperia Blade. Each uses a local vector and a matching reveal mask;
choosing or playing one makes no network request. The choice stays on the device
and does not change App Lock authorization.

**Unlock Color** offers eight presets with ship previews: white, cyan, blue, purple,
pink, red, orange and green. It sets the edges, glow and trails. Previously saved custom
colors remain until a preset is selected. The
opaque color is stored locally as sRGB; white is the default. Changing it rebuilds
unused preloaded graphics without changing authentication or screen privacy.

**Settings → Privacy & Security → Unlock Animation Speed** optionally adjusts the ship to
0.3×–2×. The choice stays on the device and defaults off (normal 1× speed). This
changes only visual duration; authentication and lock settings are unaffected.
Reduce Motion keeps its short fade.

Unlocking and changing lock settings use Apple's device-owner authentication:
Face ID, Touch ID, or the device passcode. The app does not receive biometric data
or the passcode. App Lock protects access through the interface; it does not replace
device security, Keychain policy or authentication for irreversible RSI actions.

## Download and image limits

Native responses are streamed through the caller's URLSession and task delegate,
so existing cookies, redirects and diagnostics remain in force. Limits apply to
received bytes even without an honest Content-Length: JSON 8 MiB, RSI HTML 16 MiB,
and images 16 MiB. JSON nesting, strings and structural tokens are also bounded.
Invalid responses cannot replace a validated hosted feed; existing offline-fallback
and expiry rules still apply. Persisted feed envelopes are capped at 12 MiB.
Auxiliary calendar, translation and profile-option JSON caches also use bounded
reads before decoding.

Raster input is limited to 32 million pixels and a 16,384-pixel edge. ImageIO
thumbnails and rendered output have a 2,048-pixel edge limit. Four image pipelines
and two SVG renderers may run at once. SVGs are limited to 1 MiB, a restricted vector
subset, bounded XML/reference expansion and a 15-second renderer timeout. Scripts,
external resources, filters, animation, CSS escapes/comments and stylesheet resource
references are rejected; ordinary paths, gradients and simple color rules remain.
SVG rendering uses an isolated, script-free WebKit image document.

Processed-image disk entries have a 256 MiB budget; public-feed entries have a
32 MiB budget. These count rounded file sizes and evict older writes. URLCache has
its own 128 MiB disk budget. Filesystem metadata and temporary atomic replacements
can briefly use additional space. Rejected artwork may show a placeholder; oversized
feeds or pages report an error and retain saved data where available.

The app privacy manifest declares app-container file metadata and app-only
preferences for these cache and lock features, using Apple's
[approved API reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype).

## Validation limits

Tests cover hostile origins, cookies, redirects, stale messages, cancellation,
redaction, size limits, protected-storage recovery, per-window lock state, and
feedback attachments. Offline WebKit tests verify
credential and frame boundaries without weakening TLS checks.

These checks do not exercise live sign-in, payments, destructive RSI actions,
native mail delivery, or signed-device behavior. Actual device-lock file access,
biometrics/passcode and task-switcher snapshots require signed-device validation. See [testing](TESTING.md).

Checkout source-origin conversion rejects blank, opaque and malformed origins
without passing raw values to trapping URLComponents setters. The first trusted
checkout navigation can start from a blank frame. An unknown source grants no
wallet handoff or checkout bridge permission, and is never replaced with the target
URL. Both navigation/popup handling and script messages use the same conversion.
