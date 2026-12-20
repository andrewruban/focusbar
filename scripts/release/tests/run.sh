#!/bin/bash
# The release suite — `make test-release`, part of `make test` (release-packaging ADR-0006).
#
# Runs every `test_*` function defined in `scripts/release/tests/*_tests.sh`, each in its own
# subshell with `set -e`, so one failing case cannot hide another and a case that dies part-way
# counts as failed. A case's output is shown only when it fails. Give file stems to run a subset:
#
#   scripts/release/tests/run.sh            # every file
#   scripts/release/tests/run.sh lib check  # lib_tests.sh and check_tests.sh only
#
# Hand-rolled on purpose: the project takes no third-party dependencies (CLAUDE.md), and macOS's
# /bin/bash is 3.2, so nothing here uses associative arrays or `mapfile`.
#
# The suite never touches the Maintainer's keychain or its search list, never signs with a real
# identity, and never calls Apple or the release page host: those tools are reached through the
# `XCRUN`, `GH` and `SECURITY` variables, which cases point at the stand-ins in `stubs/`.

set -u

TESTS_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$TESTS_DIR/../../.." && pwd)
export TESTS_DIR REPO_ROOT

# Scratch space for one run, removed on exit whatever happened. Each case writes its temporary files
# under its own "$CASE_TMP"; build fixtures that later cases reuse live under "$SUITE_TMP/fixtures".
SUITE_TMP=$(mktemp -d "${TMPDIR:-/tmp}/focusbar-release-suite.XXXXXX")
export SUITE_TMP
# Detaches every image a case mounted under the scratch folder (fixtures.sh `mount_image`). Run after
# each case, not only at exit: macOS will not attach an image that is already attached, so a mount
# left behind by one case would make the next case's mount of the same fixture image fail.
detach_case_mounts() {
    for mount_point in "$SUITE_TMP"/mnt-*; do
        [ -d "$mount_point" ] || continue
        hdiutil detach -quiet -force "$mount_point" >/dev/null 2>&1
        rmdir "$mount_point" 2>/dev/null
    done
}
cleanup() {
    detach_case_mounts
    rm -rf "$SUITE_TMP"
}
trap cleanup EXIT

# shellcheck source=assert.sh
. "$TESTS_DIR/assert.sh"

if [ $# -gt 0 ]; then
    files=""
    for stem in "$@"; do files="$files $TESTS_DIR/${stem}_tests.sh"; done
else
    files=$(ls "$TESTS_DIR"/*_tests.sh)
fi

passed=0
failed=0
failed_names=""
started=$(date +%s)

for file in $files; do
    [ -f "$file" ] || { echo "no such test file: $file"; failed=$((failed + 1)); continue; }
    # List the file's cases without running anything: source it in a subshell and print the names.
    cases=$( . "$file"; declare -F | awk '{print $3}' | grep '^test_' )
    for case_name in $cases; do
        log="$SUITE_TMP/last-case.log"
        # Each case gets its own empty folder, so no case sees another's files.
        CASE_TMP=$(mktemp -d "$SUITE_TMP/case.XXXXXX")
        export CASE_TMP
        # Not `if ( … ); then`: inside an `if` condition bash ignores `set -e`, even in a subshell,
        # so a failing assertion would not end the case.
        ( set -e; . "$file"; "$case_name" ) >"$log" 2>&1
        status=$?
        detach_case_mounts
        if [ "$status" -eq 0 ]; then
            passed=$((passed + 1))
            echo "  ✓ $(basename "$file" _tests.sh): $case_name"
        else
            failed=$((failed + 1))
            failed_names="$failed_names $case_name"
            echo "  ✗ $(basename "$file" _tests.sh): $case_name"
            sed 's/^/      /' "$log"
        fi
    done
done

echo "release suite: $passed passed, $failed failed in $(( $(date +%s) - started )) s"
if [ "$failed" -gt 0 ]; then
    echo "failed:$failed_names"
    exit 1
fi
