#!/bin/bash
# Builds FocusBar in Release configuration, signed (release-packaging ADR-0002).
#
#   scripts/release/build-app.sh --test      # ad hoc: no credentials, runs on the Mac that built it
#   scripts/release/build-app.sh --release   # Developer ID: needs RELEASE_SIGNING_IDENTITY and
#                                            # RELEASE_TEAM_ID, and that identity in a keychain
#
# The last line printed is `app: <path to FocusBar.app>`.
#
# project.yml keeps signing off for every build (the gate's test host relies on it); this script
# turns it on with build-setting overrides instead. Both modes add the hardened runtime and
# CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO, without which Xcode signs every build with
# com.apple.security.get-task-allow — which notarization rejects and the release check refuses
# (spec AC-07: exactly the declared entitlements). Release mode adds a secure timestamp. The build
# number is the commit count (lib.sh `rel_build_number`, ADR-0004); the version is project.yml's.
#
# There is no fallback: release mode without a usable Developer ID stops at "signing" before
# building anything (spec AC-04). An ad-hoc build is made only when asked for by name.

set -euo pipefail
. "$(dirname "$0")/lib.sh"

mode=${1:-}
case "$mode" in
    --test | --release) ;;
    *)
        echo "usage: build-app.sh --test | --release" >&2
        exit 2
        ;;
esac

SECURITY=${SECURITY:-security}

if [ "$mode" = "--release" ]; then
    if [ -z "${RELEASE_SIGNING_IDENTITY:-}" ] || [ -z "${RELEASE_TEAM_ID:-}" ]; then
        rel_fail "signing" "RELEASE_SIGNING_IDENTITY and RELEASE_TEAM_ID must name the Maintainer's Developer ID"
    fi
    # `find-identity -v` lists only valid identities: an expired or revoked certificate is absent.
    if ! "$SECURITY" find-identity -v -p codesigning | grep -qF "\"$RELEASE_SIGNING_IDENTITY\""; then
        rel_fail "signing" "no valid identity \"$RELEASE_SIGNING_IDENTITY\" in the keychain (missing, expired or revoked)"
    fi
fi

version=$(rel_marketing_version)
build=$(cd "$REL_ROOT" && rel_build_number)
derived="$REL_ROOT/.build/release-build/${mode#--}"

if [ "$mode" = "--release" ]; then
    # A signed release always builds from nothing, so no earlier product can end up in it.
    rm -rf "$derived"
    signing=(CODE_SIGN_IDENTITY="$RELEASE_SIGNING_IDENTITY" CODE_SIGN_STYLE=Manual
             DEVELOPMENT_TEAM="$RELEASE_TEAM_ID" OTHER_CODE_SIGN_FLAGS=--timestamp)
else
    signing=(CODE_SIGN_IDENTITY=- OTHER_CODE_SIGN_FLAGS=--timestamp=none)
fi

echo "▶ building FocusBar $version ($build), ${mode#--} mode"
(cd "$REL_ROOT" && xcodegen generate --quiet)
xcodebuild build \
    -project "$REL_ROOT/FocusBar.xcodeproj" -scheme FocusBar -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$derived" -quiet \
    CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES \
    ENABLE_HARDENED_RUNTIME=YES CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    CURRENT_PROJECT_VERSION="$build" \
    "${signing[@]}" \
    || rel_fail "building" "xcodebuild failed"

app="$derived/Build/Products/Release/FocusBar.app"
[ -d "$app" ] || rel_fail "building" "no app at $app"
echo "app: $app"
