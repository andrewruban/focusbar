# build-app.sh and make-dmg.sh (release-packaging AC-01, AC-07, AC-10, AC-14; ADR-0002): one real
# ad-hoc Release build and its image, made once per run by fixtures.sh.

. "$REPO_ROOT/scripts/release/lib.sh"
. "$TESTS_DIR/fixtures.sh"

test_the_test_build_is_signed_ad_hoc_with_the_hardened_runtime() {
    fixture_test_build
    assert_succeeds codesign --verify --strict --deep "$FIXTURE_APP"
    details=$(codesign -dvv "$FIXTURE_APP" 2>&1)
    assert_contains "$details" "Signature=adhoc"
    assert_contains "$details" "runtime" "the hardened runtime flag"
    assert_contains "$details" "Identifier=com.focusbar.app"
}

test_the_test_build_carries_exactly_the_declared_entitlements() {
    fixture_test_build
    entitlements_equal "$FIXTURE_APP" "$REPO_ROOT/App/FocusBar/FocusBar.entitlements" \
        || fail "signed entitlements differ from FocusBar.entitlements: $(codesign -d --entitlements - --xml "$FIXTURE_APP" 2>/dev/null)"
    assert_not_contains "$(codesign -d --entitlements - --xml "$FIXTURE_APP" 2>/dev/null)" "get-task-allow"
}

test_the_test_build_carries_the_source_version_and_the_commit_count() {
    fixture_test_build
    plist="$FIXTURE_APP/Contents/Info.plist"
    assert_eq "$(rel_marketing_version)" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
    assert_eq "$(cd "$REPO_ROOT" && rel_build_number)" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")"
}

test_the_test_build_is_universal() {
    fixture_test_build
    archs=$(lipo -archs "$FIXTURE_APP/Contents/MacOS/FocusBar")
    assert_contains "$archs" "arm64"
    assert_contains "$archs" "x86_64"
}

test_the_image_holds_the_app_the_applications_link_and_the_read_me() {
    fixture_test_build
    mount_point=$(mount_image "$FIXTURE_DMG")
    listing=$(ls -A "$mount_point" | grep -v '^\.' | sort | tr '\n' '|')
    assert_eq "Applications|Drag FocusBar onto Applications.txt|FocusBar.app|" "$listing"
    assert_eq "/Applications" "$(readlink "$mount_point/Applications")"
    readme=$(cat "$mount_point/Drag FocusBar onto Applications.txt")
    assert_contains "$readme" "Drag FocusBar onto the Applications folder"
    assert_contains "$readme" "Open at login needs FocusBar in Applications"
    assert_succeeds codesign --verify --strict --deep "$mount_point/FocusBar.app"
}

test_the_image_is_a_compressed_read_only_image() {
    fixture_test_build
    assert_contains "$(hdiutil imageinfo "$FIXTURE_DMG")" "Format: UDZO"
}

test_release_mode_refuses_to_start_without_an_identity() {
    unset RELEASE_SIGNING_IDENTITY RELEASE_TEAM_ID
    assert_fails "$REPO_ROOT/scripts/release/build-app.sh" --release
    assert_contains "$OUTPUT" "stopped at: signing"
    assert_not_contains "$OUTPUT" "app: "
}

test_release_mode_refuses_an_identity_the_keychain_does_not_hold() {
    export RELEASE_SIGNING_IDENTITY="Developer ID Application: Nobody (TEAM000000)" RELEASE_TEAM_ID=TEAM000000
    export SECURITY="$TESTS_DIR/stubs/security-no-identity"
    assert_fails "$REPO_ROOT/scripts/release/build-app.sh" --release
    assert_contains "$OUTPUT" "stopped at: signing"
    assert_contains "$OUTPUT" "missing, expired or revoked"
}

test_an_unknown_mode_is_refused() {
    assert_fails "$REPO_ROOT/scripts/release/build-app.sh" --ad-hoc
    assert_contains "$OUTPUT" "usage"
}
