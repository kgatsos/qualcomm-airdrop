#!/system/bin/sh
# READ-ONLY device info collector for Xiaomi 15 Ultra AWDL porting (Gate 0).
# It only READS from the device and writes into /sdcard/x15u_collect/.
# Nothing in /boot, /vendor, or /vendor_dlkm is modified.
#
# Usage (from PC, phone connected with USB debugging):
#   adb push scripts/collect_x15u_device_info.sh /data/local/tmp/
#   adb shell su -c "sh /data/local/tmp/collect_x15u_device_info.sh"
#   adb pull /sdcard/x15u_collect.tar.gz

OUT=/sdcard/x15u_collect
rm -rf "$OUT" /sdcard/x15u_collect.tar.gz
mkdir -p "$OUT/modules" "$OUT/wifi_cfg" "$OUT/partitions"

echo "[1/6] Build / kernel identity"
{
  echo "== uname -a";            uname -a
  echo "== /proc/version";       cat /proc/version
  echo "== getenforce";          getenforce
  for p in ro.product.device ro.product.vendor.device ro.product.model ro.product.marketname \
           ro.build.display.id ro.build.fingerprint ro.vendor.build.fingerprint \
           ro.build.version.incremental ro.build.version.release ro.build.version.sdk \
           ro.build.version.security_patch ro.vendor.build.security_patch \
           ro.board.platform ro.soc.model \
           ro.boot.slot_suffix ro.boot.hwc ro.boot.hwversion ro.miui.region \
           ro.miui.ui.version.name ro.boot.verifiedbootstate ro.boot.flash.locked; do
    echo "$p=$(getprop "$p")"
  done
  echo "== root manager"
  ksud -V 2>/dev/null; ksud debug version 2>/dev/null
  ls -la /data/adb/ 2>/dev/null
  ls -la /data/adb/modules/ 2>/dev/null
  magisk -V 2>/dev/null && echo "(magisk present)"
} > "$OUT/info.txt" 2>&1

echo "[2/6] Kernel config + loaded modules + Wi-Fi recon"
cat /proc/config.gz > "$OUT/config.gz" 2>/dev/null || true
cat /proc/modules   > "$OUT/proc_modules.txt" 2>/dev/null || true

WIFI_MOD=$(awk '/^qca_cld3/{print $1; exit}' /proc/modules 2>/dev/null)
WIFI_KO=""
if [ -n "$WIFI_MOD" ]; then
  WIFI_KO=$(find /vendor_dlkm /vendor /system_dlkm /odm -name "${WIFI_MOD}.ko" 2>/dev/null | head -n 1)
fi
if [ -z "$WIFI_KO" ]; then
  WIFI_KO=$(find /vendor_dlkm /vendor /system_dlkm /odm -name 'qca_cld3*.ko' 2>/dev/null | head -n 1)
  [ -n "$WIFI_KO" ] && [ -z "$WIFI_MOD" ] && WIFI_MOD=$(basename "$WIFI_KO" .ko)
fi

{
  echo "WIFI_KO=$WIFI_KO"
  echo "WIFI_MOD=$WIFI_MOD"
  if [ -n "$WIFI_KO" ] && [ -f "$WIFI_KO" ]; then
    ls -la "$WIFI_KO"
    sha256sum "$WIFI_KO"
    modinfo "$WIFI_KO" 2>&1 || true
  fi
  echo "== /proc/modules (wlan/cnss/cfg/mac)"
  grep -iE 'qca|wlan|cnss|cfg80211|mac80211|wifi|hwid' /proc/modules 2>/dev/null || true
  echo "== ip -br link"
  ip -br link 2>&1 || true
  echo "== ip -br addr"
  ip -br addr 2>&1 || true
  echo "== iw dev"
  iw dev 2>&1 || true
  echo "== iw list (first 140 lines)"
  iw list 2>&1 | head -n 140 || true
  echo "== tools"
  which iw tcpdump python3 modinfo 2>&1 || true
} > "$OUT/wifi_recon.txt" 2>&1

if [ -n "$WIFI_MOD" ]; then
  ls -la "/sys/module/$WIFI_MOD/" "/sys/module/$WIFI_MOD/parameters/" > "$OUT/qca_sysfs.txt" 2>&1
  cat "/sys/module/$WIFI_MOD/taint" > "$OUT/qca_taint.txt" 2>&1 || true
fi

