#!/bin/bash
# Pins the toolchain of a release-workflow job (release-packaging ADR-0005; sad.md §4, §7).
#
#   scripts/release/setup-toolchain.sh     # first step after checkout, in both release.yml jobs
#
# Both jobs run it before anything builds, so the app the release job signs is built with exactly
# the toolchain the gate job tested:
#
#   Xcode     selected by its exact path on the runner image through DEVELOPER_DIR, and refused
#             unless `xcodebuild -version` names that version. When the image drops it, this
#             fails until the pin below is raised — on purpose, so the toolchain never moves alone.
#   XcodeGen  the release's own zip, downloaded and checked against its SHA-256 sum before use, so
#             a package manager's "current version" never decides what generates the project.
#
# CI only: it writes DEVELOPER_DIR to $GITHUB_ENV and XcodeGen's folder to $GITHUB_PATH, which later
# steps of the job read. App/FocusBarTests/ReleaseWorkflowTests checks the pins below are present
# and that every job that builds runs this first.

set -euo pipefail
. "$(dirname "$0")/lib.sh"

XCODE_APP=/Applications/Xcode_26.6.app
XCODE_VERSION=26.6
XCODEGEN_VERSION=2.49.1
XCODEGEN_SHA256=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
XCODEGEN_URL="https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN_VERSION/xcodegen.zip"

# CI only. (No apostrophe inside these messages: bash 3.2 reads one inside `${…:?…}` as a quote.)
: "${RUNNER_TEMP:?setup-toolchain.sh runs on the release workflow runner only: RUNNER_TEMP is not set}"
: "${GITHUB_ENV:?GITHUB_ENV is not set}"
: "${GITHUB_PATH:?GITHUB_PATH is not set}"

echo "▶ selecting Xcode $XCODE_VERSION"
[ -d "$XCODE_APP" ] || rel_fail "toolchain" \
    "Xcode $XCODE_VERSION is not at $XCODE_APP on this runner image: raise the pin in setup-toolchain.sh"
export DEVELOPER_DIR="$XCODE_APP/Contents/Developer"
selected=$(xcodebuild -version | sed -n 1p)
[ "$selected" = "Xcode $XCODE_VERSION" ] || rel_fail "toolchain" \
    "$XCODE_APP reports \"$selected\", not Xcode $XCODE_VERSION"
echo "DEVELOPER_DIR=$DEVELOPER_DIR" >> "$GITHUB_ENV"
xcodebuild -version
swift --version 2>&1 | sed -n 1p

echo "▶ installing XcodeGen $XCODEGEN_VERSION"
dir="$RUNNER_TEMP/xcodegen-$XCODEGEN_VERSION"
rm -rf "$dir"
mkdir -p "$dir"
curl --fail --silent --show-error --location --retry 3 --output "$dir/xcodegen.zip" "$XCODEGEN_URL" \
    || rel_fail "toolchain" "could not download XcodeGen $XCODEGEN_VERSION"
(cd "$dir" && echo "$XCODEGEN_SHA256  xcodegen.zip" | shasum -a 256 -c -) \
    || rel_fail "toolchain" "the XcodeGen $XCODEGEN_VERSION download does not match its SHA-256 sum"
unzip -q "$dir/xcodegen.zip" -d "$dir"
installed=$("$dir/xcodegen/bin/xcodegen" --version)
case "$installed" in
    *"$XCODEGEN_VERSION"*) ;;
    *) rel_fail "toolchain" "the downloaded XcodeGen reports \"$installed\", not $XCODEGEN_VERSION" ;;
esac
echo "$dir/xcodegen/bin" >> "$GITHUB_PATH"
echo "xcodegen $installed"
