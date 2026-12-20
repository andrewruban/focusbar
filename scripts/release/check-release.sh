#!/bin/bash
# The release check (release-packaging AC-07; CONTEXT "Release check"; sad.md §5, §8).
#
#   check-release.sh --mode test|release --version X.Y.Z --build N
#                    [--app FocusBar.app] [--image FocusBar.dmg] [--stapled]
#
# Runs on what is about to leave the build step: a test build, a signed release before it is sent
# to Apple (--app), and the stapled release and its image (--app --image --stapled). Given only
# --image, it checks the app inside the image. Every check runs, so one report names every failure;
# each prints `✓ <check>` or `✗ <check>: <reason>`. It ends with `release check: passed` or
# `release check: failed (<checks>)`, its own timing (spec §6: ≤ 60 s, reported, not enforced), and
# exits non-zero on any failure.
#
# The mode decides the signature rule, never what the check finds: an ad-hoc app checked as a
# release fails, so a test build cannot pass as one (sad.md §8 "One check, two modes").
#
# `XCRUN` (for `stapler`) and `SPCTL` can be pointed at stand-ins; the release suite does, because a
# test build has no ticket to validate and Gatekeeper rejects it by design.

set -euo pipefail
. "$(dirname "$0")/lib.sh"

usage() {
    echo "usage: check-release.sh --mode test|release --version X.Y.Z --build N [--app FocusBar.app] [--image FocusBar.dmg] [--stapled]" >&2
    exit 2
}

mode="" version="" build="" app="" image="" stapled=no
while [ $# -gt 0 ]; do
    case "$1" in
        --mode) mode=${2:-}; shift 2 ;;
        --version) version=${2:-}; shift 2 ;;
        --build) build=${2:-}; shift 2 ;;
        --app) app=${2:-}; shift 2 ;;
        --image) image=${2:-}; shift 2 ;;
        --stapled) stapled=yes; shift ;;
        *) usage ;;
    esac
done
case "$mode" in test | release) ;; *) usage ;; esac
[ -n "$version" ] && [ -n "$build" ] || usage
[ -n "$app" ] || [ -n "$image" ] || usage

XCRUN=${XCRUN:-xcrun}
SPCTL=${SPCTL:-spctl}
started=$(date +%s)
failed_checks=""
work=$(mktemp -d "${TMPDIR:-/tmp}/focusbar-check.XXXXXX")
mount_point=""
cleanup() {
    [ -n "$mount_point" ] && hdiutil detach -quiet -force "$mount_point" >/dev/null 2>&1 || true
    rm -rf "$work"
}
trap cleanup EXIT

pass() { echo "✓ $1"; }
miss() { echo "✗ $1: $2"; failed_checks="$failed_checks${failed_checks:+, }$1"; }

READ_ME_NAME="Drag FocusBar onto Applications.txt"

if [ -n "$image" ]; then
    [ -f "$image" ] || { echo "no image at $image" >&2; exit 2; }
    mount_point="$work/mnt"
    mkdir "$mount_point"
    hdiutil attach -readonly -nobrowse -noautoopen -quiet -mountpoint "$mount_point" "$image" \
        || { echo "cannot mount $image" >&2; mount_point=""; exit 2; }
    # Given an image, the app that ships is the one inside it.
    [ -n "$app" ] || app="$mount_point/FocusBar.app"
fi
[ -d "$app" ] || { echo "no app at $app" >&2; exit 2; }
info="$app/Contents/Info.plist"
plist_value() { /usr/libexec/PlistBuddy -c "Print :$1" "$info" 2>/dev/null || true; }

# --- signature -------------------------------------------------------------------------------
details=$(codesign -dvv "$app" 2>&1 || true)
if ! verify=$(codesign --verify --strict --deep "$app" 2>&1); then
    miss "signature" "not validly signed: $verify"
elif ! printf '%s' "$details" | grep -q '^CodeDirectory.*flags=.*runtime'; then
    miss "signature" "no hardened runtime"
elif [ "$mode" = "test" ] && ! printf '%s' "$details" | grep -q '^Signature=adhoc'; then
    miss "signature" "a test build is signed ad hoc"
elif [ "$mode" = "release" ] && ! printf '%s' "$details" | grep -q '^Authority=Developer ID Application:'; then
    miss "signature" "not signed with a Developer ID Application identity"
elif [ "$mode" = "release" ] && ! printf '%s' "$details" | grep -q '^Timestamp='; then
    miss "signature" "no secure timestamp"
else
    pass "signature"
fi

# --- entitlements: the sandbox, and exactly the declared set ------------------------------------
codesign -d --entitlements - --xml "$app" > "$work/signed.plist" 2>/dev/null || true
compare=$(/usr/bin/python3 -I - "$work/signed.plist" "$REL_ROOT/App/FocusBar/FocusBar.entitlements" <<'PY'
import plistlib, sys
raw = open(sys.argv[1], "rb").read()
signed = plistlib.loads(raw) if raw.strip() else {}
declared = plistlib.load(open(sys.argv[2], "rb"))
print("sandbox=" + ("yes" if signed.get("com.apple.security.app-sandbox") is True else "no"))
extra = sorted(k for k in signed if k not in declared)
missing = sorted(k for k in declared if k not in signed)
changed = sorted(k for k in declared if k in signed and signed[k] != declared[k])
print("extra=" + " ".join(extra))
print("missing=" + " ".join(missing))
print("changed=" + " ".join(changed))
PY
)
if printf '%s\n' "$compare" | grep -q '^sandbox=yes$'; then pass "App Sandbox"; else miss "App Sandbox" "com.apple.security.app-sandbox is not on"; fi
extra=$(printf '%s\n' "$compare" | sed -n 's/^extra=//p')
missing=$(printf '%s\n' "$compare" | sed -n 's/^missing=//p')
changed=$(printf '%s\n' "$compare" | sed -n 's/^changed=//p')
if [ -z "$extra$missing$changed" ]; then
    pass "entitlements"
