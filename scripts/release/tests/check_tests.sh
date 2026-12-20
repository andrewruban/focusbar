# check-release.sh — the release check (release-packaging AC-07, AC-01, AC-11, AC-12; sad.md §10
# "Nothing unchecked ships"). It must pass the good test build, and fail — naming the check — on
# every break the spec names. Broken copies are made from the fixture with `ditto`, changed, and
# re-signed ad hoc with the hardened runtime, so each fails one check rather than the signature.

. "$REPO_ROOT/scripts/release/lib.sh"
. "$TESTS_DIR/fixtures.sh"

CHECK="$REPO_ROOT/scripts/release/check-release.sh"
DECLARED="$REPO_ROOT/App/FocusBar/FocusBar.entitlements"

expected_version() { rel_marketing_version; }
expected_build() { (cd "$REPO_ROOT" && rel_build_number); }

check_app() { # mode app [extra args]
    local mode=$1 app=$2
    shift 2
    "$CHECK" --mode "$mode" --version "$(expected_version)" --build "$(expected_build)" --app "$app" "$@"
}

# A copy of the fixture app, changed by a command run in its Contents folder, then re-signed ad hoc
# with the given entitlements (the declared ones by default).
broken_copy() { # name entitlements-plist command...
    local copy="$CASE_TMP/$1/FocusBar.app" entitlements=$2
    shift 2
    ditto "$FIXTURE_APP" "$copy"
    (cd "$copy/Contents" && "$@")
    codesign --force --sign - --options runtime --entitlements "$entitlements" "$copy" 2>/dev/null
    echo "$copy"
}

entitlements_file() { # name xml-body
    local file="$CASE_TMP/$1.plist"
    printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0"><dict>%s</dict></plist>\n' "$2" > "$file"
    echo "$file"
}

test_the_good_test_build_passes_every_check() {
    fixture_test_build
    assert_succeeds check_app test "$FIXTURE_APP" --image "$FIXTURE_DMG"
    for name in "signature" "App Sandbox" "entitlements" "bundle identifier" "icon" "version" \
                "build number" "image contents" "image size" "no credentials in the image"; do
        assert_contains "$OUTPUT" "✓ $name"
    done
    assert_contains "$OUTPUT" "release check: passed"
    assert_contains "$OUTPUT" "image size:"
    assert_contains "$OUTPUT" " s" "its own timing"
}

test_the_check_reads_the_app_inside_the_image_alone() {
    fixture_test_build
    "$CHECK" --mode test --version "$(expected_version)" --build "$(expected_build)" --image "$FIXTURE_DMG" > "$CASE_TMP/out" 2>&1 \
        || fail "image-only check failed: $(cat "$CASE_TMP/out")"
    assert_contains "$(cat "$CASE_TMP/out")" "✓ signature"
}

test_an_unsigned_app_fails_the_signature_check() {
    fixture_test_build
    copy="$CASE_TMP/unsigned/FocusBar.app"
    ditto "$FIXTURE_APP" "$copy"
    codesign --remove-signature "$copy"
    assert_fails check_app test "$copy"
    assert_contains "$OUTPUT" "✗ signature"
    assert_contains "$OUTPUT" "release check: failed"
}

test_an_extra_entitlement_fails_naming_the_key() {
    fixture_test_build
    plist=$(entitlements_file extra '<key>com.apple.security.app-sandbox</key><true/><key>com.apple.security.network.client</key><true/>')
    copy=$(broken_copy extra "$plist" true)
    assert_fails check_app test "$copy"
    assert_contains "$OUTPUT" "✗ entitlements"
    assert_contains "$OUTPUT" "com.apple.security.network.client"
}

test_the_debugger_entitlement_fails() {
    fixture_test_build
    plist=$(entitlements_file debug '<key>com.apple.security.app-sandbox</key><true/><key>com.apple.security.get-task-allow</key><true/>')
    copy=$(broken_copy debug "$plist" true)
    assert_fails check_app test "$copy"
    assert_contains "$OUTPUT" "✗ entitlements"
    assert_contains "$OUTPUT" "com.apple.security.get-task-allow"
}

test_an_app_without_the_sandbox_fails() {
    fixture_test_build
    plist=$(entitlements_file none '')
    copy=$(broken_copy unsandboxed "$plist" true)
    assert_fails check_app test "$copy"
    assert_contains "$OUTPUT" "✗ App Sandbox"
}

