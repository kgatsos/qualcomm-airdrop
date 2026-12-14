#!/usr/bin/env bash
# Assemble a flashable RAM-only Magisk / KernelSU / APatch module zip for Xiaomi 15 Ultra (xuanyuan).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET_DEVICE="xuanyuan" exec bash "$SCRIPT_DIR/package_dada_magisk.sh" "$@"
