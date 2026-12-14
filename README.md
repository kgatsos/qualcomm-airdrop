# qualcomm-airdrop (Xiaomi 15 Ultra `xuanyuan` Port)

**Native Apple AirDrop (AWDL) on rooted Qualcomm Android phones — stock Wi-Fi firmware, zero `/boot` or `/vendor` modifications, SELinux Enforcing, regular Wi-Fi stays connected.**

This fork extends [`DarkXonline/qualcomm-airdrop`](https://github.com/DarkXonline/qualcomm-airdrop) (based on [`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop)) for the **Xiaomi 15 Ultra (`xuanyuan`)** running **HyperOS 3 (`OS3.0.304.0.WOAEUXM`, kernel `6.6.118`)**, with **HyperOS Super Island**, **bidirectional Apple Live Photo ↔ Xiaomi Motion Photo conversion (with audio)**, **Transfer History**, **Mi Share-style transfer cancellation**, and **temp-root-safe** KernelSU/Magisk packaging.

![iPhone discovering Xiaomi over native AirDrop](docs/assets/xiaomi15-airdrop-demo.jpg)

---

## Supported Devices

| Device | SoC / Wi-Fi Chip | OS / Kernel | Status | Notes |
|---|---|---|---|---|
| **Xiaomi 15 Ultra** (`xuanyuan`, `25010PN30G`) | SM8750 / WCN7851 (`peach_v2`, `5.2.1.119O`) | HyperOS 3 (`OS3.0.304.0.WOAEUXM`, `6.6.118`) | 🧪 Ported (Gate 0–2 + module verified; Apple E2E pending) | [Release `v1.9.1-xuanyuan`](../../releases/tag/v1.9.1-xuanyuan) — ABI-verified `.ko`, concurrent `wlan0` + `awdl0`, temp-root safe |
| **Xiaomi 15** (`dada`) | SM8750 / WCN7851 (`peach_v2`, `5.2.1.119O`) | HyperOS 3 (`xiaomi.eu OS3.0.307.0.WOCCNXM`, `6.6.118`) | ✅ Working | Supported by [`DarkXonline/qualcomm-airdrop`](https://github.com/DarkXonline/qualcomm-airdrop) |
| **Motorola Razr 60 Ultra** (`leap_geuw`) | SM8750 / WCN7851 (`peach_v2`, `5.2.1.114E`) | Android 15 (`6.6.46`) | ✅ Working | Upstream [`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop) |
| *Your Qualcomm phone* | *WCN6855 / WCN7850 / WCN7851 (`qcacld-3.0`)* | *Android 13–16* | 🧪 Untested | Run Gate 0 below & adapt patches |

---

## Xiaomi 15 Ultra (`xuanyuan`) Highlights

- **ABI-matched RAM-only kernel swap (`qca_cld3_peach_v2-awdl.ko`):** Built against `xuanyuan`'s `6.6.118-android15-8-ge56cf6b09cca-ab15511674-4k` GKI ABI (`clang r510928`) and `5.2.1.119O` WLAN driver with 100% `Module.symvers` CRC parity (`0` mismatches, `0` unknown symbols — receipts in [`docs/abi-receipts/xuanyuan/`](docs/abi-receipts/xuanyuan/)).
- **Hardened & temp-root safe:** Loads strictly in RAM (`xiaomi15u-airdrop`) with exact `ro.product.device=xuanyuan`, kernel `vermagic`, and stock `.ko` SHA-256 (`5445fa66...`) preflight checks, `AUTO_START=0` / `LOAD_AT_BOOT=0` by default, boot-loop guard, automatic rollback to stock Wi-Fi on failure, and `modules_update/` fallback for non-reboot temp-root flashes.
- **Zero idle battery drain:** `airdropd` runs strictly on demand and exits cleanly when AirDrop is Off; **Restore stock Wi-Fi driver when off** (`--restore-on-off 1`) automatically swaps back to stock `qca_cld3_peach_v2.ko` when turning off or finishing ephemeral share/browse actions.
- **Native HyperOS Super Island (`miui.focus.param` v3):** Verified supported (`notification_focus_protocol=3`, `persist.sys.feature.island=1`) with Accept/Decline cards, live progress rings, and a **Mi Share-style circular progress-ring `X` cancel button** for sending and receiving.
- **Bidirectional Live Photo ↔ Motion Photo (with audio):**
  - **iPhone / iPad → Xiaomi 15 Ultra:** Advertises Apple Live Photo capabilities (`flags 0x3f9`, `iPhone16,1`, `PFMediaCapabilities` JSON, `IsAirDropable: true`), receives `.pvt` bundles, transcodes QuickTime `lpcm` audio to AAC LC, preserves HEVC B-frames, and saves Xiaomi Gallery-compatible `MVIMG_*.jpg` Motion Photos.
  - **Xiaomi 15 Ultra → iPhone / iPad:** Splits `MVIMG_*.jpg` Motion Photos into `.pvt` bundles (`MakerNote` UUID, `.MOV` with `mebx` `still-image-time` + QuickTime v2 `lpcm` audio, `metadata.plist`) with a global Settings toggle and per-share **Send as Live Photo** checkbox.
- **Transfer History & Live Speed Profiles:** Persistent history with MediaStore ownership thumbnails, active cancel controls, and live-switchable `max` (HT MCS7), `fast` (HT MCS4), and `compatible` (OFDM 6 Mbps) TX profiles.

---

## Install (Xiaomi 15 Ultra `xuanyuan` — `OS3.0.304.0.WOAEUXM`, Kernel `6.6.118`)

> **Important:** `qca_cld3_peach_v2-awdl.ko` is ABI-matched specifically to `OS3.0.304.0.WOAEUXM` + kernel `6.6.118-android15-8-ge56cf6b09cca-ab15511674-4k`. `airdropctl` verifies your device, exact kernel release, and stock `.ko` SHA-256 before swapping and refuses to load if your ROM or kernel differs.

1. Download `xiaomi15u-xuanyuan-airdrop-OS3.0.304.0-k6.6.118-magisk.zip` and `xiaomi15u-airdrop.apk` from [Releases](../../releases) (verify `SHA256SUMS.txt`).
2. Flash `xiaomi15u-xuanyuan-airdrop-OS3.0.304.0-k6.6.118-magisk.zip` in **KernelSU** or **Magisk** (no reboot required if using non-reboot temp root; reboot normally if using persistent root).
3. Install `xiaomi15u-airdrop.apk` manually from your file manager, open **AirDrop**, and grant **Superuser**, **Notifications**, and **Nearby Devices** permissions.
4. *(Optional, for Super Island)* Ensure Focus Notifications / Super Island is allowed for the app if restricted by HyperOS rules.
5. Add the **AirDrop** Quick Settings tile (*Off*, *Ask*, *Auto-accept*, *Send only*), or control via root CLI:

```sh
su -c "airdropctl status"
su -c "airdropctl preflight"
su -c "airdropctl test-stock-cycle"
su -c "airdropctl set-mode ask"
su -c "airdropctl set-config --channel 6 --speed max --restore-on-off 1"
su -c "airdropctl browse 10"
su -c "airdropctl send --to 'iPhone' /sdcard/Download/photo.jpg"
su -c "airdropctl cancel-send"
su -c "airdropctl cancel-receive"
```

---

## Verified on Xiaomi 15 Ultra (`xuanyuan`)

- **Gate 0:** Read-only recon via [`scripts/collect_x15u_device_info.sh`](scripts/collect_x15u_device_info.sh) + `nl80211_safe_probe.py` confirmed stock `qca_cld3_peach_v2.ko` (`5.2.1.119O`) blocks raw `00:17:f2` Action (`ENOTCONN`) and `0x0088` QoS Data (`EINVAL`).
- **Gate 1 & Gate 2:** Baseline and AWDL `.ko` passed all 13 checks in [`verify_ko_abi.py`](scripts/build/verify_ko_abi.py); RAM-only load succeeded under SELinux `Enforcing`; concurrent `wlan0` (`192.168.0.145/24`) + `awdlndi0` + `awdlmon0` + `awdl0` maintained **0% packet loss** over `wlan0` with `rx_flt=1/1(1)` and `0` TX drops; `10×` enable/disable cycles completed with zero kernel warnings or MAC-slot leaks.
- **Module lifecycle:** `preflight`, `test-stock-cycle`, `start ask`/`auto`, live speed profile switching, ephemeral `browse`, and automatic stock restoration via `--restore-on-off 1` all passed on device.
- **Pending:** Live transfer E2E test against an Apple peer device.

---

## How It Works

```
┌──────────────────────────────────────────────────────────────────────────┐
│  Android App  : HyperOS Super Island + BLE Continuity wake + QS Tile +   │
│                 Share Sheet + Live↔Motion Photo + Transfer History       │
├──────────────────────────────────────────────────────────────────────────┤
│  owly + airdropd/ctl : AWDL TAP (awdl0) + mDNS + HTTPS/TLS server :8771  │
├──────────────────────────────────────────────────────────────────────────┤
│  RAM-only qcacld-3.0 patches : awdlndi0 + awdlmon0 + raw TX bypass       │
│                                + HW RX MAC filter (WMI ACK)              │
├──────────────────────────────────────────────────────────────────────────┤
│  Stock Qualcomm Wi-Fi FW (unmodified) : wlan0 DBS stays connected        │
└──────────────────────────────────────────────────────────────────────────┘
```

Inspect the patches directly:
- [`patches/0001-qcacld-3.0-sm8750-concurrent-awdl.patch`](patches/0001-qcacld-3.0-sm8750-concurrent-awdl.patch) — concurrent NDI + monitor vdevs, raw `00:17:f2` Action + `0x0088` QoS Data TX bypass, `WMI_VDEV_ADD_MAC_ADDR_TO_RX_FILTER_CMDID` HW ACK filter, and `awdl_*` sysfs tunables.
- [`patches/dada/0002-qca-wifi-host-cmn-peach-awdl-mon-coexist-5.2.1.119O.patch`](patches/dada/0002-qca-wifi-host-cmn-peach-awdl-mon-coexist-5.2.1.119O.patch) — monitor-mode coexistence on `peach_v2` (`5.2.1.119O`).
- [`patches/0003`–`0008`](patches/) — `omdrop-owl` static musl build, Android FUSE `renameat2` fallback, `owly standalone`, periodic mDNS re-announce, upload watchdog, TSV live progress, and Apple Live Photo (`0x3f9` / `.pvt`) support.

---

## Build from Source

**Xiaomi 15 Ultra (`xuanyuan` — `OS3.0.304.0.WOAEUXM`, Kernel `6.6.118`):**

```sh
scripts/build/build_xuanyuan_ko.sh          # builds & ABI-verifies qca_cld3_peach_v2-awdl.ko
scripts/build/build_xuanyuan_userspace.sh   # patches omdrop-owl v0.5.0 (0003..0008), builds static owly & release APK
scripts/build/package_xuanyuan_magisk.sh    # assembles xiaomi15u-xuanyuan-airdrop-...-magisk.zip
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

- **Fixed-channel discovery latency:** Announces on a single configured channel (Ch 6 / 44 / 149) rather than dynamically hopping the peer's AWDL channel sequence, so initial discovery can take a few seconds.
- **No simultaneous SoftAP hotspot:** WCN7851 cannot run SoftAP and the AWDL monitor vdev concurrently.
- **Kernel/ROM coupling:** Because `qca_cld3_peach_v2-awdl.ko` is an out-of-tree kernel module, it must be rebuilt after ROM or kernel OTA updates.

---

## Credits & License

- Xiaomi 15 (`dada`) port & Super Island / Live Photo features: **[`DarkXonline/qualcomm-airdrop`](https://github.com/DarkXonline/qualcomm-airdrop)** (MIT).
- Original Qualcomm SM8750/WCN7851 port and upstream repository: **[`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop)** (MIT).
- AWDL / AirDrop userspace built on **[`t4t5/omdrop-owl`](https://github.com/t4t5/omdrop-owl)** (MIT) and the **[`seemoo-lab/owl`](https://github.com/seemoo-lab/owl)** / [Open Wireless Link](https://owlink.org/) research (SEEMOO, TU Darmstadt).
- Kernel patches modify Qualcomm `qcacld-3.0` / `qca-wifi-host-cmn` (GPL-2.0 / ISC dual-licensed source).
- **License:** Original scripts, Magisk module, and Android app in this repo are **MIT**; kernel patches are **GPL-2.0** matching the files they modify.
- Apple, AirDrop, and AWDL are trademarks of Apple Inc. Independent interoperability project, unaffiliated with Apple, Qualcomm, Motorola, or Xiaomi.
