#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 5 ]; then
  echo "Usage: $0 APK VERSION BUILD_NUMBER COMMIT_SHA EXPECTED_CERT_SHA256" >&2
  exit 2
fi

APK="$1"
VERSION="$2"
BUILD_NUMBER="$3"
COMMIT_SHA="$4"
EXPECTED_CERT="${5,,}"

ANDROID_HOME="${ANDROID_HOME:?ANDROID_HOME is required}"
BUILD_TOOLS="${ANDROID_HOME}/build-tools/36.0.0"
APKSIGNER="${BUILD_TOOLS}/apksigner"
AAPT="${BUILD_TOOLS}/aapt"

PACKAGE_ID="io.github.piggei.spookyfolio"
DIST_DIR="dist"

for tool in "$APKSIGNER" "$AAPT"; do
  test -x "$tool" || {
    echo "Missing required tool: $tool" >&2
    exit 1
  }
done

for tool in unzip sha256sum sed awk grep; do
  command -v "$tool" >/dev/null || {
    echo "Missing required command: $tool" >&2
    exit 1
  }
done

test -s "$APK" || {
  echo "APK missing or empty: $APK" >&2
  exit 1
}

mkdir -p "$DIST_DIR"

echo "=== APK SIGNATURE ==="
"$APKSIGNER" verify --verbose --print-certs "$APK"

ACTUAL_CERT=$(
  "$APKSIGNER" verify --print-certs "$APK" |
    sed -n 's/^Signer #1 certificate SHA-256 digest: //p'
)

test "${ACTUAL_CERT,,}" = "$EXPECTED_CERT" || {
  echo "Signing certificate mismatch" >&2
  exit 1
}

echo "OK: expected signing certificate"

echo
echo "=== PACKAGE METADATA ==="

BADGING=$("$AAPT" dump badging "$APK")

PACKAGE_LINE=$(printf '%s\n' "$BADGING" | grep '^package: ')
SDK_LINE=$(printf '%s\n' "$BADGING" | grep "^sdkVersion:")
TARGET_LINE=$(printf '%s\n' "$BADGING" | grep "^targetSdkVersion:")

echo "$PACKAGE_LINE"
echo "$SDK_LINE"
echo "$TARGET_LINE"

grep -Fq "name='$PACKAGE_ID'" <<< "$PACKAGE_LINE"
grep -Fq "versionName='$VERSION'" <<< "$PACKAGE_LINE"
grep -Fq "versionCode='$BUILD_NUMBER'" <<< "$PACKAGE_LINE"

echo
echo "=== NATIVE RUNTIMES ==="

APK_ENTRIES=$(mktemp)
trap 'rm -f "$APK_ENTRIES"' EXIT

unzip -Z1 "$APK" > "$APK_ENTRIES"

for ABI in armeabi-v7a arm64-v8a x86_64; do
  for LIB in libapp.so libflutter.so; do
    if ! grep -Fxq "lib/$ABI/$LIB" "$APK_ENTRIES"; then
      echo "Missing lib/$ABI/$LIB" >&2
      exit 1
    fi
    echo "OK: $ABI/$LIB"
  done
done

echo
echo "=== ARTIFACTS ==="

APK_NAME="spookyfolio-${VERSION}-${BUILD_NUMBER}-android-universal.apk"
cp "$APK" "$DIST_DIR/$APK_NAME"

(
  cd "$DIST_DIR"
  sha256sum "$APK_NAME" > "${APK_NAME}.sha256"
)

APK_SHA=$(sha256sum "$DIST_DIR/$APK_NAME" | awk '{print $1}')

cat > "$DIST_DIR/release-manifest.txt" <<EOF
applicationId=$PACKAGE_ID
version=$VERSION
versionCode=$BUILD_NUMBER
commit=$COMMIT_SHA
certificateSha256=$EXPECTED_CERT
apk=$APK_NAME
apkSha256=$APK_SHA
architectures=armeabi-v7a,arm64-v8a,x86_64
EOF

cat > "$DIST_DIR/release-notes.md" <<EOF
## Spookyfolio $VERSION

Android universal APK.

- Application ID: $PACKAGE_ID
- Version code: $BUILD_NUMBER
- Architectures: ARM32, ARM64, x86_64
- Minimum Android SDK: 24
- Commit: $COMMIT_SHA
- Signing certificate SHA-256: $EXPECTED_CERT

See the attached release manifest and SHA-256 checksum.
EOF

# Package the reviewed version-specific release notes with the signed artifact.
# Retain the generated technical metadata for artifact identification.
VERSION_NOTES="docs/releases/$VERSION.md"
if [ -f "$VERSION_NOTES" ]; then
  cat "$VERSION_NOTES" > "$DIST_DIR/release-notes-reviewed.md"
  printf '\n---\n\n' >> "$DIST_DIR/release-notes-reviewed.md"
  cat "$DIST_DIR/release-notes.md" >> "$DIST_DIR/release-notes-reviewed.md"
  mv "$DIST_DIR/release-notes-reviewed.md" "$DIST_DIR/release-notes.md"
fi

echo
echo "=== VERIFIED RELEASE ARTIFACT ==="
cat "$DIST_DIR/release-manifest.txt"
