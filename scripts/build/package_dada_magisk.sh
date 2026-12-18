#!/usr/bin/env bash
# Assemble a flashable RAM-only Magisk / KernelSU / APatch module zip for Xiaomi SM8750 (dada or xuanyuan).
set -euo pipefail

REPO_ROOT="${REPO_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
MOD_SRC="$REPO_ROOT/magisk-module"
BUILD_OUT="${BUILD_OUT:-$REPO_ROOT/dist}"
TARGET_DEVICE="${TARGET_DEVICE:-dada}"

case "$TARGET_DEVICE" in
  dada)
    MOD_ID="xiaomi15-airdrop"
    TARGET_DEVICE_PROP="dada"
    MARKET_NAME="Xiaomi 15"
    TARGET_ROM="OS3.0.307.0.WOCCNXM"
    TARGET_KVER="6.6.118-android15-8-gc44b714366cc-abogki519650608-4k"
    TARGET_KVER_PREFIX="6.6.118"
    STOCK_KO="/vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko"
    STOCK_KO_SHA256="592a1169bbfd6103b40e0887a5786748b386b46ac03f929bd861cf3eab73f325"
    DEFAULT_KO="$BUILD_OUT/qca_cld3_peach_v2-awdl.ko"
    DEFAULT_APK="$BUILD_OUT/xiaomi15-airdrop.apk"
    DEFAULT_ZIP="$BUILD_OUT/xiaomi15-dada-airdrop-OS3.0.307.0-k6.6.118-magisk.zip"
    MOD_VERSION="1.9.3-OS3.0.307.0-k6.6.118"
    ;;
  xuanyuan)
    MOD_ID="xiaomi15u-airdrop"
    TARGET_DEVICE_PROP="xuanyuan"
    MARKET_NAME="Xiaomi 15 Ultra"
    TARGET_ROM="OS3.0.304.0.WOAEUXM"
    TARGET_KVER="6.6.118-android15-8-ge56cf6b09cca-ab15511674-4k"
    TARGET_KVER_PREFIX="6.6.118"
    STOCK_KO="/vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko"
    STOCK_KO_SHA256="5445fa662377377327d2f89efdbc53904ef814c45e6025fe1d4d5d7d2139f6cb"
    DEFAULT_KO="$BUILD_OUT/qca_cld3_peach_v2-awdl.ko"
    DEFAULT_APK="$BUILD_OUT/xiaomi15u-airdrop.apk"
    DEFAULT_ZIP="$BUILD_OUT/xiaomi15u-xuanyuan-airdrop-OS3.0.304.0-k6.6.118-magisk.zip"
    MOD_VERSION="1.9.3-OS3.0.304.0-k6.6.118"
    ;;
  xuanyuan-os4)
    MOD_ID="xiaomi15u-airdrop"
    TARGET_DEVICE_PROP="xuanyuan"
    MARKET_NAME="Xiaomi 15 Ultra"
    TARGET_ROM="OS4.0.8.0.XOAEUXM"
    TARGET_KVER="6.6.118-android15-8-g0908354dac1b-ab16143355-4k"
    TARGET_KVER_PREFIX="6.6.118"
    STOCK_KO="/vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko"
    STOCK_KO_SHA256="d0772e452a880c22586c26684b9e14cda44f4b2acf2c35990bef06d4da252105"
    DEFAULT_KO="$BUILD_OUT/qca_cld3_peach_v2-awdl-os4.ko"
    DEFAULT_APK="$BUILD_OUT/xiaomi15u-airdrop.apk"
    DEFAULT_ZIP="$BUILD_OUT/xiaomi15u-xuanyuan-airdrop-OS4.0.8.0-k6.6.118-magisk.zip"
    MOD_VERSION="1.9.3-OS4.0.8.0-k6.6.118"
    ;;
  *)
    echo "ERROR: Unsupported TARGET_DEVICE '$TARGET_DEVICE' (expected dada, xuanyuan, or xuanyuan-os4)" >&2
    exit 1
    ;;
esac

KO_PATH="${KO_PATH:-$DEFAULT_KO}"
OWLY_PATH="${OWLY_PATH:-$BUILD_OUT/owly-aarch64-musl}"
APK_PATH="${APK_PATH:-$DEFAULT_APK}"
if [[ ! -f "$APK_PATH" && -f "$BUILD_OUT/xiaomi15-airdrop.apk" ]]; then
  APK_PATH="$BUILD_OUT/xiaomi15-airdrop.apk"
fi
APK_BASENAME="$(basename "$APK_PATH")"
OUT_ZIP="${OUT_ZIP:-$DEFAULT_ZIP}"

for req in "$KO_PATH" "$OWLY_PATH" "$APK_PATH"; do
  if [[ ! -f "$req" ]]; then
    echo "ERROR: Missing required artifact: $req" >&2
    exit 1
  fi
