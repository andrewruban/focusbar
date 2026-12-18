#!/bin/bash
# Fails when the test host was RESTARTED during an app-bundle run — a crash, an exit or a timeout
# mid-run — even if xcodebuild itself reported success. (Scoped, session-flow review round 19,
# R19-G1: this said it caught any crashed run.)
#
# Why this exists (session-flow review round 18, R18-G1): when a test case crashes the test host,
# xcodebuild restarts the runner, carries on, and can exit 0 with the result bundle saying
# "Passed" — the crashed case is simply missing (a mutation run recorded 601 of 602 cases, every
# one of the 508 tests passing). The per-test count cannot show that; the action log can: the
# restart is logged as "Restarting after unexpected exit, crash, or test timeout". That line
# appeared in that false pass and in none of the clean runs checked alongside it.
#
# What runs have shown (round 19): it caught every exit-0 false pass of a crashing mutant (6 of 7
# runs of one produced one, one of them missing two cases), and a crash in the last test, in a
# parameterised case, in a `deinit` or a `defer`, an `exit(0)`, and a `.timeLimit` overrun all
# fail the gate. NOT caught: a crash at test-host teardown (an `atexit` handler that aborts) —
# no case is lost and no restart is logged; nothing in the app registers exit handlers today.
# Every crashed run above came from the development machine's Xcode. On the CI runner this has only
# seen a clean run (2026-12-17, Xcode 26.6 build 17F113 — the same build as the development
# machine's that day), and it reported no restart. A crashed run has never been checked there: if a
# runner Xcode words the restart differently, this check passes silently.
#
# Fails closed on a missing or unreadable bundle.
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
