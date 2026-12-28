# Spookyfolio

<img src="docs/images/spookyfolio-banner.webp" alt="Spookyfolio — mobile companion for Ghostfolio, with portfolio charts, holdings, activity, accounts and direct Android downloads" width="100%">

Spookyfolio is a native Flutter mobile client for [Ghostfolio](https://github.com/ghostfolio/ghostfolio), designed to connect directly to the REST API rather than embed the web interface.

The client connects to Ghostfolio Cloud, self-hosted Ghostfolio and Ghostfolio-NG through native REST integration. Standard Ghostfolio capabilities are kept separate from Ghostfolio-NG-specific extensions.

Activity creation is supported, including explicit save confirmation and backend authorization. Ghostfolio-NG additionally supports the negative Cash balance confirmation flow. Activity editing and explicitly confirmed deletion are supported from the main Activity feed, with session-aware authorization and a refresh after confirmed completion.

> **Status:** source version `0.8.0`, introducing an interactive Markets dashboard and benchmark details, and moving Ghostfolio-NG Portfolio Goals into the Portfolio section. See [GitHub Releases](https://github.com/piggei/spookyfolio/releases) for published application packages. Signed release qualification is separate from development validation. Spookyfolio remains an early-stage application. The development source has undergone a maintainer-directed security review, not an independent penetration test or certification. See the [security policy](SECURITY.md). Published packages do not automatically include later source fixes.

## Download and installation

Spookyfolio for Android is distributed directly through [GitHub Releases](https://github.com/piggei/spookyfolio/releases).

**Spookyfolio is not available on Google Play and will not be published there.**

[<img src="docs/images/badge_github.svg" alt="Download from GitHub Releases" height="48">](https://github.com/piggei/spookyfolio/releases) [<img src="docs/images/badge_obtainium.png" alt="Get it on Obtainium" height="48">](https://apps.obtainium.imranr.dev/redirect?r=obtainium%3A%2F%2Fapp%2F%257B%2522id%2522%253A%2522io.github.piggei.spookyfolio%2522%252C%2522url%2522%253A%2522https%253A%252F%252Fgithub.com%252Fpiggei%252Fspookyfolio%2522%252C%2522author%2522%253A%2522piggei%2522%252C%2522name%2522%253A%2522Spookyfolio%2522%257D)

Download the APK manually or use [Obtainium](https://github.com/ImranR98/Obtainium) to track and install updates directly from the same GitHub releases. The Obtainium badge imports the Spookyfolio configuration after your confirmation.

For APK installation, Obtainium, ADB, updates and building from source, see the [Installation Guide](INSTALLATION.md).

### Experimental iOS support

Spookyfolio can also be built for iPhone, iPad and compatible iOS
simulators. Android remains the primary supported platform.

When provided, GitHub Releases include:

- An unsigned IPA for experimental installation using third-party
  sideloading tools such as Sideloadly or AltStore Classic.
- A debug simulator package for compatible cloud or local iOS simulators.

The experimental iOS implementation has been successfully built and
functionally tested on Revyl, including connection to Ghostfolio and
portfolio navigation.

Spookyfolio 0.7.2 also passed functional acceptance on an iOS
simulator, including independent local navigation preferences.

Physical iOS device installation and credential persistence have not
yet been qualified. Spookyfolio is not distributed through the Apple
App Store or TestFlight.

See the [iOS installation instructions](INSTALLATION.md#experimental-ios-installation)
for requirements and limitations.

## Screenshots

Spookyfolio screenshots from different application versions, showing a demonstration portfolio in dark and light mode.
Select any screenshot to view it at full resolution.

<table>
  <tr>
    <th>Portfolio Overview</th>
    <th>Allocations</th>
    <th>Holdings</th>
  </tr>
  <tr>
    <td width="33%"><a href="docs/images/screenshots/overview-dark.webp"><img src="docs/images/screenshots/overview-dark.webp" alt="Portfolio overview in dark mode" width="230"></a></td>
    <td width="33%"><a href="docs/images/screenshots/allocations-dark.webp"><img src="docs/images/screenshots/allocations-dark.webp" alt="Portfolio allocations in dark mode" width="230"></a></td>
    <td width="33%"><a href="docs/images/screenshots/holdings-dark.webp"><img src="docs/images/screenshots/holdings-dark.webp" alt="Holdings in dark mode" width="230"></a></td>
  </tr>
  <tr>
    <th>Holdings</th>
    <th>Activity</th>
    <th>Accounts</th>
  </tr>
  <tr>
    <td width="33%"><a href="docs/images/screenshots/holdings-light.webp"><img src="docs/images/screenshots/holdings-light.webp" alt="Holdings in light mode" width="230"></a></td>
    <td width="33%"><a href="docs/images/screenshots/activity-light.webp"><img src="docs/images/screenshots/activity-light.webp" alt="Activity in light mode" width="230"></a></td>
    <td width="33%"><a href="docs/images/screenshots/accounts-light.webp"><img src="docs/images/screenshots/accounts-light.webp" alt="Accounts in light mode" width="230"></a></td>
  </tr>
  <tr>
    <th>Profit and Loss Calendar</th>
    <th>Daily and Cumulative PnL</th>
    <th>Holdings Allocation</th>
  </tr>
  <tr>
    <td width="33%"><a href="docs/images/screenshots/pnl-calendar-dark.webp"><img src="docs/images/screenshots/pnl-calendar-dark.webp" alt="Profit and loss calendar in dark mode" width="230"></a></td>
    <td width="33%"><a href="docs/images/screenshots/pnl-charts-dark.webp"><img src="docs/images/screenshots/pnl-charts-dark.webp" alt="Daily and cumulative PnL charts in dark mode" width="230"></a></td>
    <td width="33%"><a href="docs/images/screenshots/holdings-allocation-dark.webp"><img src="docs/images/screenshots/holdings-allocation-dark.webp" alt="Holdings allocation chart in dark mode" width="230"></a></td>
  </tr>
</table>

## Implemented features

- Presentation and Zen display modes follow server settings, with independent local options to enable either mode. Local options cannot disable active server restrictions.
- Ghostfolio-NG PnL and portfolio Goals tab visibility is controlled exclusively through local Spookyfolio settings. Both tabs are visible by default, subject to existing display restrictions. Preferences persist on the device independently of the connected account or server.

- Server selection, connectivity inspection, authentication and securely persisted credentials, including Ghostfolio Cloud signup.
- Dashboard Overview, Allocations and Invested vs Earned, using server-reported values and a shared performance range.
- Read-only Markets dashboard for standard Ghostfolio and Ghostfolio-NG, with market benchmarks, distance from all-time highs and 50-day and 200-day trends.
- Permission-aware Fear & Greed Index with an interactive 365-day historical chart where available.
- Interactive benchmark price details with 1M, 3M, 6M, 1Y and MAX periods, latest quotations and period-specific price extrema. See [Markets](docs/markets.md).
- Holdings with an allocation chart and read-only holding details and transactions.
- Allocation and holdings donut charts use a ten-color palette with circular adjacency-aware color assignment.
- Accounts overview and account details with Overview, Balances and Activity subsections, plus authorized creation, editing and explicitly confirmed deletion. Accounts with linked activities cannot be deleted.
- Reviewed historical account balance creation, fixed-date editing and deletion for traditional accounts; managed NG Daily Balances reuse Cash reconciliation. See [historical balances](docs/historical-balances.md).
- Paginated Activity with transaction details, remote asset lookup and a temporary asset filter.
- Authenticated activity creation and editing for BUY, SELL, DIVIDEND, FEE and INTEREST, with a validated review and explicit Save action; confirmed deletion from the main feed.
- Optional account cash balance updates for eligible activities, with date and account restrictions aligned with standard Ghostfolio.
- Account performance indicators using server-reported monetary change and percentage return, including FX.
- NG Cash journals, manual operations, preferences, reconciliations and atomic server-side transfers.
- Read-only Ghostfolio-NG PnL dashboard, with daily, weekly, monthly and rolling 30-day calendar views, server-calculated period returns and daily and cumulative monetary charts with independent period selection. PnL covers the entire portfolio. See [NG PnL](docs/portfolio-pnl.md).
- Read-only Ghostfolio-NG portfolio Goals, including actual versus target allocations, tolerance, allocation drift and independent account selection. See [Portfolio Goals](docs/portfolio-goals.md).
- Coordinated refresh after confirmed activity mutations and verified financial context changes.
- Application localization in 14 languages, with persisted preferences available before login and in Settings.
- Regional number and date formatting independent of interface language, with preserved original currency units and write precision.
- Ghostfolio-NG-specific tax support and explicit negative Cash balance confirmation when required by the backend.
- Shared account selection and server-side filtering for portfolio values, performance and Activity.
- System, light and dark appearance preferences, an About page and theme-aware native Android splash branding.

Financial values and the displayed performance calculation method come from Ghostfolio. Financial reads verify the applicable profile context without performing client-side FX conversion; this does not guarantee an atomic backend snapshot.

Financial values remain server-owned; unavailable values are not replaced with invented zeros. NG Goals calculates allocation comparisons locally from server-provided valuations and the configured target profile. Holding details are portfolio-wide and are disabled while an account filter is active.

Further advanced ROI / ROAI analysis and additional Ghostfolio-NG-specific functionality remain future work. See the [Roadmap](docs/roadmap.md) for priorities.

## Language and regional format

Choose the interface language and regional number/date format independently on the initial connection screen or in **Settings → Preferences**. Both may follow the device settings, and explicit choices are saved locally. Supported languages are English, Italian, Catalan, German, Spanish, French, Japanese, Korean, Dutch, Polish, Portuguese, Turkish, Ukrainian and Chinese. Unsupported device languages fall back to English.

Changing language preserves the current session, navigation, loaded views, filters, editor contents and confirmation state. Custom names and notes retain their original text. Formatting preferences do not convert currencies or change submitted financial values.

## Current navigation

The AppBar displays the application version without the build number. The About page displays the installed version and build number, including a Debug or Profile indicator based on the actual Flutter build mode. Its **three-dot dropdown menu** selects the main section, highlights the current section and does not include a Refresh action.

| Main section | Subsections |
|---|---|
| Dashboard | Overview, Earnings, PnL (NG only), Allocations, Markets |
| Portfolio | Holdings, Accounts, Activity, Goals (NG only) |
| Settings | Preferences, About |

Markets is hidden in Zen mode. Portfolio Goals remains subject to its independent local NG navigation preference and existing display restrictions.

A bottom Material 3 `NavigationBar` shows icons and labels for the active section's subsections. Dashboard, Portfolio and Settings each retain their own subsections. Horizontal swipes switch subsections and keep the bar selection synchronized. Android Back returns from detail pages, closes an open section menu, or restores the previous section with its remembered subsection.

Navigation preserves the selected account, performance range and loaded Activity pages. Pull-to-refresh remains available on the 13 established data views: the three Dashboard views, Holdings, Accounts, Activity, the three Account Detail sections and Holding Analysis, Asset, Activity and Cash. The NG account Cash Movements journal adds a fourteenth refreshable view, NG Goals adds a fifteenth, and the NG PnL calendar adds a sixteenth. Markets adds an independent refreshable destination, without reloading portfolio values. Settings contain local preferences and static app information, without a data-refresh action. Account Overview reloads detail, catalog allocation and financial summary together; Holding Analysis and Asset refresh portfolio position and instrument detail together. Cash refresh does not request market data.

## Community & Discussions

Join the [Spookyfolio community](https://github.com/piggei/spookyfolio/discussions) to ask questions, share experiences, suggest ideas or discuss translations.

- [Welcome to Spookyfolio](https://github.com/piggei/spookyfolio/discussions/22): introduce yourself and share your feedback.
- [Open an issue](https://github.com/piggei/spookyfolio/issues/new/choose): report a reproducible bug, request a specific feature or suggest a translation improvement.
- [Contributing guidelines](CONTRIBUTING.md): learn how to contribute safely.

Please search existing issues and discussions first, and redact private server addresses, credentials and personal financial information before sharing screenshots or diagnostic information. For vulnerabilities, use the [private reporting form](https://github.com/piggei/spookyfolio/security/advisories/new) and follow the [security policy](SECURITY.md).

## Development prerequisites

- Flutter SDK compatible with the constraints in `pubspec.yaml`.
- Android SDK and a configured Android toolchain for Android builds.
- Xcode on macOS for experimental iOS builds. Maintainers can also use the dedicated GitHub Actions workflow.

## Build and test

For independent builds from source:

```bash
flutter pub get
flutter analyze
flutter test --concurrency=1
flutter build apk --debug
```

Maintainers of the official repository use `./scripts/build-android.sh debug`
for centrally numbered Android APKs instead of the raw Flutter build command.
See the [Android release workflow](docs/android-release.md) for controlled
build numbering, local build settings and promotion of qualified APKs.
See the [iOS release workflow](docs/ios-release.md) for experimental
iOS qualification and coordinated release publication.

For an independently built debug APK on an Android device connected over ADB:

```bash
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Build outputs and local SDK paths are not committed. Android builds use the Gradle Wrapper checked into `android/`.

## Configuration and security

Spookyfolio uses the configured Ghostfolio server URL and its authentication endpoints. Prefer HTTPS even on a local network. HTTP is retained for literal private/loopback IPv4 addresses for compatibility and can expose credentials and financial data, including during automatic session restoration. See [connection security](docs/connection-security.md). Do not commit security tokens, API keys, local environment files, signing keys or personal portfolio data. Report vulnerabilities privately as described in [SECURITY.md](SECURITY.md).

## Documentation

- [Installation Guide](INSTALLATION.md): Android installation, Obtainium, experimental iOS installation and building from source.
- [iOS release workflow](docs/ios-release.md): qualification, artifact verification and distribution.
- [Changelog](CHANGELOG.md): development builds and their validation status.
- [Release notes for 0.8.0](docs/releases/0.8.0.md): Markets, interactive sentiment and benchmark details.
- [Release notes for 0.7.2](docs/releases/0.7.2.md): independent local NG navigation preferences.
- [Release notes for 0.7.1](docs/releases/0.7.1.md): mobile display preferences and configurable NG navigation.
- [Release notes for 0.7.0](docs/releases/0.7.0.md): PnL charts, improved donut colors and compact financial reviews.
- [Release notes for 0.6.0](docs/releases/0.6.0.md): NG PnL calendar, Daily NAV and compact navigation.
- [Release notes for 0.5.3](docs/releases/0.5.3.md): security maintenance, native privacy and release integrity.
- [Release notes for 0.5.2](docs/releases/0.5.2.md): chart consistency, adaptive allocation visibility and About page improvements.
- [Release notes for 0.5.1](docs/releases/0.5.1.md): version display and Android release infrastructure.
- [Release notes for 0.5.0](docs/releases/0.5.0.md): application localization, independent regional formatting and connection-screen improvements.
- [Release notes for 0.4.0](docs/releases/0.4.0.md): Portfolio Goals, navigation improvements and validation.
- [Markets](docs/markets.md): market data contracts, permissions and interactive historical charts.
- [Portfolio Goals](docs/portfolio-goals.md): NG target comparison, account selection and limitations.
- [NG PnL dashboard](docs/portfolio-pnl.md): financial contracts, presentation, scope and qualification requirements.
- [Release notes for 0.3.0](docs/releases/0.3.0.md): new features, improvements and known limitations.
- [Architecture](docs/architecture.md): API, session, filtering and data ownership.
- [Roadmap](docs/roadmap.md): implemented navigation, agreed priorities and future work.
- [Account management](docs/account-management.md): account operations and performance.
- [Historical balances](docs/historical-balances.md): balance history and legacy API limitations.
- [NG Cash management](docs/ng-cash-management.md): Cash operations, contracts and limitations.

## Relationship to Ghostfolio

Spookyfolio is a separate mobile client project, not an official Ghostfolio application. Ghostfolio and its trademarks belong to their respective owners.

## License

Spookyfolio is licensed under the [GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0). It is an independent project and is not affiliated with or endorsed by the Ghostfolio maintainers.

See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution guidelines.


### Current scope

Import/export and broker synchronization remain web-only. Account-filtered PnL requires future NG backend support. Further advanced financial analysis remains future work. See the [Changelog](CHANGELOG.md) for the distinction between development qualification, Android device acceptance and signed release qualification.
