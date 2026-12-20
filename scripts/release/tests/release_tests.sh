# release.sh — the signed release, end to end, for a tag (release-packaging AC-02, AC-03, AC-04,
# AC-05; ADR-0003). Apple, the Developer ID and the build are stand-ins (stubs/): the suite can
# check the order of the steps, where the release stops and what it prints, not Apple's verdict.

. "$REPO_ROOT/scripts/release/lib.sh"

RELEASE="$REPO_ROOT/scripts/release/release.sh"
TAG="v$(rel_marketing_version)"

# Every stand-in, and credentials that look real enough for release.sh to start. A case that wants
# Apple to answer otherwise exports NOTARY_STUB_STATUSES first (a `VAR=… with_stand_ins` prefix
# would be undone when the function returns).
with_stand_ins() {
    export STUB_LOG="$CASE_TMP/calls.log" NOTARY_STUB_COUNTER="$CASE_TMP/notary-count"
    export NOTARY_STUB_STATUSES=${NOTARY_STUB_STATUSES:-"Accepted Accepted"}
    export XCRUN="$TESTS_DIR/stubs/xcrun-notary" SECURITY="$TESTS_DIR/stubs/security-with-identity"
    export BUILD_APP="$TESTS_DIR/stubs/build-app" MAKE_DMG="$TESTS_DIR/stubs/make-dmg"
    export CHECK_RELEASE="$TESTS_DIR/stubs/check-release" RELEASE_OUT="$CASE_TMP/out"
    export RELEASE_SIGNING_IDENTITY="Developer ID Application: Test Maintainer (TEAM000000)" RELEASE_TEAM_ID=TEAM000000
    echo "fake key" > "$CASE_TMP/AuthKey.p8"
    export NOTARY_API_KEY_PATH="$CASE_TMP/AuthKey.p8" NOTARY_API_KEY_ID=KEYID12345 NOTARY_API_ISSUER_ID=issuer-uuid-0000-value
    : > "$STUB_LOG"
}

calls() { cat "$STUB_LOG"; }

test_a_tag_that_differs_from_the_version_stops_before_building() {
    with_stand_ins
    assert_fails "$RELEASE" v9.9.9
    assert_contains "$OUTPUT" "9.9.9"
    assert_contains "$OUTPUT" "$(rel_marketing_version)"
    assert_contains "$OUTPUT" "stopped at: checking the tag"
    assert_not_contains "$(calls)" "build-app"
}

test_a_malformed_tag_stops_before_building() {
    with_stand_ins
    assert_fails "$RELEASE" v1.0
    assert_contains "$OUTPUT" "not a version tag"
    assert_not_contains "$(calls)" "build-app"
}

test_no_developer_id_in_the_keychain_stops_at_signing() {
    with_stand_ins
    export SECURITY="$TESTS_DIR/stubs/security-no-identity"
    assert_fails "$RELEASE" "$TAG"
    assert_contains "$OUTPUT" "stopped at: signing"
    assert_not_contains "$(calls)" "build-app"
}

test_missing_identity_variables_stop_at_signing() {
    with_stand_ins
    unset RELEASE_SIGNING_IDENTITY
    assert_fails "$RELEASE" "$TAG"
    assert_contains "$OUTPUT" "stopped at: signing"
}

test_missing_notarization_credentials_stop_at_notarizing_the_app() {
    with_stand_ins
    unset NOTARY_API_KEY_PATH NOTARY_API_KEY_ID NOTARY_API_ISSUER_ID NOTARY_KEYCHAIN_PROFILE
    assert_fails "$RELEASE" "$TAG"
    assert_contains "$OUTPUT" "stopped at: notarizing the app"
    assert_not_contains "$(calls)" "build-app"
}

