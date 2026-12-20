# Shared functions for FocusBar's release scripts (release-packaging ADR-0001, ADR-0004).
#
# Sourced, never run. Every release script sources this file and runs with `set -euo pipefail`.
# macOS's /bin/bash is 3.2: nothing here uses associative arrays, `mapfile` or `${var,,}`.
#
# Nothing in this file, or in a script that sources it, prints a credential: credentials arrive as
# environment variables or live in a keychain, and are passed to tools as arguments or files, never
# echoed. Shell tracing (`set -x`) is never turned on in a release script —
# `ReleaseWorkflowTests` fails the gate if one does.

# The repository root, from this file's own location, so scripts work from any directory.
REL_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)

# The bundle identifier every build must carry (spec AC-07, AC-11): changing it moves the sandbox
# container and strands every Engineer's data.
REL_BUNDLE_ID="com.focusbar.app"

rel_info() { echo "$*"; }

# Stops the release, naming the step that failed and why (spec AC-04). Exits the script.
rel_fail() { # step reason
    echo "✖ stopped at: $1 — $2" >&2
    exit 1
}

# Runs a command as a named step: announces it, and on failure stops naming it. The command prints
# its own reason (Apple's issue summaries for a rejected notarization, for one) before failing.
rel_step() { # name command...
    local name=$1
    shift
    echo "▶ $name"
    local status=0
    "$@" || status=$?
    if [ "$status" -ne 0 ]; then
        rel_fail "$name" "exit status $status"
    fi
}

# The app's version: the one `MARKETING_VERSION` line in project.yml, which must be three whole
# numbers (spec AC-03). Prints it; fails if there is not exactly one, or it has another form.
rel_marketing_version() { # [project.yml]
    local project=${1:-$REL_ROOT/project.yml}
    local lines count version
    lines=$(grep -E '^[[:space:]]*MARKETING_VERSION:' "$project" || true)
    count=$(printf '%s' "$lines" | grep -c . || true)
    if [ "$count" -ne 1 ]; then
        echo "project.yml must hold exactly one MARKETING_VERSION line, found $count" >&2
        return 1
    fi
    version=$(printf '%s\n' "$lines" | sed -E 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"?([^"[:space:]]*)"?[[:space:]]*$/\1/')
    if ! [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "MARKETING_VERSION \"$version\" is not three whole numbers (MAJOR.MINOR.PATCH)" >&2
        return 1
    fi
    echo "$version"
}

# A version tag is `v` and three whole numbers, nothing after them (CONTEXT "Version tag").
rel_check_tag() { # tag
    if ! [[ $1 =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "\"$1\" is not a version tag: a version tag is v and three whole numbers, like v1.0.0" >&2
        return 1
    fi
}

# The tag and the app agree only when they are the same characters once the tag's `v` is removed
# (spec AC-03): `v1.0` does not match 1.0.0.
rel_check_tag_matches() { # tag version
    rel_check_tag "$1" || return 1
    if [ "${1#v}" != "$2" ]; then
        echo "tag $1 says ${1#v}, but the app's version (MARKETING_VERSION in project.yml) is $2:" \
             "the release pull request must raise the app's version first" >&2
        return 1
    fi
}

# The build number: the count of commits in the history of HEAD (spec AC-14, ADR-0004). A later
# main-line commit has every earlier commit in its history plus itself, so its count is larger, and
# every build of one commit gets the same number. A shallow clone would count only what it fetched,
# so it is refused rather than allowed to produce a wrong, smaller number.
rel_build_number() {
    if [ "$(git rev-parse --is-shallow-repository)" = "true" ]; then
        echo "this is a shallow clone, so the commit count would be wrong: fetch the full history" \
             "(the workflow checks out with fetch-depth 0)" >&2
        return 1
    fi
    git rev-list --count HEAD
}
