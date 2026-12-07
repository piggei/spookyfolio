#!/usr/bin/env bash
# Allocate one versionCode per attempted APK build. Never publish here.
set -euo pipefail
fail() { echo "STOP: $*" >&2; exit 1; }
[[ $# == 1 && ( $1 == debug || $1 == release ) ]] || fail "Usage: $0 debug|release"
mode=$1
cd "$(dirname "${BASH_SOURCE[0]}")/.."
root=$PWD
case "$(git remote get-url origin)" in
  https://github.com/piggei/spookyfolio.git|https://github.com/piggei/spookyfolio|git@github.com:piggei/spookyfolio.git|ssh://git@github.com/piggei/spookyfolio.git) ;;
  *) fail "Unexpected origin repository" ;;
esac
for cmd in git python3 flutter sha256sum flock; do
  command -v "$cmd" >/dev/null || fail "Missing command: $cmd"
done
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
[[ -n $sdk ]] || fail 'Android SDK not configured'
export ANDROID_HOME=$sdk
tools="$sdk/build-tools/36.0.0"
[[ -x $tools/aapt && -x $tools/apksigner ]] || fail 'Android build-tools 36.0.0 missing'
[[ -f $sdk/ndk/28.2.13676358/source.properties ]] || fail 'Required NDK missing'
version=$(python3 - <<'PY'
import re
from pathlib import Path
matches = re.findall(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+[0-9]+)?\s*$', Path('pubspec.yaml').read_text(), re.M)
if len(matches) != 1:
    raise SystemExit('Cannot resolve application version')
print(matches[0])
PY
)
if [[ $mode == release ]]; then
  for name in SPOOKYFOLIO_KEYSTORE_PATH SPOOKYFOLIO_KEYSTORE_PASSWORD SPOOKYFOLIO_KEY_ALIAS; do
    [[ -n ${!name:-} ]] || fail "Missing signing configuration: $name"
  done
  [[ -f $SPOOKYFOLIO_KEYSTORE_PATH ]] || fail 'Keystore not found'
fi
# Protect Flutter output paths against overlapping builds in this worktree.
mkdir -p .dart_tool
exec 9>.dart_tool/spookyfolio-android-build.lock
flock -n 9 || fail 'Another controlled build is running in this worktree'
# Explicit system properties override the project's 8 GiB Gradle heap.
# User may select a higher limit on a larger machine.
heap=${SPOOKYFOLIO_GRADLE_HEAP_MB:-1536}
[[ $heap =~ ^[1-9][0-9]{2,4}$ ]] || fail 'Invalid Gradle heap limit (MiB)'
export GRADLE_OPTS="${GRADLE_OPTS:-} -Dorg.gradle.jvmargs=-Xmx${heap}m -Dorg.gradle.workers.max=1 -Dorg.gradle.parallel=false -Dorg.gradle.daemon=false -Dorg.gradle.project.kotlin.compiler.execution.strategy=in-process"
flutter pub get --enforce-lockfile
flutter gen-l10n
commit=$(git rev-parse HEAD)
number=$(python3 scripts/reserve-android-build.py)
[[ $number =~ ^[1-9][0-9]{0,9}$ ]] || fail 'Invalid reserved build number'
((number > 39 && number <= 2100000000)) || fail 'Reserved number outside allowed range'
echo "Building Spookyfolio $version+$number ($mode)"
flutter build apk "--$mode" --no-pub \
  --target-platform android-arm,android-arm64,android-x64 \
  --build-name="$version" --build-number="$number"
apk="$root/build/app/outputs/flutter-apk/app-$mode.apk"
[[ -s $apk ]] || fail 'Expected APK missing'
package=io.github.piggei.spookyfolio
[[ $mode != debug ]] || package+=.debug
badging=$("$tools/aapt" dump badging "$apk")
line=$(grep '^package: ' <<< "$badging")
for field in "name='$package'" "versionName='$version'" "versionCode='$number'"; do
  grep -Fq "$field" <<< "$line" || fail "APK metadata mismatch: $field"
done
mkdir -p "$root/dist"
out="$root/dist/$version-$number-$mode"
[[ ! -e $out ]] || fail "Output already exists: $out"
stage=$(mktemp -d "$root/dist/.build-$number.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
if [[ $mode == release ]]; then
  # Reuse the production verification script in an isolated output directory.
  ln -s "$root/docs" "$stage/docs"
  (cd "$stage"; bash "$root/scripts/verify-android-release.sh" "$apk" "$version" "$number" "$commit" 4123c8817e23238caf8cda29d0477cdee68f27c86cedffa9910df503313b16c9)
  # Local builds may include uncommitted changes. Never use as CI qualification.
  printf 'qualification=local-only\n' > "$stage/dist/local-build.txt"
  mv "$stage/dist" "$out"
else
  "$tools/apksigner" verify "$apk"
  name="spookyfolio-$version-$number-android-debug.apk"
  cp "$apk" "$stage/$name"
  (cd "$stage"; sha256sum "$name" > "$name.sha256")
  printf 'applicationId=%s\nversion=%s\nversionCode=%s\ncommit=%s\nmode=debug\nqualification=local-only\n' "$package" "$version" "$number" "$commit" > "$stage/build-manifest.txt"
  mkdir "$out"
  mv "$stage/"* "$out/"
fi
echo "APK output: $out"
