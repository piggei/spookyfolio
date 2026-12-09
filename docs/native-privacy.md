# Native privacy

## Android backups

Spookyfolio opts out of Android Auto Backup. The manifest also references explicit
legacy and modern rules excluding all supported application storage domains from
cloud backups and Android device-to-device migration. This avoids restoring
encrypted credentials without their device-bound Keystore keys, or restoring
only one of the logout guards. Android manufacturers can implement transfer
differently; physical backup/restore and migration testing remains necessary.
No iOS cross-platform transfer is configured.

The policy covers all local application state, including preferences. Updating
an installed app normally retains its local state; reinstalling or moving to a
new device should require signing in again and may reset local preferences.
Portfolio records remain on the Ghostfolio server. The change does not erase
existing backup datasets or revoke previously issued credentials.

## iOS local network

The app explains its local network access in the system permission dialog using
the device's preferred supported language (English fallback). The permission
can be changed in iOS Settings. No new ATS exceptions, multicast entitlement,
or Bonjour discovery have been added.

## Credential screens

Android requests FLAG_SECURE only while the login/registration flow is mounted.
Ordinary portfolio screens retain their normal screenshot behavior. On iOS an
opaque native cover hides the credential screen when its scene becomes inactive
and is removed on activation. Foreground screenshots on iOS are not prevented.
On both platforms revealed login and registration tokens are hidden on loss of
focus; the registration token can still be revealed and copied intentionally.
The token storage format and registration acknowledgement contract are unchanged.

These protections reduce accidental exposure; they do not stop all possible
capture methods, compromised devices, or deliberate copying. A PIN, biometric
lock, clipboard restrictions, and other device-wide privacy policies are not
part of this change.

## Qualification

The source configuration is checked by Python and the iOS native CI compiles
unsigned simulator and device applications and verifies the packaged purpose
strings. The Android merged manifest and signed diagnostic APK must be verified
locally. Physical Android screenshot, upgrade and migration checks, and iOS
local-network consent/denial/recovery and task-switcher checks are separate
qualification gates. No production signing or publication is required.
