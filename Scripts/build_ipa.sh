#!/usr/bin/env bash
# Build arm64 IPAs without an Apple developer certificate:
#   dist/SimLink.ipa               App Group = worse_query + hotd0g fallback (ad-hoc signed)
#   dist/SimLink-hotd0g-only.ipa    no App Group, hotd0g fallback only (ad-hoc signed)
#   dist/SimLink-trollstore.tipa    no-sandbox direct file access (TrollStore)
#   dist/SimLink-unsigned.ipa       raw unsigned IPA (no _CodeSignature)
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"

DIST="$ROOT/dist"
DERIVED="$ROOT/.build/DerivedData"
LOG="$ROOT/.build/build-release.log"
APP="$DERIVED/Build/Products/Release-iphoneos/SimLink.app"

STAGE=$(mktemp -d "${TMPDIR:-/tmp}/SimLink-ipa-stage.XXXXXX")
cleanup() { rm -rf -- "$STAGE"; }
trap cleanup EXIT

if command -v xcodegen >/dev/null 2>&1; then
    xcodegen generate >/dev/null
fi

mkdir -p "$ROOT/.build" "$DIST"

EXTRA_BUILD_ARGS=()
if [[ -n "${SIMLINK_MARKETING_VERSION:-}" ]]; then
    EXTRA_BUILD_ARGS+=("MARKETING_VERSION=${SIMLINK_MARKETING_VERSION}")
fi

echo "› Building Release (arm64)..."
if ! xcodebuild \
    -project SimLink.xcodeproj \
    -scheme SimLink \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$DERIVED" \
    CODE_SIGNING_ALLOWED=NO \
    ${EXTRA_BUILD_ARGS[@]+"${EXTRA_BUILD_ARGS[@]}"} \
    build > "$LOG" 2>&1; then
    tail -80 "$LOG"
    echo "Build failed. Full log: $LOG" >&2
    exit 1
fi
grep -E 'BUILD SUCCEEDED|\*\* BUILD SUCCEEDED' "$LOG" | tail -1

[[ -x "$APP/SimLink" ]] || { echo "Missing app executable" >&2; exit 1; }

for variant in standard hotdog trollstore unsigned; do
    mkdir -p "$STAGE/$variant/Payload"
    cp -R "$APP" "$STAGE/$variant/Payload/"
done

STD_APP="$STAGE/standard/Payload/SimLink.app"
HD_APP="$STAGE/hotdog/Payload/SimLink.app"
TS_APP="$STAGE/trollstore/Payload/SimLink.app"
UNSIGNED_APP="$STAGE/unsigned/Payload/SimLink.app"

xattr -cr "$STD_APP" "$HD_APP" "$TS_APP" "$UNSIGNED_APP"

# Raw unsigned variant: strip any signature metadata completely.
rm -rf "$UNSIGNED_APP/_CodeSignature" "$UNSIGNED_APP/embedded.mobileprovision"

codesign --force --sign - --timestamp=none \
    --entitlements "$ROOT/SimLink/SimLink.entitlements" \
    "$STD_APP" >/dev/null

codesign --force --sign - --timestamp=none \
    --entitlements "$ROOT/SimLink/SimLink-NoGroup.entitlements" \
    "$HD_APP" >/dev/null

codesign --force --sign - --timestamp=none \
    --entitlements "$ROOT/SimLink/SimLink-TrollStore.entitlements" \
    "$TS_APP" >/dev/null

entitlements_of() {
    codesign -d --entitlements :- "$1" 2>/dev/null || true
}

verify_signed() {
    local app=$1
    local verification
    verification=$(codesign --verify --deep --strict --verbose=2 "$app" 2>&1) || {
        printf '%s\n' "$verification" >&2
        return 1
    }
    [[ "$verification" == *"valid on disk"* ]] || {
        printf '%s\n' "$verification" >&2
        return 1
    }
}

