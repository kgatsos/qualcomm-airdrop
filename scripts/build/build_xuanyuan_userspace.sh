#!/usr/bin/env bash
# Build static ARM64 owly binary (0003..0008) + Xiaomi 15 Ultra companion APK inside WSL2 ext4.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET_DEVICE="xuanyuan" exec bash "$SCRIPT_DIR/build_dada_userspace.sh" "$@"