else
    miss "entitlements" "not exactly FocusBar.entitlements —${extra:+ added: $extra}${missing:+ missing: $missing}${changed:+ different value: $changed}"
fi

# --- identity, icon, version, build number --------------------------------------------------------
bundle_id=$(plist_value CFBundleIdentifier)
if [ "$bundle_id" = "$REL_BUNDLE_ID" ]; then pass "bundle identifier"; else miss "bundle identifier" "is \"$bundle_id\", expected $REL_BUNDLE_ID"; fi

renditions=0
if [ -f "$app/Contents/Resources/Assets.car" ]; then
    renditions=$("$XCRUN" assetutil --info "$app/Contents/Resources/Assets.car" 2>/dev/null | /usr/bin/python3 -I -c '
import json, sys
try:
    entries = json.load(sys.stdin)
except ValueError:
    entries = []
print(len({e.get("RenditionName") for e in entries if e.get("Name") == "AppIcon" and e.get("AssetType") == "Icon Image"}))
' 2>/dev/null || echo 0)
fi
if [ "$(plist_value CFBundleIconName)" = "AppIcon" ] && [ "$renditions" = "10" ]; then
    pass "icon"
else
    miss "icon" "CFBundleIconName is \"$(plist_value CFBundleIconName)\" and Assets.car holds $renditions of the 10 AppIcon sizes"
fi

shipped_version=$(plist_value CFBundleShortVersionString)
if [ "$shipped_version" = "$version" ]; then pass "version"; else miss "version" "is \"$shipped_version\", expected $version"; fi
shipped_build=$(plist_value CFBundleVersion)
if [ "$shipped_build" = "$build" ] && [[ $shipped_build =~ ^[0-9]+$ ]]; then pass "build number"; else miss "build number" "is \"$shipped_build\", expected $build"; fi

# --- the image ---------------------------------------------------------------------------------
if [ -n "$image" ]; then
    listing=$(ls -A "$mount_point" | grep -v '^\.' | sort | tr '\n' '|')
    if [ "$listing" = "Applications|$READ_ME_NAME|FocusBar.app|" ] && [ "$(readlink "$mount_point/Applications")" = "/Applications" ]; then
        pass "image contents"
    else
        miss "image contents" "expected FocusBar.app, an Applications link to /Applications and \"$READ_ME_NAME\", found: $listing"
    fi

    if bytes=$(rel_image_size_ok "$image" "$REL_MAX_IMAGE_BYTES" 2>"$work/size.err"); then
        pass "image size"
        echo "image size: $bytes bytes (limit $REL_MAX_IMAGE_BYTES)"
    else
        miss "image size" "$(cat "$work/size.err")"
    fi

    # Key-file markers anywhere in the image, and the value of every credential variable that is
    # set in this environment. The variable is named, the value never printed.
    leaks=""
    if grep -rlqa -e '-----BEGIN [A-Z ]*PRIVATE KEY-----' "$mount_point" 2>/dev/null; then
        leaks="a private key"
    fi
    for variable in $REL_CREDENTIAL_VARIABLES; do
        value=${!variable:-}
        if [ ${#value} -ge 6 ] && grep -rlqaF -e "$value" "$mount_point" 2>/dev/null; then
            leaks="$leaks${leaks:+, }the value of $variable"
        fi
    done
    if [ -z "$leaks" ]; then pass "no credentials in the image"; else miss "no credentials in the image" "found $leaks"; fi

    if [ "$mode" = "release" ]; then
        image_details=$(codesign -dvv "$image" 2>&1 || true)
        if codesign --verify "$image" >/dev/null 2>&1 && printf '%s' "$image_details" | grep -q '^Authority=Developer ID Application:'; then
            pass "image signature"
        else
            miss "image signature" "the image is not signed with a Developer ID Application identity"
        fi
    fi
fi

# --- after stapling: tickets and Gatekeeper ------------------------------------------------------
if [ "$stapled" = "yes" ]; then
    if "$XCRUN" stapler validate "$app" >/dev/null 2>&1; then pass "app ticket"; else miss "app ticket" "no stapled notarization ticket on the app"; fi
    assessment=$("$SPCTL" --assess --type execute -vv "$app" 2>&1 || true)
    if printf '%s' "$assessment" | grep -q ': accepted' && printf '%s' "$assessment" | grep -q 'source=Notarized Developer ID'; then
        pass "Gatekeeper on the app"
    else
        miss "Gatekeeper on the app" "$(printf '%s' "$assessment" | tr '\n' ' ')"
    fi
    if [ -n "$image" ]; then
        if "$XCRUN" stapler validate "$image" >/dev/null 2>&1; then pass "image ticket"; else miss "image ticket" "no stapled notarization ticket on the image"; fi
        # The default assessment type is execute, which does not apply to a disk image.
        assessment=$("$SPCTL" --assess --type open --context context:primary-signature -vv "$image" 2>&1 || true)
        if printf '%s' "$assessment" | grep -q ': accepted' && printf '%s' "$assessment" | grep -q 'source=Notarized Developer ID'; then
            pass "Gatekeeper on the image"
        else
            miss "Gatekeeper on the image" "$(printf '%s' "$assessment" | tr '\n' ' ')"
        fi
    fi
fi

elapsed=$(( $(date +%s) - started ))
if [ -z "$failed_checks" ]; then
    echo "release check: passed ($mode mode) in $elapsed s"
else
    echo "release check: failed ($failed_checks) in $elapsed s"
    exit 1
fi
