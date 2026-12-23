#!/usr/bin/env bash
# Compile and run the Foundation-level file engine tests with the macOS SDK.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"
OUT="$ROOT/.build/host-tests"
mkdir -p "$OUT"

SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun --sdk macosx clang \
    -fobjc-arc -fmodules -fmodules-cache-path="$OUT/module-cache" \
    -isysroot "$SDK" -Wall -Wextra -Werror \
    -I"$ROOT/SimLink/Engine" -I"$ROOT/Vendor/WQAccess" \
    "$ROOT/SimLink/Engine/CarrierEngine.m" \
    "$ROOT/Tests/CarrierEngineTests.m" \
    "$ROOT/Vendor/WQAccess/WQAccess.m" \
    "$ROOT/Vendor/WQAccess/WQHotdog.m" \
    "$ROOT/Vendor/WQAccess/WQLocalization.m" \
    "$ROOT/Vendor/WQAccess/WQCore.m" \
    "$ROOT/Vendor/WQAccess/WQLaunchServices.m" \
    -framework Foundation -lsqlite3 \
    -o "$OUT/CarrierEngineTests"

"$OUT/CarrierEngineTests"
