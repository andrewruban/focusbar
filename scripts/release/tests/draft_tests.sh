# draft-release.sh and ci-keychain.sh (release-packaging AC-02, AC-05; sad.md §6 re-run branch, §8
# credentials). The release page host and the keychain are stand-ins (stubs/gh,
# stubs/security-recording): the suite never touches a real keychain or calls the host.

. "$REPO_ROOT/scripts/release/lib.sh"

DRAFT="$REPO_ROOT/scripts/release/draft-release.sh"
KEYCHAIN="$REPO_ROOT/scripts/release/ci-keychain.sh"
VERSION=$(rel_marketing_version)
TAG="v$VERSION"

release_files() {
    mkdir -p "$CASE_TMP/out"
    echo image > "$CASE_TMP/out/FocusBar-$VERSION.dmg"
    echo "abc  FocusBar-$VERSION.dmg" > "$CASE_TMP/out/FocusBar-$VERSION.dmg.sha256"
    echo toolchain > "$CASE_TMP/out/toolchain.txt"
    export STUB_LOG="$CASE_TMP/calls.log" GH="$TESTS_DIR/stubs/gh"
    : > "$STUB_LOG"
}

test_with_no_release_the_draft_is_created_with_the_three_files() {
    release_files
    export GH_STUB_STATE=none
    assert_succeeds "$DRAFT" "$TAG" "$CASE_TMP/out"
    create=$(grep '^gh release create' "$STUB_LOG")
    assert_contains "$create" "$TAG"
    assert_contains "$create" "--draft"
    assert_contains "$create" "--verify-tag"
    assert_contains "$create" "FocusBar-$VERSION.dmg"
    assert_contains "$create" "FocusBar-$VERSION.dmg.sha256"
    assert_contains "$create" "toolchain.txt"
    assert_not_contains "$(cat "$STUB_LOG")" "release delete"
}

test_an_earlier_draft_for_the_tag_is_replaced() {
    release_files
    export GH_STUB_STATE=draft
    assert_succeeds "$DRAFT" "$TAG" "$CASE_TMP/out"
    order=$(grep -oE '^gh release (view|delete|create)' "$STUB_LOG" | tr '\n' '|')
    assert_eq "gh release view|gh release delete|gh release create|" "$order"
    assert_not_contains "$(grep '^gh release delete' "$STUB_LOG")" "--cleanup-tag" "the tag must stay"
}

test_a_published_release_stops_and_changes_nothing() {
    release_files
    export GH_STUB_STATE=published
    assert_fails "$DRAFT" "$TAG" "$CASE_TMP/out"
    assert_contains "$OUTPUT" "stopped at: creating the draft"
    assert_contains "$OUTPUT" "already published"
    assert_not_contains "$(cat "$STUB_LOG")" "release delete"
    assert_not_contains "$(cat "$STUB_LOG")" "release create"
}

test_a_missing_file_stops_before_touching_the_host() {
    release_files
    rm "$CASE_TMP/out/toolchain.txt"
    assert_fails "$DRAFT" "$TAG" "$CASE_TMP/out"
    assert_contains "$OUTPUT" "toolchain.txt"
    [ ! -s "$STUB_LOG" ] || fail "the host was called: $(cat "$STUB_LOG")"
}

keychain_env() {
    export STUB_LOG="$CASE_TMP/calls.log" SECURITY="$TESTS_DIR/stubs/security-recording"
    export SECURITY_STUB_LIST="$CASE_TMP/search-list" RUNNER_TEMP="$CASE_TMP/runner"
    mkdir -p "$RUNNER_TEMP"
    printf '    "/Users/runner/Library/Keychains/login.keychain-db"\n' > "$SECURITY_STUB_LIST"
    export DEVELOPER_ID_P12_BASE64=$(printf 'not-a-real-p12' | base64)
    export DEVELOPER_ID_P12_PASSWORD="p12-password-value" KEYCHAIN_PASSWORD="keychain-password-value"
    export NOTARY_API_KEY_P8_BASE64=$(printf 'not-a-real-key' | base64)
    : > "$STUB_LOG"
}

test_setup_makes_a_temporary_keychain_with_the_identity_first_in_the_list() {
    keychain_env
    assert_succeeds "$KEYCHAIN" setup
    calls=$(cat "$STUB_LOG")
    keychain="$RUNNER_TEMP/focusbar-release.keychain-db"
    assert_contains "$calls" "security create-keychain -p keychain-password-value $keychain"
    assert_contains "$calls" "security unlock-keychain -p keychain-password-value $keychain"
    assert_contains "$calls" "security import"
    assert_contains "$calls" "-k $keychain"
    assert_contains "$calls" "security set-key-partition-list"
    assert_contains "$(head -1 "$SECURITY_STUB_LIST")" "$keychain"
    assert_contains "$(cat "$SECURITY_STUB_LIST")" "login.keychain-db"
    [ -z "$(ls "$RUNNER_TEMP" | grep -i p12)" ] || fail "the decoded certificate was left behind"
    assert_contains "$OUTPUT" "NOTARY_API_KEY_PATH=$RUNNER_TEMP/focusbar-notary-key.p8"
    assert_eq "not-a-real-key" "$(cat "$RUNNER_TEMP/focusbar-notary-key.p8")"
}

test_setup_prints_no_secret() {
    keychain_env
    "$KEYCHAIN" setup > "$CASE_TMP/out.log" 2>&1
    "$KEYCHAIN" teardown >> "$CASE_TMP/out.log" 2>&1
    output=$(cat "$CASE_TMP/out.log")
    assert_not_contains "$output" "p12-password-value"
    assert_not_contains "$output" "keychain-password-value"
    assert_not_contains "$output" "$DEVELOPER_ID_P12_BASE64"
    assert_not_contains "$output" "not-a-real-key"
}

test_setup_without_the_certificate_stops_at_signing_naming_the_variable() {
    keychain_env
    unset DEVELOPER_ID_P12_BASE64
    assert_fails "$KEYCHAIN" setup
    assert_contains "$OUTPUT" "stopped at: signing"
    assert_contains "$OUTPUT" "DEVELOPER_ID_P12_BASE64"
    assert_not_contains "$(cat "$STUB_LOG")" "create-keychain"
}

test_teardown_deletes_the_keychain_and_restores_the_list() {
    keychain_env
    "$KEYCHAIN" setup >/dev/null 2>&1
    assert_succeeds "$KEYCHAIN" teardown
    assert_contains "$(cat "$STUB_LOG")" "security delete-keychain $RUNNER_TEMP/focusbar-release.keychain-db"
    assert_eq '    "/Users/runner/Library/Keychains/login.keychain-db"' "$(cat "$SECURITY_STUB_LIST")"
    [ ! -e "$RUNNER_TEMP/focusbar-notary-key.p8" ] || fail "the notarization key was left behind"
}

test_teardown_with_nothing_set_up_succeeds() {
    keychain_env
    assert_succeeds "$KEYCHAIN" teardown
}

test_setup_outside_the_runner_refuses_and_changes_nothing() {
    keychain_env
    unset RUNNER_TEMP
    assert_fails "$KEYCHAIN" setup
    assert_contains "$OUTPUT" "RUNNER_TEMP"
    [ ! -s "$STUB_LOG" ] || fail "security was called: $(cat "$STUB_LOG")"
}