verify_signed "$STD_APP"
verify_signed "$HD_APP"
verify_signed "$TS_APP"
[[ ! -e "$UNSIGNED_APP/_CodeSignature" ]] || { echo "Unsigned app still contains _CodeSignature" >&2; exit 1; }

STD_ENTS=$(entitlements_of "$STD_APP")
HD_ENTS=$(entitlements_of "$HD_APP")
TS_ENTS=$(entitlements_of "$TS_APP")
grep -q 'com.apple.security.application-groups' <<<"$STD_ENTS"
grep -q 'group.com.aaron.carrierswitch' <<<"$STD_ENTS"
! grep -q 'com.apple.private.security.no-sandbox' <<<"$STD_ENTS"
! grep -q 'com.apple.security.application-groups' <<<"$HD_ENTS"
grep -q 'com.apple.private.security.no-sandbox' <<<"$TS_ENTS"
grep -q 'platform-application' <<<"$TS_ENTS"
grep -q 'CSWITCH000.com.aaron.carrierswitch' <<<"$TS_ENTS"

rm -f "$DIST/SimLink.ipa" \
      "$DIST/SimLink-hotd0g-only.ipa" \
      "$DIST/SimLink-trollstore.tipa" \
      "$DIST/SimLink-unsigned.ipa" \
      "$DIST/SHA256SUMS.txt"

(cd "$STAGE/standard" && zip -qry -X "$DIST/SimLink.ipa" Payload)
(cd "$STAGE/hotdog" && zip -qry -X "$DIST/SimLink-hotd0g-only.ipa" Payload)
(cd "$STAGE/trollstore" && zip -qry -X "$DIST/SimLink-trollstore.tipa" Payload)
(cd "$STAGE/unsigned" && zip -qry -X "$DIST/SimLink-unsigned.ipa" Payload)

for ipa in "$DIST/SimLink.ipa" \
           "$DIST/SimLink-hotd0g-only.ipa" \
           "$DIST/SimLink-trollstore.tipa" \
           "$DIST/SimLink-unsigned.ipa"; do
    unzip -tqq "$ipa"
done

(cd "$DIST" && shasum -a 256 \
    SimLink.ipa \
    SimLink-hotd0g-only.ipa \
    SimLink-trollstore.tipa \
    SimLink-unsigned.ipa > SHA256SUMS.txt)

version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Info.plist")
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Info.plist")
sdk_name=$(/usr/libexec/PlistBuddy -c 'Print :DTSDKName' "$APP/Info.plist" 2>/dev/null || echo "unknown")
xcode_build=$(/usr/libexec/PlistBuddy -c 'Print :DTXcodeBuild' "$APP/Info.plist" 2>/dev/null || echo "unknown")
{
    echo "SimLink $version ($build)"
    echo "Bundle ID: com.aaron.carrierswitch"
    echo "Built: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "Minimum iOS: $(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$APP/Info.plist")"
    echo "Architecture: arm64"
    echo "SDK: $sdk_name (Xcode $xcode_build)"
    echo
    echo "SimLink.ipa: App Group (worse_query first, hotd0g fallback; ad-hoc signed)"
    echo "SimLink-hotd0g-only.ipa: no App Group (hotd0g only; ad-hoc signed)"
    echo "SimLink-trollstore.tipa: no-sandbox direct access (TrollStore)"
    echo "SimLink-unsigned.ipa: raw unsigned IPA (no _CodeSignature)"
    echo
    cat "$DIST/SHA256SUMS.txt"
} > "$DIST/BUILD-INFO.txt"

echo
echo "Done:"
ls -lh "$DIST/SimLink.ipa" \
       "$DIST/SimLink-hotd0g-only.ipa" \
       "$DIST/SimLink-trollstore.tipa" \
       "$DIST/SimLink-unsigned.ipa" \
       "$DIST/SHA256SUMS.txt"
echo
cat "$DIST/BUILD-INFO.txt"