done

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/${MOD_ID}-magisk.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

cp -a "$MOD_SRC/." "$STAGE_DIR/"
mkdir -p "$STAGE_DIR/bin"
cp "$KO_PATH" "$STAGE_DIR/qca_cld3_peach_v2-awdl.ko"
cp "$OWLY_PATH" "$STAGE_DIR/bin/owly"
cp "$APK_PATH" "$STAGE_DIR/$APK_BASENAME"

cat > "$STAGE_DIR/module.prop" <<EOF
id=$MOD_ID
name=$MARKET_NAME ($TARGET_DEVICE_PROP) - Native AirDrop (AWDL / owly) [hardened]
version=$MOD_VERSION
versionCode=193
author=Th0rgal ($MARKET_NAME port, hardened)
description=RAM-only concurrent AWDL driver + owly AirDrop daemon for $MARKET_NAME ($TARGET_ROM, kernel $TARGET_KVER_PREFIX). Root-only control, preflight checks, auto-rollback to stock Wi-Fi, boot-loop guard. Driver is not swapped at boot unless enabled. Zero /vendor or /boot edits.
EOF

cat > "$STAGE_DIR/device.prop" <<EOF
TARGET_DEVICE=$TARGET_DEVICE_PROP
TARGET_MARKETNAME="$MARKET_NAME"
TARGET_ROM=$TARGET_ROM
TARGET_KVER=$TARGET_KVER
TARGET_KVER_PREFIX=$TARGET_KVER_PREFIX
STOCK_KO=$STOCK_KO
STOCK_KO_SHA256=$STOCK_KO_SHA256
EOF

# Guarantee LF line endings for all shell scripts and metadata files
for tf in \
  "$STAGE_DIR/META-INF/com/google/android/update-binary" \
  "$STAGE_DIR/META-INF/com/google/android/updater-script" \
  "$STAGE_DIR/customize.sh" \
  "$STAGE_DIR/service.sh" \
  "$STAGE_DIR/uninstall.sh" \
  "$STAGE_DIR/module.prop" \
  "$STAGE_DIR/device.prop" \
  "$STAGE_DIR/sepolicy.rule" \
  "$STAGE_DIR/bin/airdropctl" \
  "$STAGE_DIR/bin/airdropd"; do
  sed -i 's/\r$//' "$tf"
done

chmod 0755 \
  "$STAGE_DIR/META-INF/com/google/android/update-binary" \
  "$STAGE_DIR/customize.sh" \
  "$STAGE_DIR/service.sh" \
  "$STAGE_DIR/uninstall.sh" \
  "$STAGE_DIR/bin/owly" \
  "$STAGE_DIR/bin/airdropctl" \
  "$STAGE_DIR/bin/airdropd"
chmod 0644 \
  "$STAGE_DIR/META-INF/com/google/android/updater-script" \
  "$STAGE_DIR/module.prop" \
  "$STAGE_DIR/device.prop" \
  "$STAGE_DIR/sepolicy.rule" \
  "$STAGE_DIR/qca_cld3_peach_v2-awdl.ko" \
  "$STAGE_DIR/$APK_BASENAME"

(
  cd "$STAGE_DIR"
  sha256sum qca_cld3_peach_v2-awdl.ko bin/owly bin/airdropctl bin/airdropd "$APK_BASENAME" service.sh uninstall.sh customize.sh sepolicy.rule module.prop device.prop > SHA256SUMS.txt
)
chmod 0644 "$STAGE_DIR/SHA256SUMS.txt"

mkdir -p "$(dirname "$OUT_ZIP")"
rm -f "$OUT_ZIP"

python3 - "$STAGE_DIR" "$OUT_ZIP" <<'PY'
import os
import stat
import sys
import zipfile

stage_dir, out_zip = sys.argv[1], sys.argv[2]

entries = []
for root, dirs, files in os.walk(stage_dir):
    dirs.sort()
    files.sort()
    for name in files:
        full = os.path.join(root, name)
        rel = os.path.relpath(full, stage_dir).replace(os.sep, "/")
        entries.append((full, rel))

with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
    for full, rel in entries:
        st = os.stat(full)
        mode = stat.S_IMODE(st.st_mode)
        zi = zipfile.ZipInfo(rel, date_time=(2026, 12, 4, 0, 0, 0))
        zi.create_system = 3  # Unix
        zi.external_attr = (stat.S_IFREG | mode) << 16
        zi.compress_type = zipfile.ZIP_DEFLATED
        with open(full, "rb") as fh:
            zf.writestr(zi, fh.read())

print(f"Packaged {len(entries)} files -> {out_zip}")
PY

sha256sum "$OUT_ZIP"
ls -lh "$OUT_ZIP"
