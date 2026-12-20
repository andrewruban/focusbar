# test-build.sh — `make test-build`, the Maintainer's one command for a checked test build
# (release-packaging AC-06). The suite's fixture is made by this command, so its output is the
# fixture's log.

. "$REPO_ROOT/scripts/release/lib.sh"
. "$TESTS_DIR/fixtures.sh"

test_the_test_build_ends_with_a_checked_image_named_as_a_test_build() {
    fixture_test_build
    log=$(cat "$FIXTURE_LOG")
    assert_contains "$log" "release check: passed (test mode)"
    image=$(sed -n 's/^image: //p' "$FIXTURE_LOG" | tail -1)
    [ -f "$image" ] || fail "no image at [$image]"
    assert_contains "$(basename "$image")" "FocusBar-$(rel_marketing_version)-build$(cd "$REPO_ROOT" && rel_build_number)-TEST-BUILD-not-for-distribution.dmg"
}

test_the_test_build_reports_each_check_and_its_total_time() {
    fixture_test_build
    log=$(cat "$FIXTURE_LOG")
    assert_contains "$log" "✓ signature"
    assert_contains "$log" "✓ entitlements"
    assert_contains "$log" "✓ image contents"
    assert_contains "$log" "test build: done in"
}

test_the_test_build_says_it_is_not_for_distribution() {
    fixture_test_build
    log=$(cat "$FIXTURE_LOG")
    assert_contains "$log" "not for distribution"
    assert_contains "$log" "a signed release needs the Maintainer's Developer ID and notarization credentials"
}

test_the_make_target_runs_the_command() {
    assert_contains "$(make -C "$REPO_ROOT" -n test-build)" "scripts/release/test-build.sh"
}
