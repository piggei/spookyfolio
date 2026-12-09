# Installing Spookyfolio

Spookyfolio is a free and open-source native mobile client for Ghostfolio and Ghostfolio-NG.

The Android application is distributed directly through GitHub Releases, allowing users to install it without relying on a commercial application store.

**Spookyfolio is not available on Google Play and will not be published there.** Direct distribution is a deliberate choice of the project.

## Installation methods

| Method | Recommended for |
|---|---|
| Direct APK download | Manual installation |
| Obtainium | Recommended for ongoing update management |
| ADB installation | Advanced users and developers |
| Build from source | Developers and contributors |
| iOS unsigned IPA | Experimental physical device testing |
| iOS simulator package | Compatible iOS simulators |

## 1. Download and install the APK

This is the recommended installation method for most users. No computer, development tools or Google Play account is required.

1. Open the official [Spookyfolio Releases](https://github.com/piggei/spookyfolio/releases) page on your Android device.
2. Select the latest stable release.
3. Expand the **Assets** section.
4. Download the Android APK. If a universal APK is provided, select it unless you specifically need an architecture-specific build.
5. Open the downloaded APK.
6. If Android requests permission to install applications from this source, allow it for the browser or file manager you are using.
7. Confirm the installation.
8. Launch Spookyfolio from your application launcher.

You can revoke the permission to install applications from that source once the installation is complete.

Always download Spookyfolio from the official GitHub repository. Avoid APK files distributed through unofficial websites or third-party download services.

The source code archives listed under GitHub Releases are intended for developers and cannot be installed directly as Android applications.

## 2. Install and update using Obtainium

[Obtainium](https://github.com/ImranR98/Obtainium) is an independent open-source Android application that checks for releases and installs updates directly from their original sources. It uses the same official Spookyfolio APKs from GitHub Releases; no separate APK distribution channel is involved.

[<img src="docs/images/badge_obtainium.png" alt="Get it on Obtainium" height="48">](https://apps.obtainium.imranr.dev/redirect?r=obtainium%3A%2F%2Fapp%2F%257B%2522id%2522%253A%2522io.github.piggei.spookyfolio%2522%252C%2522url%2522%253A%2522https%253A%252F%252Fgithub.com%252Fpiggei%252Fspookyfolio%2522%252C%2522author%2522%253A%2522piggei%2522%252C%2522name%2522%253A%2522Spookyfolio%2522%257D)

1. Install Obtainium from its [official releases](https://github.com/ImranR98/Obtainium/releases).
2. On your Android device, tap the badge above and confirm the configuration import in Obtainium.
3. Allow Obtainium to install applications if Android requests permission.
4. Install Spookyfolio, or let Obtainium recognize your existing release installation.
5. Use Obtainium to check for and install subsequent stable updates.

Alternatively, open **Add App** in Obtainium and enter:

`https://github.com/piggei/spookyfolio`

Keep prereleases excluded. The default GitHub source settings recognized the universal APK and the existing Spookyfolio 0.4.0 installation in device testing. An actual upgrade to a subsequent release has not yet been qualified.

If the badge does not open Obtainium, use the manual URL method above. The badge uses the [documented Obtainium redirect](https://wiki.obtainium.imranr.dev/deep_links/); it does not silently install the application.

## 3. Install using ADB

Android Debug Bridge (ADB) allows you to install or update Spookyfolio from a computer connected to your Android device.

This method is supported on Windows, Linux and macOS.

### Requirements

- [Android SDK Platform Tools](https://developer.android.com/tools/releases/platform-tools).
- An Android device with Developer Options and USB debugging enabled.
- A USB connection or an authorized wireless debugging connection.
- A Spookyfolio APK downloaded from the official GitHub Releases page.

### Connect your device

Connect your Android device to your computer and authorize the debugging connection when prompted.

Verify the connection:

```sh
adb devices
```

Your device should appear in the list with the status `device`.

### Install Spookyfolio

Run the following command, replacing `spookyfolio.apk` with the actual name or path of the downloaded APK:

```sh
adb install spookyfolio.apk
```

ADB should report `Success` when the installation is complete.

### Install or update while preserving application data

```sh
adb install -r spookyfolio.apk
```

The `-r` option allows an existing compatible installation to be replaced while preserving its application data.

If multiple Android devices are connected, specify the target device:

```sh
adb -s DEVICE_SERIAL install -r spookyfolio.apk
```

Replace `DEVICE_SERIAL` with the identifier reported by `adb devices`.

On Windows, if ADB is not available in your PATH, run these commands from the Platform Tools directory using `.\adb.exe`.

For additional information, see the official [Android Debug Bridge documentation](https://developer.android.com/tools/adb).

## 4. Updating Spookyfolio

Since Spookyfolio is distributed independently of Google Play, updates are obtained from the project's GitHub Releases, either manually or through Obtainium.

To update an existing installation:

1. Download the newer APK from the official repository.
2. Open the APK on your device.
3. Confirm the update.

Alternatively, use Obtainium to check for and install the update, or use ADB:

```sh
adb install -r spookyfolio.apk
```

An in-place update normally preserves your application preferences, server configuration and stored credentials, provided that the new APK uses a compatible application identifier and signing certificate.

Do not uninstall the existing application before updating unless this is specifically required.

Uninstalling Spookyfolio removes its local application data and may require you to configure your server and authenticate again. Portfolio data stored on your Ghostfolio server is not deleted by uninstalling the mobile application.

If Android reports a signing certificate mismatch, make sure that both installations originate from the same trusted distribution channel. Development builds may use a different signing certificate from published release builds.

Read the release notes before installing a new version, especially when upgrading from a development build.

## 5. Building from source

Spookyfolio is open source. Developers and contributors can build the application independently.

### Requirements

- Git.
- Flutter SDK compatible with the project's `pubspec.yaml`.
- Android SDK.
- A configured Android development toolchain.

Check your development environment:

```sh
flutter doctor
```

Clone the repository:

```sh
git clone https://github.com/piggei/spookyfolio.git
cd spookyfolio
```

For a reproducible build, check out the Git tag corresponding to the desired release.

Install dependencies:

```sh
flutter pub get
```

### Build a debug APK

```sh
flutter build apk --debug
```

The generated APK is located at:

`build/app/outputs/flutter-apk/app-debug.apk`

Install it on a connected Android device:

```sh
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

### Build a release APK

Configure Android release signing as required by the project and run:

```sh
flutter build apk --release
```

The generated APK is normally located at:

`build/app/outputs/flutter-apk/app-release.apk`

Self-built APKs may use a different signing certificate from the project's published APKs and may therefore not support in-place updates of official release installations.

Debug builds are intended for development and testing, not regular distribution.

See the [Flutter Android deployment documentation](https://docs.flutter.dev/deployment/android) for additional information about building and signing Android applications.

## 6. Initial configuration

Spookyfolio is a mobile client and requires access to a compatible Ghostfolio server.

The application can connect to:

- Ghostfolio Cloud.
- Self-hosted Ghostfolio.
- Ghostfolio-NG.

After installation:

1. Launch Spookyfolio.
2. Configure or select your Ghostfolio server.
3. Authenticate using your account credentials or security token, as required by the selected server.
4. Start using the application.

Ghostfolio-NG-specific features are available when supported by the connected backend.

Spookyfolio communicates directly with your configured server through its REST API. Installing Spookyfolio does not install or replace the Ghostfolio backend.

## 7. Security and download integrity

Spookyfolio interacts with sensitive financial information. Users should take appropriate precautions when installing and configuring the application.

- Download APK files only from the official GitHub repository.
- Prefer stable releases over experimental or development builds.
- Verify published checksums or signing information when provided.
- Use HTTPS for connections to Ghostfolio servers, including local self-hosted servers. Local HTTP is an unencrypted compatibility option; credentials and portfolio data can be intercepted or modified, including during automatic session restoration. See [connection security](docs/connection-security.md).
- Never share authentication tokens or server credentials.
- Do not disable Android security protections globally to install the application.
- Disable USB or wireless debugging when it is no longer needed.

If a SHA-256 checksum is provided with a release, you can verify the downloaded APK before installing it.

**Linux:**

```sh
sha256sum spookyfolio.apk
```

**macOS:**

```sh
shasum -a 256 spookyfolio.apk
```

**Windows PowerShell:**

```powershell
Get-FileHash .\spookyfolio.apk -Algorithm SHA256
```

Compare the resulting checksum with the value published for that exact release asset.

Spookyfolio is an independent open-source project. The maintainer-directed security review is not an independent penetration test or certification. See the [security policy](SECURITY.md) for reporting and qualification boundaries.

## 8. Other platforms and distribution channels

Android is currently the primary supported and tested mobile platform.

Although Spookyfolio is developed with Flutter, support for other platforms should not be assumed solely because the framework provides cross-platform capabilities.

Experimental iOS builds have been successfully compiled and tested on
Revyl. Physical iPhone and iPad installation remains unqualified.

The official distribution channel for Android APKs is GitHub Releases. Obtainium is an optional installation and update manager for those same APKs.

### Experimental iOS installation

When available, download the iOS packages from the official
[Spookyfolio Releases](https://github.com/piggei/spookyfolio/releases)
page.

#### Physical iPhone or iPad

The unsigned IPA is intended for experimental testing. It cannot be
installed directly like an Android APK.

Compatible third-party sideloading tools may sign and install the
package using your own Apple Account:

- [Sideloadly](https://sideloadly.io/) for Windows and macOS.
- [AltStore Classic](https://altstore.io/) with AltServer.

Follow the current instructions provided by your chosen tool.
Apple may require Developer Mode to be enabled on your device.

With a free Apple Account, signing is generally limited to seven
days and requires periodic renewal. Additional Apple restrictions
may apply.

Do not confuse AltStore Classic with AltStore PAL.

Spookyfolio does not provide an Apple signing certificate or
provisioning profile. No App Store or TestFlight distribution is
currently provided.

Installation on physical iOS devices, signing compatibility and
credential persistence across signing renewals remain unqualified.
The initial deployment target is iOS 15, subject to the actual
requirements of the compiled application and its dependencies.

Use a demonstration account for initial testing. Never provide
Ghostfolio credentials to a sideloading service.

#### Online or local iOS simulator

Download the iOS simulator ZIP rather than the unsigned IPA.

The simulator archive contains a debug build of Runner.app and
can be uploaded to compatible simulator services, including
[Revyl](https://revyl.com/).

A compatible macOS/Xcode environment may also run the simulator
application locally.

The simulator build cannot be installed on a physical iPhone.

Cloud simulators are third-party environments. Use a demonstration
Ghostfolio instance or dedicated test credentials, not private
financial data or production authentication tokens.

#### Updating and integrity

Download subsequent packages from the same official GitHub repository.

Verify the iOS SHA-256 checksums before signing or installing a package.
The published checksum identifies the original unsigned file; signing
will modify its contents.

An update signed with a different identity or application identifier
may not preserve local settings or Keychain credentials.

Report reproducible iOS issues through the project's GitHub Issues,
including the iOS version, installation method and application version.

## 9. Why Spookyfolio is not on Google Play

Spookyfolio is an independently developed open-source application.

The project follows a direct distribution model based on publicly available source code and release artifacts. This allows users to download, inspect, build and install the application independently of commercial application stores.

There are no plans to distribute Spookyfolio through Google Play.

A Google Play account is not required to install or use Spookyfolio.

New versions, release notes, source code and project announcements are available through the official GitHub repository.

## 10. Troubleshooting

| Problem | Suggested action |
|---|---|
| Android blocks APK installation | Check the installation permission for the browser or file manager. |
| App not installed | Verify Android compatibility and the integrity of the downloaded APK. |
| Obtainium does not open from the badge | Open Add App in Obtainium and paste the official repository URL. |
| Update fails | Check application signing compatibility and version information. |
| ADB reports an unauthorized device | Unlock the device and authorize the debugging connection. |
| ADB does not detect the device | Check USB debugging, the cable and any required USB drivers. |
| APK cannot be opened | Download the APK again from the official release page. |
| Cannot connect to Ghostfolio | Verify the server URL, network connectivity and HTTPS configuration. |
| Authentication fails | Verify the credentials or security token with your Ghostfolio server. |

For unresolved issues, please use the project's [GitHub Issues](https://github.com/piggei/spookyfolio/issues).

Before submitting diagnostic information, remove authentication tokens, private server addresses and sensitive financial data.

## Official project links

- [Source code](https://github.com/piggei/spookyfolio)
- [Downloads and releases](https://github.com/piggei/spookyfolio/releases)
- [Issue tracker](https://github.com/piggei/spookyfolio/issues)
- [Community discussions](https://github.com/piggei/spookyfolio/discussions)
- [License](LICENSE)

Spookyfolio is an independent mobile client and is not an official Ghostfolio application. It is distributed under the GNU Affero General Public License v3.0.
