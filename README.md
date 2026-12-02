# Spookyfolio

Spookyfolio is a native Flutter mobile client for [Ghostfolio](https://github.com/ghostfolio/ghostfolio), designed to connect directly to the REST API rather than embed the web interface.

The client connects to Ghostfolio Cloud, self-hosted Ghostfolio and Ghostfolio-NG through native REST integration. Standard Ghostfolio capabilities are kept separate from Ghostfolio-NG-specific extensions.

Activity creation is supported, including explicit save confirmation and backend authorization. Ghostfolio-NG additionally supports the negative Cash balance confirmation flow. Activity editing and explicitly confirmed deletion are supported from the main Activity feed, with session-aware authorization and a refresh after confirmed completion.

> **Status:** release candidate `0.2.0+36`. The integrated application has passed automated and functional Android checks. The signed 0.2.0 release APK still requires device validation and approval before publication. See the [0.2.0 release notes](docs/releases/0.2.0.md). Spookyfolio remains an early-stage application and has not undergone a comprehensive security audit.

## Implemented features

- Server selection, connectivity inspection, authentication and securely persisted credentials, including Ghostfolio Cloud signup.
- Dashboard Overview, Allocations and Invested vs Earned, using server-reported values and a shared performance range.
- Holdings with an allocation chart and read-only holding details and transactions.
- Accounts overview and account details with Overview, Balances and Activity subsections.
- Paginated Activity with transaction details, remote asset lookup and a temporary asset filter.
- Authenticated activity creation and editing for BUY, SELL, DIVIDEND, FEE and INTEREST, with a validated review and explicit Save action; confirmed deletion from the main feed.
- Optional account cash balance updates for eligible activities, with date and account restrictions.
- Ghostfolio-NG-specific tax support and explicit negative Cash balance confirmation when required by the backend.
- Shared account selection and server-side filtering for portfolio values, performance and Activity.
- System, light and dark appearance preferences, an About page and theme-aware native Android splash branding.

Financial values and the displayed performance calculation method come from Ghostfolio; unavailable values are not replaced with invented zeros. Holding details are portfolio-wide and are disabled while an account filter is active.

Advanced ROI / ROAI / PnL analysis and additional Ghostfolio-NG-specific functionality remain future work. See the [Roadmap](docs/roadmap.md) for priorities.

## Current navigation

The AppBar retains the application version title. Its **three-dot dropdown menu** selects the main section, highlights the current section and includes **Refresh**.

| Main section | Subsections |
|---|---|
| Dashboard | Overview, Allocations, Invested vs Earned |
| Portfolio | Holdings, Accounts, Activity |
| Settings | Preferences, About |

A bottom Material 3 `NavigationBar` shows icons and labels for the active section's subsections. Dashboard, Portfolio and Settings each retain their own subsections. Horizontal swipes switch subsections and keep the bar selection synchronized. Android Back returns from detail pages, closes an open section menu, or restores the previous section with its remembered subsection.

Navigation preserves the selected account, performance range and loaded Activity pages. Pull-to-refresh is available on all 13 data views: the three Dashboard views, Holdings, Accounts, Activity, the three Account Detail sections and Holding Analysis, Asset, Activity and Cash. Refresh is disabled in Settings. Account Overview reloads detail, catalog allocation and financial summary together; Holding Analysis and Asset refresh portfolio position and instrument detail together. Cash refresh does not request market data.

## Development prerequisites

- Flutter SDK compatible with the constraints in `pubspec.yaml`.
- Android SDK and a configured Android toolchain for Android builds.
- Xcode on macOS for iOS builds (iOS has not been qualified as part of the Android development milestones).

## Build and test

```bash
flutter pub get
flutter analyze
flutter test --concurrency=1
flutter build apk --debug
```

For an Android device connected over ADB:

```bash
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Build outputs and local SDK paths are not committed. Android builds use the Gradle Wrapper checked into `android/`.

## Configuration and security

Spookyfolio uses the configured Ghostfolio server URL and its authentication endpoints. Do not commit security tokens, API keys, local environment files, signing keys, or personal portfolio data. Before reporting a bug, redact server addresses and financial data when needed.

## Documentation

- [Changelog](CHANGELOG.md): development builds and their validation status.
- [Architecture](docs/architecture.md): API, session, filtering and data ownership.
- [Roadmap](docs/roadmap.md): implemented navigation, agreed priorities and future work.

## Relationship to Ghostfolio

Spookyfolio is a separate mobile client project, not an official Ghostfolio application. Ghostfolio and its trademarks belong to their respective owners.

## License

Spookyfolio is licensed under the [GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0). It is an independent project and is not affiliated with or endorsed by the Ghostfolio maintainers.

See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution guidelines.
