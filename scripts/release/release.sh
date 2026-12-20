#!/bin/bash
# The signed release, end to end, for one version tag (release-packaging AC-02, AC-03, AC-04;
# ADR-0001, ADR-0003; sad.md §6 "A version tag becomes a draft release").
#
#   scripts/release/release.sh v1.0.0
#
# Run by the release workflow's `release` job, after the gate job passed and the Maintainer approved
# the run; the Maintainer can also run it on their own Mac. It needs:
#   RELEASE_SIGNING_IDENTITY   the Developer ID Application identity, as `security find-identity`
#                              names it, in a keychain on the search list
#   RELEASE_TEAM_ID            its team
#   and either NOTARY_KEYCHAIN_PROFILE (a `notarytool store-credentials` profile, on a Mac), or
#   NOTARY_API_KEY_PATH, NOTARY_API_KEY_ID and NOTARY_API_ISSUER_ID (an App Store Connect team key
#   with the Developer role, in CI).
#
# Steps, each named, each stopping the release when it fails (spec AC-04), with no fallback:
#   checking the tag → signing (the identity is there) → notarizing the app (credentials are
#   there) → building and signing → release check before notarization → notarizing the app →
#   stapling the app → making the disk image (signed) → notarizing the disk image → stapling the
#   disk image → release check after stapling → checksum and toolchain.
# The image, its checksum and the toolchain file land in $RELEASE_OUT (default
# .build/release-out/<tag>/). Nothing is uploaded here: draft-release.sh does that, and only after
# this script has succeeded, so a stopped run leaves no draft (spec AC-02).
#
# No credential is printed: identities and key IDs go to tools as arguments, and Apple's replies
# are reduced to their status and issue messages before they are shown.
#
# `BUILD_APP`, `MAKE_DMG`, `CHECK_RELEASE`, `XCRUN` and `SECURITY` default to the real scripts and
# tools; the release suite points them at stand-ins, because it has no Developer ID and must never
# call Apple.

set -euo pipefail
. "$(dirname "$0")/lib.sh"

tag=${1:-}
[ -n "$tag" ] || { echo "usage: release.sh vMAJOR.MINOR.PATCH" >&2; exit 2; }

BUILD_APP=${BUILD_APP:-$REL_ROOT/scripts/release/build-app.sh}
MAKE_DMG=${MAKE_DMG:-$REL_ROOT/scripts/release/make-dmg.sh}
CHECK_RELEASE=${CHECK_RELEASE:-$REL_ROOT/scripts/release/check-release.sh}
XCRUN=${XCRUN:-xcrun}
SECURITY=${SECURITY:-security}
out=${RELEASE_OUT:-$REL_ROOT/.build/release-out/$tag}

# --- before anything is built --------------------------------------------------------------------
echo "▶ checking the tag"
version=$(rel_marketing_version) || rel_fail "checking the tag" "cannot read the app's version"
rel_check_tag_matches "$tag" "$version" || rel_fail "checking the tag" "the tag and the app's version differ"
build=$(cd "$REL_ROOT" && rel_build_number) || rel_fail "checking the tag" "cannot count the commits"

echo "▶ checking the credentials"
if [ -z "${RELEASE_SIGNING_IDENTITY:-}" ] || [ -z "${RELEASE_TEAM_ID:-}" ]; then
    rel_fail "signing" "RELEASE_SIGNING_IDENTITY and RELEASE_TEAM_ID must name the Maintainer's Developer ID"
fi
if ! rel_has_signing_identity "$RELEASE_SIGNING_IDENTITY"; then
    rel_fail "signing" "no valid Developer ID identity of that name in the keychain (missing, expired or revoked)"
fi
if [ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]; then
    notary_auth=(--keychain-profile "$NOTARY_KEYCHAIN_PROFILE")
elif [ -n "${NOTARY_API_KEY_PATH:-}" ] && [ -f "${NOTARY_API_KEY_PATH:-}" ] \
     && [ -n "${NOTARY_API_KEY_ID:-}" ] && [ -n "${NOTARY_API_ISSUER_ID:-}" ]; then
    notary_auth=(--key "$NOTARY_API_KEY_PATH" --key-id "$NOTARY_API_KEY_ID" --issuer "$NOTARY_API_ISSUER_ID")