test_another_bundle_identifier_fails() {
    fixture_test_build
    copy=$(broken_copy otherid "$DECLARED" /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier com.example.other' Info.plist)
    assert_fails check_app test "$copy"
    assert_contains "$OUTPUT" "✗ bundle identifier"
    assert_contains "$OUTPUT" "com.example.other"
}

test_an_app_without_its_icon_fails() {
    fixture_test_build
    copy=$(broken_copy noicon "$DECLARED" rm Resources/Assets.car)
    assert_fails check_app test "$copy"
    assert_contains "$OUTPUT" "✗ icon"
}

test_a_wrong_version_fails() {
    fixture_test_build
    copy=$(broken_copy version "$DECLARED" /usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 9.9.9' Info.plist)
    assert_fails check_app test "$copy"
    assert_contains "$OUTPUT" "✗ version"
    assert_contains "$OUTPUT" "9.9.9"
}

test_a_wrong_build_number_fails() {
    fixture_test_build
    copy=$(broken_copy build "$DECLARED" /usr/libexec/PlistBuddy -c 'Set :CFBundleVersion 1' Info.plist)
    assert_fails check_app test "$copy"
    assert_contains "$OUTPUT" "✗ build number"
}

test_an_ad_hoc_build_checked_as_a_release_fails_the_signature_check() {
    fixture_test_build
    assert_fails check_app release "$FIXTURE_APP"
    assert_contains "$OUTPUT" "✗ signature"
    assert_contains "$OUTPUT" "Developer ID"
}

test_an_image_without_the_applications_link_fails() {
    fixture_test_build
    mkdir -p "$CASE_TMP/stage"
    ditto "$FIXTURE_APP" "$CASE_TMP/stage/FocusBar.app"
    cp "$REPO_ROOT/scripts/release/dmg-read-me.txt" "$CASE_TMP/stage/Drag FocusBar onto Applications.txt"
    hdiutil create -quiet -volname FocusBar -srcfolder "$CASE_TMP/stage" -fs HFS+ -format UDZO "$CASE_TMP/nolink.dmg"
    assert_fails "$CHECK" --mode test --version "$(expected_version)" --build "$(expected_build)" --image "$CASE_TMP/nolink.dmg"
    assert_contains "$OUTPUT" "✗ image contents"
}

test_an_image_holding_a_private_key_fails() {
    fixture_test_build
    mkdir -p "$CASE_TMP/stage"
    ditto "$FIXTURE_APP" "$CASE_TMP/stage/FocusBar.app"
    ln -s /Applications "$CASE_TMP/stage/Applications"
    { echo "Drag FocusBar onto the Applications folder"; echo "-----BEGIN PRIVATE KEY-----"; } > "$CASE_TMP/stage/Drag FocusBar onto Applications.txt"
    hdiutil create -quiet -volname FocusBar -srcfolder "$CASE_TMP/stage" -fs HFS+ -format UDZO "$CASE_TMP/key.dmg"
    assert_fails "$CHECK" --mode test --version "$(expected_version)" --build "$(expected_build)" --image "$CASE_TMP/key.dmg"
    assert_contains "$OUTPUT" "✗ no credentials in the image"
}

test_an_image_holding_a_credential_value_fails_without_printing_it() {
    fixture_test_build
    mkdir -p "$CASE_TMP/stage"
    ditto "$FIXTURE_APP" "$CASE_TMP/stage/FocusBar.app"
    ln -s /Applications "$CASE_TMP/stage/Applications"
    { echo "Drag FocusBar onto the Applications folder"; echo "s3cr3t-issuer-value"; } > "$CASE_TMP/stage/Drag FocusBar onto Applications.txt"
    hdiutil create -quiet -volname FocusBar -srcfolder "$CASE_TMP/stage" -fs HFS+ -format UDZO "$CASE_TMP/value.dmg"
    export NOTARY_API_ISSUER_ID="s3cr3t-issuer-value"
    assert_fails "$CHECK" --mode test --version "$(expected_version)" --build "$(expected_build)" --image "$CASE_TMP/value.dmg"
    assert_contains "$OUTPUT" "✗ no credentials in the image"
    assert_contains "$OUTPUT" "NOTARY_API_ISSUER_ID"
    assert_not_contains "$OUTPUT" "s3cr3t-issuer-value"
}

test_the_size_check_fails_an_image_over_its_limit() {
    fixture_test_build
    assert_succeeds rel_image_size_ok "$FIXTURE_DMG" "$REL_MAX_IMAGE_BYTES"
    assert_fails rel_image_size_ok "$FIXTURE_DMG" 1000
    assert_contains "$OUTPUT" "over the limit"
}

test_the_size_limit_is_25_MB() {
    assert_eq "25000000" "$REL_MAX_IMAGE_BYTES"
}

test_stapled_mode_asks_for_tickets_and_both_assessments() {
    fixture_test_build
    export STUB_LOG="$CASE_TMP/calls.log"
    export XCRUN="$TESTS_DIR/stubs/record-and-succeed" SPCTL="$TESTS_DIR/stubs/record-and-succeed"
    assert_fails check_app release "$FIXTURE_APP" --image "$FIXTURE_DMG" --stapled
    calls=$(cat "$STUB_LOG")
    assert_contains "$calls" "stapler validate $FIXTURE_APP"
    assert_contains "$calls" "stapler validate $FIXTURE_DMG"
    assert_contains "$calls" "--assess --type execute"
    assert_contains "$calls" "--assess --type open --context context:primary-signature"
}

test_a_missing_argument_is_refused() {
    assert_fails "$CHECK" --mode test --version 1.0.0
    assert_contains "$OUTPUT" "usage"
}
