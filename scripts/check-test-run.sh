#!/bin/bash
# Fails when an app-bundle test run crashed, even if xcodebuild itself reported success.
#
# Why this exists (session-flow review round 18, R18-G1): when a test case crashes the test host,
# xcodebuild restarts the runner, carries on, and can exit 0 with the result bundle saying
# "Passed" — the crashed case is simply missing (a mutation run recorded 601 of 602 cases, every
# one of the 508 tests passing). The per-test count cannot show that; the action log can: the
# restart is logged as "Restarting after unexpected exit, crash, or test timeout". That line
# appeared in that false pass and in none of the clean runs checked alongside it.
#
# Usage: scripts/check-test-run.sh <path/to/bundle.xcresult>
set -euo pipefail

bundle="${1:?usage: $0 <path/to/bundle.xcresult>}"
if [ ! -d "$bundle" ]; then
  echo "check-test-run: no result bundle at $bundle" >&2
  exit 1
fi

log="$(xcrun xcresulttool get log --type action --path "$bundle")"
if grep -q "Restarting after unexpected exit" <<<"$log"; then
  echo "check-test-run: the test host crashed or timed out and was restarted during this run —" >&2
  echo "  a crashed test case is missing from the results, so this run is a FAILURE even though" >&2
  echo "  xcodebuild reported success. Inspect the action log:" >&2
  echo "  xcrun xcresulttool get log --type action --path $bundle" >&2
  exit 1
fi
echo "check-test-run: no test-host restart in $bundle"
