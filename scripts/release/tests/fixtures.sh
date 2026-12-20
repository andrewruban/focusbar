# Shared fixtures for the release suite: one real ad-hoc test build and its disk image, made once
# per suite run and reused by every case that needs them. Cases never change the fixture: a case
# that needs a broken build copies it into its own "$CASE_TMP" first.

FIXTURE_DIR="$SUITE_TMP/fixtures"

# Builds the fixture if this run has not yet, through `make test-build`'s own script, and sets
# FIXTURE_APP, FIXTURE_DMG and FIXTURE_LOG (that command's whole output).
fixture_test_build() {
    FIXTURE_APP="$FIXTURE_DIR/FocusBar.app"
    FIXTURE_DMG="$FIXTURE_DIR/FocusBar-test.dmg"
    FIXTURE_LOG="$FIXTURE_DIR/test-build.log"
    if [ -f "$FIXTURE_DIR/.done" ]; then
        return 0
    fi
    mkdir -p "$FIXTURE_DIR"
    TEST_BUILD_OUT="$FIXTURE_DIR/out" "$REPO_ROOT/scripts/release/test-build.sh" > "$FIXTURE_LOG" 2>&1 \
        || fail "test-build.sh failed: $(tail -20 "$FIXTURE_LOG")"
    local built image
    built=$(sed -n 's/^app: //p' "$FIXTURE_LOG" | tail -1)
    image=$(sed -n 's/^image: //p' "$FIXTURE_LOG" | tail -1)
    [ -d "$built" ] && [ -f "$image" ] || fail "test-build.sh named no app or image"
    ditto "$built" "$FIXTURE_APP"
    cp "$image" "$FIXTURE_DMG"
    touch "$FIXTURE_DIR/.done"
}

# Mounts an image read-only under the suite's scratch folder and prints the mount point. The
# runner's exit trap detaches anything left mounted there.
mount_image() { # image
    local mount_point
    mount_point=$(mktemp -d "$SUITE_TMP/mnt-XXXXXX")
    hdiutil attach -readonly -nobrowse -noautoopen -quiet -mountpoint "$mount_point" "$1"
    echo "$mount_point"
}

# The signed entitlements of an app, compared with a property list file: exit 0 when equal as
# property lists (key order and formatting ignored).
entitlements_equal() { # app expected.plist
    codesign -d --entitlements - --xml "$1" 2>/dev/null > "$CASE_TMP/signed-entitlements.plist"
    /usr/bin/python3 -I -c '
import plistlib, sys
signed = open(sys.argv[1], "rb").read()
actual = plistlib.loads(signed) if signed.strip() else {}
sys.exit(0 if actual == plistlib.load(open(sys.argv[2], "rb")) else 1)
' "$CASE_TMP/signed-entitlements.plist" "$2"
}
