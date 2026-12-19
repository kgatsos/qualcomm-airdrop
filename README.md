# qualcomm-airdrop (Xiaomi 15 Ultra `xuanyuan` Port)

**Native Apple AirDrop (AWDL) on rooted Qualcomm Android phones — stock Wi-Fi firmware, zero `/boot` or `/vendor` modifications, SELinux Enforcing, regular Wi-Fi stays connected.**

This fork extends [`DarkXonline/qualcomm-airdrop`](https://github.com/DarkXonline/qualcomm-airdrop) (based on [`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop)) for the **Xiaomi 15 Ultra (`xuanyuan`)** on **HyperOS 3 & HyperOS 4** (`OS3.0.304.0.WOAEUXM` / `OS4.0.8.0.XOAEUXM`, kernel `6.6.118`), adding **Fast Mode**, **ACK bypass & zero-spool DVZip `STORED` streaming (`v1.9.4`–`v1.9.5`)**, **opt-in Turbo Radio (VHT MCS8 2×2 / 7935 B A-MSDU) & 40/80 MHz 5 GHz width**, **live `MB/s` + ETA speed readout**, **10-min auto-off toggle**, **HyperOS Super Island**, **bidirectional Apple Live Photo ↔ Xiaomi Motion Photo conversion (with audio)**, **Transfer History**, and **temp-root-safe** KernelSU/Magisk packaging.

---

## Supported Devices

| Device | SoC / Wi-Fi Chip | OS / Kernel | Status | Notes |
|---|---|---|---|---|
| **Xiaomi 15 Ultra** (`xuanyuan`, `25010PN30G`) | SM8750 / WCN7851 (`peach_v2`, `5.2.1.119O`) | HyperOS 4 (`OS4.0.8.0.XOAEUXM`, Android 17) & HyperOS 3 (`OS3.0.304.0.WOAEUXM`, Android 16), kernel `6.6.118` | ✅ Working (Gate 0–2, Fast Mode & Apple transfers verified) | Separate ABI-matched `.ko` zips for OS4 and OS3; shared `v1.9.5` APK & scripts |
| **Xiaomi 15** (`dada`) | SM8750 / WCN7851 (`peach_v2`, `5.2.1.119O`) | HyperOS 3 (`xiaomi.eu OS3.0.307.0.WOCCNXM`, `6.6.118`) | ✅ Working | Supported by [`DarkXonline/qualcomm-airdrop`](https://github.com/DarkXonline/qualcomm-airdrop) |
| **Motorola Razr 60 Ultra** (`leap_geuw`) | SM8750 / WCN7851 (`peach_v2`, `5.2.1.114E`) | Android 15 (`6.6.46`) | ✅ Working | Upstream [`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop) |
| *Your Qualcomm phone* | *WCN6855 / WCN7850 / WCN7851 (`qcacld-3.0`)* | *Android 13–17* | 🧪 Untested | Run Gate 0 below & adapt patches |

---

## Xiaomi 15 Ultra (`xuanyuan`) Highlights

- **ABI-matched RAM-only kernel swaps (`qca_cld3_peach_v2-awdl.ko`):** Built against `xuanyuan`'s `6.6.118` GKI ABIs (`clang r510928`, `5.2.1.119O` WLAN driver, identical 584-symbol CRCs across OS3 and OS4 — `0` mismatches, `0` unknown symbols):
  - `OS4.0.8.0.XOAEUXM` (`6.6.118-android15-8-g0908354dac1b-ab16143355-4k`, stock `.ko` `d0772e45...`, [`docs/abi-receipts/xuanyuan-os4/`](docs/abi-receipts/xuanyuan-os4/))
  - `OS3.0.304.0.WOAEUXM` (`6.6.118-android15-8-ge56cf6b09cca-ab15511674-4k`, stock `.ko` `5445fa66...`, [`docs/abi-receipts/xuanyuan/`](docs/abi-receipts/xuanyuan/))
- **Improved discovery reliability (`v1.9.3`):**
  - Runs `owly standalone --presence fixed` (advertises our channel in all 16 slots, sends mDNS/multicast in any slot instead of only slots 0 and 10, and matches Apple's `MetricFirst` election) with `--reannounce 2` (2 s unsolicited mDNS bursts).
  - Hardened Apple Continuity BLE wake advertising (`LOW_LATENCY` + `HIGH` TX power in both Share Sheet and Discoverable, immediate start even if background FGS is delayed, automatic restart after Bluetooth Off → On, and amber UI warnings for missing permission / BT off / failures).
  - Main screen **Scan** now triggers BLE wake and scans for **12 s**; **Share Sheet** uses a two-phase progressive scan (`5 s` quick pass → automatic `+10 s` pass if empty) to cover Apple's ~15 s BLE-wake latency.
- **Fast Mode (~4× faster transfers):** Because AWDL and Wi-Fi share one WCN7851 radio without DBS concurrency, enabling **Fast mode** (`--fast-mode 1` or the app Settings switch) temporarily turns Wi-Fi off, turns mobile data on, and runs AWDL solo on 5 GHz — honoring your chosen 5 GHz channel (or auto-selecting Ch 44 in EU/ETSI / Ch 149 in US/FCC/CN when configured to Ch 6). Wi-Fi and mobile data are automatically restored when AirDrop turns Off (and on boot/uninstall if interrupted), and Fast Mode pauses (staying on Wi-Fi + Ch 6) while roaming.
- **Hardened & temp-root safe:** Loads strictly in RAM (`xiaomi15u-airdrop`) with exact `ro.product.device=xuanyuan`, kernel `vermagic`, and stock `.ko` SHA-256 preflight checks, `AUTO_START=0` / `LOAD_AT_BOOT=0` by default, boot-loop guard, automatic rollback to stock Wi-Fi on failure, and `modules_update/` priority over `modules/` for seamless non-reboot temp-root upgrades.
- **Speed & streaming optimizations (`v1.9.4`–`v1.9.5`):**
  - **TCP ACK delay bypass (`awdl_ack_bypass_bytes=300`):** Small unicast QoS Data frames (e.g. TCP ACKs during Receive) skip the `awdl_collect_us` A-MSDU aggregation sleep and go out with 0 µs delay while full-size Send frames still aggregate up to 5 per A-MSDU.
  - **Zero-spool streaming DVZip `STORED` upload:** Already-compressed media (`.jpg`, `.heic`, `.mp4`, `.mov`, `.pvt` Live Photo bundles, etc.) computes exact `Content-Length` from metadata in `< 1 ms`, sends `/Ask` immediately, and streams 64 KiB `STORED` chunks (`0x8000_0000`) directly from disk to TLS — eliminating temp file copies and pre-transfer CPU deflate stalls.
  - **Opt-in experimental radio knobs (default off for safe interop):** Toggle **Turbo radio** (`--turbo-radio 1`: VHT MCS 8 2×2 TX + 2-stream / SGI20 / 7935 B A-MSDU HT caps) and **5 GHz Channel Width** (`--bw 20|40|80`, with automatic kernel fallback to 20 MHz and boot-loop guard reset to `--turbo-radio 0 --bw 20`), or A/B test live via `airdropctl tune`.
  - **Live `MB/s` speed & ETA:** Real-time smoothed throughput, ETA, and final `Avg X.XX MB/s` shown in Super Island, notifications, and Transfer History.
- **Zero idle battery drain:** `airdropd` runs strictly on demand and exits cleanly when AirDrop is Off; configurable **Auto-off after 10 min** switch (`AUTO_OFF_SECS=600` default, `0` to stay on) mirrors iOS behavior; **Auto-restore stock driver** (`--restore-on-off 1`) automatically swaps back to stock `qca_cld3_peach_v2.ko` when turning off or finishing ephemeral share/browse actions.
- **Native HyperOS Super Island (`miui.focus.param` v3):** Accept/Decline cards, live progress rings, and a **Mi Share-style circular progress-ring `X` cancel button** for sending and receiving.
- **Bidirectional Live Photo ↔ Motion Photo (with audio):**
  - **iPhone / iPad → Xiaomi 15 Ultra:** Advertises Apple Live Photo capabilities (`flags 0x3f9`, `iPhone16,1`, `PFMediaCapabilities` JSON, `IsAirDropable: true`), receives `.pvt` bundles, transcodes QuickTime `lpcm` audio to AAC LC, preserves HEVC B-frames, and saves Xiaomi Gallery-compatible `MVIMG_*.jpg` Motion Photos.
  - **Xiaomi 15 Ultra → iPhone / iPad:** Splits `MVIMG_*.jpg` Motion Photos into `.pvt` bundles (`MakerNote` UUID, `.MOV` with `mebx` `still-image-time` + QuickTime v2 `lpcm` audio, `metadata.plist`) with a global Settings toggle and per-share **Send as Live Photo** checkbox.
- **Transfer History & Live Speed Profiles:** Persistent history with MediaStore ownership thumbnails, active cancel controls, and live-switchable `max` (HT MCS7), `fast` (HT MCS4), and `compatible` (OFDM 6 Mbps) TX profiles.

---

## Install (Xiaomi 15 Ultra `xuanyuan` — HyperOS 3 & 4)

> **Important:** Pick the zip matching your ROM — `qca_cld3_peach_v2-awdl.ko` is ABI-matched to your exact kernel release and stock Wi-Fi driver. `airdropctl` verifies device, kernel `vermagic`, and stock `.ko` SHA-256 before swapping and refuses to load if your ROM differs.

1. Download the matching module zip from [Releases](../../releases) (verify `SHA256SUMS.txt`):
   - **HyperOS 4 (`OS4.0.8.0.XOAEUXM`):** `xiaomi15u-xuanyuan-airdrop-OS4.0.8.0-k6.6.118-magisk.zip`
   - **HyperOS 3 (`OS3.0.304.0.WOAEUXM`):** `xiaomi15u-xuanyuan-airdrop-OS3.0.304.0-k6.6.118-magisk.zip`
2. Flash the zip in **KernelSU** or **Magisk** (no reboot required under non-reboot temp root; reboot normally with persistent root). Starting in `v1.9.3`, `modules_update/` takes priority over `modules/` so temp-root upgrades work immediately without removing the old module first.
3. The zip auto-installs the bundled `xiaomi15u-airdrop.apk` (`v1.9.5`). If your root manager prints `install deferred to next boot`, install `xiaomi15u-airdrop.apk` manually from [Releases](../../releases), then open **AirDrop** and grant **Superuser**, **Notifications**, and **Nearby Devices** permissions.
4. *(Optional, for Super Island)* Ensure Focus Notifications / Super Island is allowed for the app if restricted by HyperOS rules.
5. Add the **AirDrop** Quick Settings tile (*Off*, *Ask*, *Auto-accept*, *Send only*), or control via root CLI:

```sh
su -c "airdropctl status"
su -c "airdropctl preflight"
su -c "airdropctl test-stock-cycle"
su -c "airdropctl set-mode ask"
su -c "airdropctl set-config --channel 149 --speed max --fast-mode 1 --restore-on-off 1 --auto-off 600"
su -c "airdropctl tune show"
su -c "airdropctl tune preset vht2ss"   # or: safe | vht1ss | vht40 | vht80 | no-collect | ack-off
su -c "airdropctl set-config --turbo-radio 1 --bw 80"   # opt-in experimental (revert: --turbo-radio 0 --bw 20)
su -c "airdropctl browse 12"
su -c "airdropctl send --to 'iPhone' /sdcard/Download/photo.jpg"
su -c "airdropctl cancel-send"
su -c "airdropctl cancel-receive"
su -c "airdropctl fast-restore"
```

---

## Verified on Xiaomi 15 Ultra (`xuanyuan`, HyperOS 3 & 4)

- **ABI & kernel builds:** Both `OS3.0.304.0.WOAEUXM` (Android 16) and `OS4.0.8.0.XOAEUXM` (Android 17) baseline and AWDL `.ko` modules passed all 13 checks in [`verify_ko_abi.py`](scripts/build/verify_ko_abi.py) (`0` unknown symbols, `0` CRC mismatches).
- **Live on-device checks (both OS3 & OS4):** `preflight`, `test-stock-cycle`, Gate 1 baseline `.ko` swap, Gate 2 concurrent `wlan0` + `awdlndi0` + `awdlmon0` + `awdl0` (Ch 6, `0%` ping loss), Fast Mode (solo 5 GHz Ch 44 / Ch 149 with Wi-Fi off, AWDL UP & transmitting) + `--restore-on-off 1` stock recovery (reconnected in 1–3 s), Android 17 `am broadcast` / MediaStore / `owly 0.5.0`, and real file sharing with Apple devices (on OS3) all passed with zero kernel warnings or panics.
- **Discovery & speed updates (`v1.9.3`–`v1.9.5`):** OS3/OS4 `.ko` ABI checks (`13/13 PASS`, `modinfo` confirms `awdl_ack_bypass_bytes` and `awdl_bw`), `owly-awdl` (`56/56`) & `owly-airdrop` (`85/85`, including byte-for-byte streamed DVZip `STORED` tests), POSIX `sh -n` + mocked `dash` tests, release APK `apksigner` v2 verification, and OS3/OS4 zip integrity checks all passed. *(Over-the-air throughput benchmarking of the new `v1.9.4`–`v1.9.5` experimental knobs is pending an iPhone test.)*

---

## How It Works

```
┌──────────────────────────────────────────────────────────────────────────┐
│  Android App  : HyperOS Super Island + BLE Continuity wake + QS Tile +   │
│                 Share Sheet + Fast Mode + Live↔Motion Photo + History    │
├──────────────────────────────────────────────────────────────────────────┤
│  owly + airdropd/ctl : AWDL TAP (awdl0) + mDNS + HTTPS/TLS server :8771  │
├──────────────────────────────────────────────────────────────────────────┤
│  RAM-only qcacld-3.0 patches : awdlndi0 + awdlmon0 + raw TX bypass       │
│                                + HW RX MAC filter (WMI ACK)              │
├──────────────────────────────────────────────────────────────────────────┤
│  Stock Qualcomm Wi-Fi FW (unmodified) : wlan0 stays connected (or solo   │
│                                         5 GHz in Fast Mode)              │
└──────────────────────────────────────────────────────────────────────────┘
```

Inspect the patches directly:
- [`patches/0001-qcacld-3.0-sm8750-concurrent-awdl.patch`](patches/0001-qcacld-3.0-sm8750-concurrent-awdl.patch) — concurrent NDI + monitor vdevs, raw `00:17:f2` Action + `0x0088` QoS Data TX bypass, `WMI_VDEV_ADD_MAC_ADDR_TO_RX_FILTER_CMDID` HW ACK filter, `awdl_ack_bypass_bytes`, opt-in `awdl_bw` (`20|40|80` MHz with active-width fallback), and `awdl_*` sysfs tunables.
- [`patches/dada/0002-qca-wifi-host-cmn-peach-awdl-mon-coexist-5.2.1.119O.patch`](patches/dada/0002-qca-wifi-host-cmn-peach-awdl-mon-coexist-5.2.1.119O.patch) — monitor-mode coexistence on `peach_v2` (`5.2.1.119O`).
- [`patches/0003`–`0009`](patches/) — `omdrop-owl` static musl build, Android FUSE `renameat2` fallback, `owly standalone`, periodic mDNS re-announce, upload watchdog, TSV live progress, Apple Live Photo (`0x3f9` / `.pvt`) support, zero-spool DVZip `STORED` streaming, and opt-in 2SS / SGI20 / 7935 B A-MSDU HT capabilities (`--ht-caps`).

---

## Build from Source

**Xiaomi 15 Ultra (`xuanyuan` — HyperOS 3 & HyperOS 4, Kernel `6.6.118`):**

```sh
# 1. Build & ABI-verify the kernel driver (use TARGET_VARIANT=os3 for OS3 or os4 for OS4)
TARGET_VARIANT=os4 scripts/build/build_xuanyuan_ko.sh

# 2. Build shared userspace (static owly v0.5.0 + release APK)
scripts/build/build_xuanyuan_userspace.sh

# 3. Package the matching flashable zip (use TARGET_DEVICE=xuanyuan for OS3 or xuanyuan-os4 for OS4)
TARGET_DEVICE=xuanyuan-os4 scripts/build/package_dada_magisk.sh
```

*(For Xiaomi 15 `dada`, substitute `build_dada_ko.sh`, `build_dada_userspace.sh`, and `package_dada_magisk.sh`.)*

### 2-Minute Gate 0 Quickstart (Porting to Another Qualcomm Phone)

Before compiling anything for a new device, verify over `adb` (root) that your phone runs `qcacld-3.0` and supports raw AWDL frames:

```sh
adb push scripts/collect_x15u_device_info.sh /data/local/tmp/
adb shell 'su -c "sh /data/local/tmp/collect_x15u_device_info.sh"'
adb push scripts/gate0/nl80211_safe_probe.py /data/local/tmp/
adb shell 'su -c "python3 /data/local/tmp/nl80211_safe_probe.py --mode list"'
adb shell 'su -c "python3 /data/local/tmp/nl80211_safe_probe.py --iface wlan0 --mode action --freqs 5220,5745,2437 --count 10"'
adb shell 'su -c "python3 /data/local/tmp/nl80211_safe_probe.py --iface wlan0 --mode data   --freqs 5220,5745,2437 --count 10"'
```

See [`docs/NOTES.md`](docs/NOTES.md) and [`docs/AWDL-SPEC.md`](docs/AWDL-SPEC.md) for deep field notes and ABI porting guidance.

---

## Known Limitations

- **Monitor-mode RX speed ceiling:** Because stock WCN7851 firmware does not run hardware Block-Ack / A-MPDU RX for the monitor-mode AWDL path, receive throughput is significantly lower than native AirDrop or Quick Share (baseline ~0.6–0.9 MB/s in Fast Mode).
- **Fixed-channel discovery latency:** Announces on a single configured channel (Ch 6 / 44 / 149) rather than dynamically hopping the peer's AWDL channel sequence, so initial discovery can take a few seconds.
- **No simultaneous SoftAP hotspot:** WCN7851 cannot run SoftAP and the AWDL monitor vdev concurrently.
- **Kernel/ROM coupling:** Because `qca_cld3_peach_v2-awdl.ko` is an out-of-tree kernel module, it must be rebuilt after ROM or kernel OTA updates.

---

## Credits & License

- Xiaomi 15 (`dada`) port & Super Island / Live Photo features: **[`DarkXonline/qualcomm-airdrop`](https://github.com/DarkXonline/qualcomm-airdrop)** (MIT).
- Fast Mode design inspiration: **[`shivamkadbhane/qualcomm-airdrop`](https://github.com/shivamkadbhane/qualcomm-airdrop)** (MIT).
- Original Qualcomm SM8750/WCN7851 port and upstream repository: **[`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop)** (MIT).
- AWDL / AirDrop userspace built on **[`t4t5/omdrop-owl`](https://github.com/t4t5/omdrop-owl)** (MIT) and the **[`seemoo-lab/owl`](https://github.com/seemoo-lab/owl)** / [Open Wireless Link](https://owlink.org/) research (SEEMOO, TU Darmstadt).
- Kernel patches modify Qualcomm `qcacld-3.0` / `qca-wifi-host-cmn` (GPL-2.0 / ISC dual-licensed source).
- **License:** Original scripts, Magisk module, and Android app in this repo are **MIT**; kernel patches are **GPL-2.0** matching the files they modify.
- Apple, AirDrop, and AWDL are trademarks of Apple Inc. Independent interoperability project, unaffiliated with Apple, Qualcomm, Motorola, or Xiaomi.