dmesg 2>/dev/null | grep -iE 'wlan|cnss|qca_cld|hdd|peach|kiwi|wcn|icnss|module|fw version|firmware|wmi_service|NAN|NDI|PASSTHRU' | tail -n 2000 > "$OUT/dmesg_wlan.txt"
cat /proc/cmdline | tr ' ' '\n' | grep -iE 'androidboot\.(hwc|hwversion|hwlevel|product|cpuid|wifi|baseband)|module' > "$OUT/cmdline_filtered.txt" 2>/dev/null || true

echo "[3/6] Wi-Fi driver and its dependency modules (.ko)"
for d in /vendor_dlkm/lib/modules /vendor/lib/modules /system_dlkm/lib/modules /odm/lib/modules; do
  [ -d "$d" ] || continue
  tag=$(echo "$d" | tr '/' '_')
  ls -la "$d" > "$OUT/modules/ls${tag}.txt" 2>&1
  for f in modules.dep modules.load modules.alias modules.softdep modules.blocklist modules.options; do
    [ -f "$d/$f" ] && cp "$d/$f" "$OUT/modules/${f}${tag}"
  done
done

# Collect qca_cld3*.ko and all modules it depends on (plus common WLAN/kernel deps)
DEP_MODS=""
if [ -n "$WIFI_KO" ] && [ -f "$WIFI_KO" ]; then
  DEP_RAW=$(modinfo -F depends "$WIFI_KO" 2>/dev/null | tr ',' ' ')
  DEP_MODS="$WIFI_MOD $DEP_RAW"
fi
EXTRA_MODS="cfg80211 mac80211 cnss2 cnss_utils cnss_nl cnss_prealloc cnss_plat_ipc_qmi_svc hwid qmi_helpers rproc_qcom_common qcom_iommu_util ipam sched-walt sched_walt qcom_va_minidump wlan_firmware_service qcom_ramdump"
ALL_MODS="$DEP_MODS $EXTRA_MODS"

for d in /vendor_dlkm/lib/modules /vendor/lib/modules /system_dlkm/lib/modules /odm/lib/modules; do
  [ -d "$d" ] || continue
  tag=$(echo "$d" | tr '/' '_')
  for f in $(find "$d" -name 'qca_cld3*.ko' 2>/dev/null); do
    bn=$(basename "$f" .ko)
    cp "$f" "$OUT/modules/${bn}${tag}.ko"
  done
  for n in $ALL_MODS; do
    for f in $(find "$d" -name "${n}.ko" -o -name "$(echo "$n" | tr '-' '_').ko" -o -name "$(echo "$n" | tr '_' '-').ko" 2>/dev/null); do
      bn=$(basename "$f" .ko)
      cp "$f" "$OUT/modules/${bn}${tag}.ko"
    done
  done
done

echo "[4/6] Wi-Fi config files (ini / firmware list)"
for d in /vendor/etc/wifi /odm/etc/wifi /vendor/firmware/wlan /vendor/firmware_mnt/image; do
  [ -d "$d" ] || continue
  tag=$(echo "$d" | tr '/' '_')
  ls -laR "$d" > "$OUT/wifi_cfg/ls${tag}.txt" 2>&1
done
for f in $(find /vendor/etc/wifi /odm/etc/wifi -name 'WCNSS_qcom_cfg.ini' 2>/dev/null); do
  cp "$f" "$OUT/wifi_cfg/$(echo "$f" | tr '/' '_')"
done

echo "[5/6] Read-only copy of the running boot / init_boot / vendor_boot images"
SLOT=$(getprop ro.boot.slot_suffix)
for part in boot init_boot vendor_boot; do
  src=/dev/block/by-name/${part}${SLOT}
  [ -e "$src" ] || src=/dev/block/bootdevice/by-name/${part}${SLOT}
  if [ -e "$src" ]; then
    dd if="$src" of="$OUT/partitions/${part}${SLOT}.img" bs=4194304 2>/dev/null || true
  fi
done

echo "[6/6] Hashing + packing"
( cd "$OUT" && find . -type f ! -name SHA256SUMS.txt -exec sha256sum {} \; > SHA256SUMS.txt )
( cd /sdcard && tar -czf x15u_collect.tar.gz x15u_collect )
ls -la /sdcard/x15u_collect.tar.gz
echo "Done. Pull it with:  adb pull /sdcard/x15u_collect.tar.gz"
