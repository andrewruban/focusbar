# lib.sh — the version, the tag check, the build number and named steps
# (release-packaging AC-03, AC-04, AC-14; ADR-0004).

. "$REPO_ROOT/scripts/release/lib.sh"

# A throwaway git repository with N commits, made with a placeholder identity.
make_repo() { # dir commits
    mkdir -p "$1"
    git -C "$1" init -q
    local i=1
    while [ "$i" -le "$2" ]; do
        echo "$i" > "$1/file"
        git -C "$1" add file
        git -C "$1" -c user.name=suite -c user.email=suite@example.invalid commit -q -m "commit $i"
        i=$((i + 1))
    done
}

test_a_tag_of_three_whole_numbers_is_a_version_tag() {
    assert_succeeds rel_check_tag v1.0.0
    assert_succeeds rel_check_tag v12.3.45
}

test_other_tags_starting_with_v_are_not_version_tags() {
    for tag in v1.0 v1.0.0-rc1 1.0.0 v1.0.0.1 "v1.0.0 " va.b.c V1.0.0 ""; do
        assert_fails rel_check_tag "$tag"
        assert_contains "$OUTPUT" "not a version tag"
    done
}

test_a_tag_matching_the_version_passes() {
    assert_succeeds rel_check_tag_matches v1.0.0 1.0.0
}

test_a_mismatched_tag_names_both_numbers_and_the_release_pr() {
    assert_fails rel_check_tag_matches v1.0.0 0.6.0
    assert_contains "$OUTPUT" "v1.0.0"
    assert_contains "$OUTPUT" "0.6.0"
    assert_contains "$OUTPUT" "release pull request must raise the app's version first"
}

test_the_match_is_character_for_character() {
    assert_fails rel_check_tag_matches v1.0.0 1.0
    assert_fails rel_check_tag_matches v1.0.0 1.0.00
}

test_the_version_is_read_from_the_projects_one_marketing_version() {
    printf 'targets:\n  App:\n    settings:\n      base:\n        MARKETING_VERSION: "2.3.4"\n' > "$CASE_TMP/project.yml"
    assert_eq "2.3.4" "$(rel_marketing_version "$CASE_TMP/project.yml")"
}

test_the_repositorys_own_version_reads_back() {
    expected=$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([^"]*\)"\{0,1\} *$/\1/p' "$REPO_ROOT/project.yml")
    assert_eq "$expected" "$(rel_marketing_version)"
}

test_a_version_that_is_not_three_whole_numbers_is_refused() {
    printf '        MARKETING_VERSION: "1.0"\n' > "$CASE_TMP/project.yml"
    assert_fails rel_marketing_version "$CASE_TMP/project.yml"
    assert_contains "$OUTPUT" "three whole numbers"
}

test_two_marketing_versions_are_refused() {
    printf '        MARKETING_VERSION: "1.0.0"\n        MARKETING_VERSION: "1.0.1"\n' > "$CASE_TMP/project.yml"
    assert_fails rel_marketing_version "$CASE_TMP/project.yml"
    assert_contains "$OUTPUT" "exactly one MARKETING_VERSION"
}

test_the_build_number_is_the_commit_count() {
    make_repo "$CASE_TMP/repo" 3
    assert_eq "3" "$(cd "$CASE_TMP/repo" && rel_build_number)"
    assert_eq "$(git -C "$REPO_ROOT" rev-list --count HEAD)" "$(cd "$REPO_ROOT" && rel_build_number)"
}

test_a_later_commit_has_a_larger_build_number() {
    make_repo "$CASE_TMP/repo" 2
    first=$(cd "$CASE_TMP/repo" && rel_build_number)
    echo more >> "$CASE_TMP/repo/file"
    git -C "$CASE_TMP/repo" -c user.name=suite -c user.email=suite@example.invalid commit -q -am later
    second=$(cd "$CASE_TMP/repo" && rel_build_number)
    [ "$second" -gt "$first" ] || fail "second build number $second not greater than $first"
}

test_a_shallow_clone_is_refused() {
    make_repo "$CASE_TMP/repo" 3
    git clone -q --depth 1 "file://$CASE_TMP/repo" "$CASE_TMP/shallow"
    cd "$CASE_TMP/shallow"
    assert_fails rel_build_number
    assert_contains "$OUTPUT" "shallow"
}

test_a_named_step_announces_itself() {
    assert_succeeds rel_step "signing" true
    assert_contains "$OUTPUT" "▶ signing"
}

test_a_failing_named_step_stops_and_names_the_step() {
    assert_fails rel_step "notarizing the app" sh -c 'echo "Apple said no" >&2; exit 3'
    assert_contains "$OUTPUT" "Apple said no"
    assert_contains "$OUTPUT" "stopped at: notarizing the app"
}

test_a_signing_identity_listed_before_the_rest_of_the_listing_is_found() {
    export SECURITY="$TESTS_DIR/stubs/security-long-listing"
    ( set -o pipefail; rel_has_signing_identity "Developer ID Application: Test Maintainer (TEAM000000)" ) \
        || fail "a listed identity read as missing"
}

test_a_signing_identity_not_listed_is_not_found() {
    export SECURITY="$TESTS_DIR/stubs/security-long-listing"
    if ( set -o pipefail; rel_has_signing_identity "Developer ID Application: Someone Else (OTHER00000)" ); then
        fail "an identity that is not listed was found"
    fi
}

# A script the suite never runs end to end (setup-toolchain.sh runs only on the runner) is at least
# parsed by the macOS /bin/bash 3.2 every release script runs under.
test_every_release_script_parses() {
    for script in "$REPO_ROOT"/scripts/release/*.sh "$REPO_ROOT"/scripts/release/tests/*.sh; do
        /bin/bash -n "$script" 2> "$CASE_TMP/parse.log" || fail "$(basename "$script") does not parse: $(cat "$CASE_TMP/parse.log")"
    done
}