else
    rel_fail "notarizing the app" "no notarization credentials: set NOTARY_KEYCHAIN_PROFILE, or NOTARY_API_KEY_PATH, NOTARY_API_KEY_ID and NOTARY_API_ISSUER_ID"
fi

# Submits a file to Apple and waits. Accepted → returns. Anything else → prints Apple's status and
# the messages of the issues in the submission's log, then stops naming the step (spec AC-04).
notarize() { # step file
    local step=$1 file=$2 reply status id
    echo "▶ $step"
    reply=$("$XCRUN" notarytool submit "$file" "${notary_auth[@]}" --wait --output-format json 2>&1) \
        || true
    status=$(printf '%s' "$reply" | /usr/bin/python3 -I -c '
import json, sys
try:
    print(json.loads(sys.stdin.read()).get("status", ""))
except ValueError:
    print("")')
    id=$(printf '%s' "$reply" | /usr/bin/python3 -I -c '
import json, sys
try:
    print(json.loads(sys.stdin.read()).get("id", ""))
except ValueError:
    print("")')
    if [ "$status" = "Accepted" ]; then
        echo "  Apple accepted it (submission $id)"
        return 0
    fi
    if [ -z "$status" ]; then
        # No JSON: notarytool itself failed — usually refused or expired credentials. Its message
        # names the problem; it does not contain the credentials themselves.
        echo "  notarytool failed: $(printf '%s' "$reply" | tail -5)" >&2
        rel_fail "$step" "the notarization service did not accept the submission"
    fi
    echo "  Apple's status: $status (submission $id)" >&2
    if [ -n "$id" ]; then
        "$XCRUN" notarytool log "$id" "${notary_auth[@]}" 2>/dev/null | /usr/bin/python3 -I -c '
import json, sys
try:
    log = json.loads(sys.stdin.read())
except ValueError:
    sys.exit(0)
for issue in log.get("issues") or []:
    print("  Apple: " + str(issue.get("message", "")) + "  (" + str(issue.get("path", "")) + ")")' >&2 || true
    fi
    rel_fail "$step" "Apple did not accept it: $status"
}

# --- build, check, notarize, package -----------------------------------------------------------
rm -rf "$out"
mkdir -p "$out"
work=$(mktemp -d "${TMPDIR:-/tmp}/focusbar-release.XXXXXX")
trap 'rm -rf "$work"' EXIT

echo "▶ building and signing"
app_line=$("$BUILD_APP" --release | grep '^app: ') || rel_fail "building and signing" "build-app.sh --release failed"
app=${app_line#app: }

rel_step "release check before notarization" "$CHECK_RELEASE" --mode release \
    --version "$version" --build "$build" --app "$app"

ditto -c -k --keepParent "$app" "$work/FocusBar.zip"
notarize "notarizing the app" "$work/FocusBar.zip"
rel_step "stapling the app" "$XCRUN" stapler staple "$app"

image="$out/FocusBar-$version.dmg"
rel_step "making the disk image" "$MAKE_DMG" "$app" "$image" --sign "$RELEASE_SIGNING_IDENTITY"
notarize "notarizing the disk image" "$image"
rel_step "stapling the disk image" "$XCRUN" stapler staple "$image"

rel_step "release check after stapling" "$CHECK_RELEASE" --mode release \
    --version "$version" --build "$build" --app "$app" --image "$image" --stapled

# --- only now: what the draft will carry -------------------------------------------------------
echo "▶ checksum and toolchain"
(cd "$out" && shasum -a 256 "$(basename "$image")" > "$(basename "$image").sha256")
{
    echo "FocusBar $version, build number $build"
    echo "tag $tag"
    echo "commit $(git -C "$REL_ROOT" rev-parse HEAD)"
    echo "build number $build"
    echo
    xcodebuild -version
    # `sed -n 1p`, not `head -1`: head stops reading at its line, and under `pipefail` a tool that
    # writes on after that fails with SIGPIPE (see lib.sh `rel_has_signing_identity`).
    swift --version 2>&1 | sed -n 1p
    sw_vers
    echo "xcodegen $(xcodegen --version 2>/dev/null || echo unknown)"
    echo "gh $(gh --version 2>/dev/null | sed -n 1p || echo unknown)"
} > "$out/toolchain.txt"

echo "release: $out"
echo "  $(basename "$image")"
echo "  $(basename "$image").sha256"
echo "  toolchain.txt"
