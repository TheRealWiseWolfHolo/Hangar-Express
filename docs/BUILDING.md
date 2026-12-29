# Build and configuration

Open `Hanger Express.xcodeproj` in Xcode and select the shared `Hanger Express` scheme.
See [Testing](TESTING.md) for the simulator and test setup.

Public configuration values are blank. Set the following values in the ignored
`Config/Local.xcconfig` file or a private build configuration.

| Setting | Purpose |
| --- | --- |
| `REMOTE_PRIMARY_BASE_URL` | Primary hosted data feeds |
| `REMOTE_FALLBACK_BASE_URL` | Backup hosted data feeds |
| `REMOTE_TRANSLATION_BASE_URL` | Item dictionary and translation review |
| `REMOTE_IP_REGION_URL` | Sign-in region check |
| `REMOTE_REFERRAL_REWARDS_BASE_URL` | Public referral rewards and event calendars |
| `SUPPORT_EMAIL_ADDRESS` | Feedback email recipient |

Release builds require all six settings. The five remote settings must use HTTPS.
A Debug build without a support address disables feedback sending. Keep real
addresses, endpoints, credentials, build logs, and private notes out of GitHub.

## Documentation

- [Support](../SUPPORT.md) and [email feedback](FEEDBACK.md)
- [Architecture](ARCHITECTURE.md) and [account operations](ACCOUNT_OPERATIONS.md)
- [Security](SECURITY.md) and [network diagnostics](NETWORK_DIAGNOSTICS.md)
- [Inventory presentation](INVENTORY_PRESENTATION.md) and [referrals](REFERRALS.md)
- [Tests](TESTING.md) and [performance measurements](PERFORMANCE.md)