test_the_release_runs_its_steps_in_order() {
    with_stand_ins
    assert_succeeds "$RELEASE" "$TAG"
    order=$(calls | grep -E '^(build-app|check-release|make-dmg|xcrun notarytool submit|xcrun stapler staple)' \
        | sed -E 's/^(build-app|check-release|make-dmg|xcrun notarytool submit|xcrun stapler staple).*(--stapled)?.*$/\1/' | tr '\n' '|')
    assert_eq "build-app|check-release|xcrun notarytool submit|xcrun stapler staple|make-dmg|xcrun notarytool submit|xcrun stapler staple|check-release|" "$order"
    assert_contains "$(calls | grep '^build-app')" "--release"
    first_check=$(calls | grep '^check-release' | head -1)
    assert_contains "$first_check" "--mode release"
    assert_not_contains "$first_check" "--stapled"
    last_check=$(calls | grep '^check-release' | tail -1)
    assert_contains "$last_check" "--stapled"
    assert_contains "$last_check" "--image"
    assert_contains "$(calls | grep '^make-dmg')" "--sign Developer ID Application: Test Maintainer (TEAM000000)"
}

test_the_checksum_and_toolchain_are_written_after_the_stapled_check() {
    with_stand_ins
    assert_succeeds "$RELEASE" "$TAG"
    image="$RELEASE_OUT/FocusBar-$(rel_marketing_version).dmg"
    [ -f "$image" ] || fail "no image at $image"
    expected=$(shasum -a 256 "$image" | awk '{print $1}')
    assert_contains "$(cat "$image.sha256")" "$expected"
    toolchain=$(cat "$RELEASE_OUT/toolchain.txt")
    assert_contains "$toolchain" "Xcode"
    assert_contains "$toolchain" "commit $(git -C "$REPO_ROOT" rev-parse HEAD)"
    assert_contains "$toolchain" "build number $(cd "$REPO_ROOT" && rel_build_number)"
}

test_a_rejected_app_stops_with_apples_issues_and_makes_no_image() {
    export NOTARY_STUB_STATUSES="Invalid"
    with_stand_ins
    assert_fails "$RELEASE" "$TAG"
    assert_contains "$OUTPUT" "stopped at: notarizing the app"
    assert_contains "$OUTPUT" "The signature does not include a secure timestamp."
    assert_not_contains "$(calls)" "make-dmg"
    [ ! -e "$RELEASE_OUT/toolchain.txt" ] || fail "toolchain written after a rejection"
}

test_a_rejected_image_stops_at_the_image_and_writes_no_checksum() {
    export NOTARY_STUB_STATUSES="Accepted Invalid"
    with_stand_ins
    assert_fails "$RELEASE" "$TAG"
    assert_contains "$OUTPUT" "stopped at: notarizing the disk image"
    [ ! -e "$RELEASE_OUT/FocusBar-$(rel_marketing_version).dmg.sha256" ] || fail "checksum written after a rejection"
}

test_a_failing_stapled_check_writes_no_checksum() {
    with_stand_ins
    export CHECK_STUB_FAIL_ON="--stapled"
    assert_fails "$RELEASE" "$TAG"
    assert_contains "$OUTPUT" "stopped at: release check after stapling"
    [ ! -e "$RELEASE_OUT/FocusBar-$(rel_marketing_version).dmg.sha256" ] || fail "checksum written after a failed check"
}

test_no_credential_value_is_printed() {
    with_stand_ins
    export NOTARY_STUB_STATUSES="Invalid"
    "$RELEASE" "$TAG" > "$CASE_TMP/out.log" 2>&1 || true
    with_stand_ins
    "$RELEASE" "$TAG" >> "$CASE_TMP/out.log" 2>&1 || true
    output=$(cat "$CASE_TMP/out.log")
    assert_not_contains "$output" "KEYID12345"
    assert_not_contains "$output" "issuer-uuid-0000-value"
    assert_not_contains "$output" "fake key"
}

test_a_keychain_profile_is_used_when_set() {
    with_stand_ins
    unset NOTARY_API_KEY_PATH NOTARY_API_KEY_ID NOTARY_API_ISSUER_ID
    export NOTARY_KEYCHAIN_PROFILE=focusbar-notary
    assert_succeeds "$RELEASE" "$TAG"
    assert_contains "$(calls | grep 'notarytool submit' | head -1)" "--keychain-profile focusbar-notary"
}

test_an_identity_listed_before_the_rest_of_the_listing_is_found() {
    with_stand_ins
    export SECURITY="$TESTS_DIR/stubs/security-long-listing"
    assert_succeeds "$RELEASE" "$TAG"
    assert_contains "$OUTPUT" "▶ building and signing"
}
