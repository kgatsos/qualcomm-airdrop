#!/system/bin/sh
# KernelSU / Magisk module installer - Xiaomi SM8750 Native AirDrop (hardened, RAM-only)
SKIPUNZIP=0

MODID="$(grep '^id=' "$MODPATH/module.prop" 2>/dev/null | head -n 1 | cut -d= -f2)"
[ -n "$MODID" ] || MODID="xiaomi15-airdrop"
CFG_DIR="/data/adb/$MODID"

TARGET_DEVICE="dada"
TARGET_MARKETNAME="Xiaomi 15"
TARGET_ROM="OS3.0.307.0.WOCCNXM"
TARGET_KVER="6.6.118-android15-8-gc44b714366cc-abogki519650608-4k"
TARGET_KVER_PREFIX="6.6.118"
STOCK_KO="/vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko"
STOCK_KO_SHA256="592a1169bbfd6103b40e0887a5786748b386b46ac03f929bd861cf3eab73f325"
if [ -f "$MODPATH/device.prop" ]; then
  # shellcheck disable=SC1090
  . "$MODPATH/device.prop"
fi

ui_print "*************************************************"
ui_print " $TARGET_MARKETNAME ($TARGET_DEVICE) - Native AirDrop (AWDL / owly)"
ui_print " Target: $TARGET_ROM / kernel ${TARGET_KVER:-$TARGET_KVER_PREFIX}"
ui_print " RAM-only: zero /vendor or /boot edits"
ui_print "*************************************************"

DEV="$(getprop ro.product.device 2>/dev/null)"
if [ "$DEV" != "$TARGET_DEVICE" ]; then
  abort "! This module is only for $TARGET_MARKETNAME ($TARGET_DEVICE). Detected: '$DEV'"
fi

KVER="$(cut -d' ' -f3 /proc/version 2>/dev/null)"
ui_print "- Kernel: $KVER"
if [ -n "${TARGET_KVER:-}" ]; then
  if [ "$KVER" != "$TARGET_KVER" ]; then
    abort "! Kernel vermagic mismatch: need '$TARGET_KVER' (found '$KVER')"
  fi
else
  case "$KVER" in
    ${TARGET_KVER_PREFIX}*) ;;
    *) abort "! Kernel must be $TARGET_KVER_PREFIX (found '$KVER')" ;;
  esac
fi

if [ ! -f "$STOCK_KO" ]; then
  abort "! Stock Wi-Fi driver not found at $STOCK_KO"
fi
if [ "$(sha256sum "$STOCK_KO" | cut -d' ' -f1)" != "$STOCK_KO_SHA256" ]; then
  abort "! Stock Wi-Fi driver differs from $TARGET_ROM - this build would not match. Aborting."
fi
ui_print "- Stock Wi-Fi driver matches $TARGET_ROM (ABI-verified)"

for f in qca_cld3_peach_v2-awdl.ko bin/owly bin/airdropctl bin/airdropd device.prop SHA256SUMS.txt; do
  [ -f "$MODPATH/$f" ] || abort "! Missing $f in module zip"
done

ui_print "- Verifying module file checksums"
while read -r want file; do
  [ -z "$file" ] && continue
  got="$(sha256sum "$MODPATH/$file" 2>/dev/null | cut -d' ' -f1)"
  [ "$got" = "$want" ] || abort "! Checksum mismatch for $file (corrupt download?)"
done < "$MODPATH/SHA256SUMS.txt"

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/bin/owly" 0 0 0755
set_perm "$MODPATH/bin/airdropctl" 0 0 0755
set_perm "$MODPATH/bin/airdropd" 0 0 0755

TARGET_CTL="/data/adb/modules/$MODID/bin/airdropctl"
LINK_CTL="$TARGET_CTL"
if [ -x "$MODPATH/bin/airdropctl" ]; then
  # Point to the newly staged copy for non-reboot temp-root installs/upgrades;
  # service.sh updates the symlink to /data/adb/modules/$MODID at boot.
  LINK_CTL="$MODPATH/bin/airdropctl"
fi
if [ -d /data/adb/ksu/bin ]; then
  ln -sfn "$LINK_CTL" /data/adb/ksu/bin/airdropctl
  ui_print "- CLI installed: /data/adb/ksu/bin/airdropctl"
elif [ -d /data/adb/ap/bin ]; then
  ln -sfn "$LINK_CTL" /data/adb/ap/bin/airdropctl
  ui_print "- CLI installed: /data/adb/ap/bin/airdropctl"
else
  mkdir -p "$MODPATH/system/bin"
  cat > "$MODPATH/system/bin/airdropctl" <<EOF
#!/system/bin/sh
exec "$TARGET_CTL" "\$@"
EOF
  set_perm_recursive "$MODPATH/system" 0 0 0755 0755
  ui_print "- CLI wrapper installed: /system/bin/airdropctl"
fi

mkdir -p "$CFG_DIR"
chmod 0700 "$CFG_DIR"
# Never carry over auto-load settings from older installs: start safe.
if [ -f "$CFG_DIR/config.env" ]; then
  sed -i -e "s/^AUTO_START=.*/AUTO_START='0'/" -e "s/^LOAD_AT_BOOT=.*/LOAD_AT_BOOT='0'/" "$CFG_DIR/config.env"
fi
rm -f "$CFG_DIR/.load_pending"

rm -f "$CFG_DIR/.apk_installed"
APK_FILE=""
for cand in "$MODPATH"/*.apk; do
  [ -f "$cand" ] && { APK_FILE="$cand"; break; }
done
if [ -n "$APK_FILE" ] && [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
  ui_print "- Installing companion app..."
  out="$(pm install -r "$APK_FILE" 2>&1)"
  case "$out" in
    *Success*)
      ui_print "- Companion app installed/updated"
      touch "$CFG_DIR/.apk_installed"
      ;;
    *UPDATE_INCOMPATIBLE*|*signatures*)
      ui_print "- Old app has a different signature: replacing it"
      pm uninstall com.th0rgal.razrairdrop >/dev/null 2>&1
      if pm install "$APK_FILE" 2>&1 | grep -q Success; then
        ui_print "- Companion app installed"
        touch "$CFG_DIR/.apk_installed"
      else
        ui_print "- Companion app install deferred to next boot"
      fi
      ;;
    *)
      ui_print "- Companion app install deferred to next boot"
      ;;
  esac
fi

ui_print "- Installed. The Wi-Fi driver is NOT swapped at boot by default."
if [ -d "/data/adb/modules/$MODID" ] && [ "$MODPATH" != "/data/adb/modules/$MODID" ]; then
  ui_print "- Note: upgrading an existing install; reboot (or remove old module first if using non-reboot temp root)."
fi
ui_print "- Grant root to the 'AirDrop' app in KernelSU when asked."
ui_print "- Terminal CLI (as root): su -c 'airdropctl status' (or 'airdropctl help')"
