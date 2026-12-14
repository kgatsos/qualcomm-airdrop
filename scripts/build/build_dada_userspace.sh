#!/usr/bin/env bash
# Build static ARM64 owly binary + Xiaomi companion APK inside WSL2 ext4.
set -euo pipefail

REPO_ROOT="${REPO_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
TARGET_DEVICE="${TARGET_DEVICE:-dada}"
if [[ "$TARGET_DEVICE" == "xuanyuan" ]]; then
  WORK_DIR="${WORK_DIR:-/root/xuanyuan-airdrop-build/work}"
  APK_NAME="${APK_NAME:-xiaomi15u-airdrop.apk}"
else
  WORK_DIR="${WORK_DIR:-/root/dada-airdrop-build/work}"
  APK_NAME="${APK_NAME:-xiaomi15-airdrop.apk}"
fi
OUT_DIR="${OUT_DIR:-$WORK_DIR/out}"
DIST_DIR="${DIST_DIR:-$REPO_ROOT/dist}"

mkdir -p "$WORK_DIR" "$OUT_DIR" "$DIST_DIR"

echo "=== [1/2] Building static ARM64 owly (0003..0008) ==="
REPO_ROOT="$REPO_ROOT" \
WORK_DIR="$WORK_DIR" \
OUT_DIR="$OUT_DIR" \
CLANG_BIN="$WORK_DIR/toolchains/clang-r510928/bin/clang" \
AR_BIN="$WORK_DIR/toolchains/clang-r510928/bin/llvm-ar" \
  bash <(sed 's/\r$//' "$REPO_ROOT/scripts/build/build_owly.sh")

file "$OUT_DIR/owly-aarch64-musl"
cp -f "$OUT_DIR/owly-aarch64-musl" "$DIST_DIR/owly-aarch64-musl"

echo "=== [2/2] Setting up Android SDK 35 + Gradle 8.10.2 & building APK ==="
T_DIR="$WORK_DIR/toolchains"
SDK_DIR="$T_DIR/android-sdk"
GRADLE_DIR="$T_DIR/gradle-8.10.2"
mkdir -p "$SDK_DIR/cmdline-tools"

if [[ ! -x "$SDK_DIR/cmdline-tools/latest/bin/sdkmanager" ]]; then
  curl -fSL "https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip" -o /tmp/cmdtools.zip
  rm -rf /tmp/cmdtmp "$SDK_DIR/cmdline-tools/latest"
  unzip -q /tmp/cmdtools.zip -d /tmp/cmdtmp
  mv /tmp/cmdtmp/cmdline-tools "$SDK_DIR/cmdline-tools/latest"
  rm -rf /tmp/cmdtools.zip /tmp/cmdtmp
fi

if [[ ! -d "$SDK_DIR/platforms/android-35" || ! -d "$SDK_DIR/build-tools/35.0.0" ]]; then
  yes | "$SDK_DIR/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$SDK_DIR" --licenses >/dev/null || true
  "$SDK_DIR/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$SDK_DIR" "platforms;android-35" "build-tools;35.0.0"
fi

if [[ ! -x "$GRADLE_DIR/bin/gradle" ]]; then
  curl -fSL "https://services.gradle.org/distributions/gradle-8.10.2-bin.zip" -o /tmp/gradle.zip
  unzip -q -o /tmp/gradle.zip -d "$T_DIR"
  rm -f /tmp/gradle.zip
fi

APP_WORK="$WORK_DIR/android-app"
rm -rf "$APP_WORK"
cp -a "$REPO_ROOT/android-app" "$APP_WORK"
printf 'sdk.dir=%s\n' "$SDK_DIR" > "$APP_WORK/local.properties"

export ANDROID_HOME="$SDK_DIR"
export ANDROID_SDK_ROOT="$SDK_DIR"
export JAVA_HOME="$(dirname "$(dirname "$(readlink -f "$(command -v javac)")")")"

cd "$APP_WORK"
"$GRADLE_DIR/bin/gradle" --no-daemon assembleRelease

APK_SRC="$APP_WORK/app/build/outputs/apk/release/app-release.apk"
cp -f "$APK_SRC" "$DIST_DIR/$APK_NAME"
"$SDK_DIR/build-tools/35.0.0/apksigner" verify --verbose "$DIST_DIR/$APK_NAME"
ls -lh "$DIST_DIR/owly-aarch64-musl" "$DIST_DIR/$APK_NAME"
