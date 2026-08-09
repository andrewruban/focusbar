#!/usr/bin/env bash
#
# collect-evidence.sh — gather a month's verifiable evidence for the FocusBar report.
#
# Usage:  ./scripts/reports/collect-evidence.sh YYYY-MM [FROM] [TO]
# Example:./scripts/reports/collect-evidence.sh 2026-08 v0.1.0 HEAD
#
# Automates Monthly Report Workflow steps 1–6 (ROADMAP.md):
#   1. commit list (FROM..TO)                → commit-list.txt
#   2. merged PRs in the month (needs `gh`)  → merged-prs.txt
#   3. CHANGELOG.md                          → manual — reminder printed at the end
#   4. per-area diffs + full patch           → diffs/{core,app,docs,devops,full}.diff
#   5. FocusCore tests (+coverage) and, when → test-results/
#      xcodebuild is available, app tests
#   6. GitHub Actions run list (needs `gh`)  → deployment-logs/gh-runs.txt
#
# FROM defaults to the nearest tag before TO (the previous release); TO defaults
# to HEAD. FROM is exclusive, per git range semantics.
#
# Unlike create-monthly-report.sh, generated evidence files ARE overwritten on
# re-run — collection is meant to be repeated until the month is tagged. The
# seeded report .md files are never touched. Test failures are recorded, not
# hidden, and do not abort the remaining steps.
#
set -euo pipefail

MONTH="${1:-}"
if [[ -z "$MONTH" ]]; then
  echo "usage: $0 YYYY-MM [FROM] [TO]" >&2
  exit 2
fi
if [[ ! "$MONTH" =~ ^[0-9]{4}-[0-9]{2}$ ]]; then
  echo "error: month must be YYYY-MM (got '$MONTH')" >&2
  exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
DIR="$ROOT/reports/$MONTH"
cd "$ROOT"

TO="${3:-HEAD}"

# Default FROM: the previous release tag — the nearest tag strictly before TO
# (skipping a tag on TO itself, so re-running on the month's own tag still
# yields the full month's range). Falls back to the root commit on a tagless repo.
if [[ -n "${2:-}" ]]; then
  FROM="$2"
elif git describe --tags --exact-match "$TO" >/dev/null 2>&1; then
  FROM="$(git describe --tags --abbrev=0 "$TO^" 2>/dev/null || git rev-list --max-parents=0 "$TO" | tail -1)"
else
  FROM="$(git describe --tags --abbrev=0 "$TO" 2>/dev/null || git rev-list --max-parents=0 "$TO" | tail -1)"
fi

echo "== collect-evidence: $MONTH  range: $FROM..$TO"

# Scaffold the month dir if needed (idempotent, never overwrites).
"$SCRIPT_DIR/create-monthly-report.sh" "$MONTH" >/dev/null
FAILURES=0

# -- 1. commit list ------------------------------------------------------------
{
  echo "# Commits $FROM..$TO — generated $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  git log --oneline "$FROM..$TO"
} > "$DIR/commit-list.txt"
echo "write $DIR/commit-list.txt ($(git rev-list --count "$FROM..$TO") commits)"

# -- 2. merged PRs -------------------------------------------------------------
if command -v gh >/dev/null 2>&1; then
  if gh pr list --state merged --search "merged:$MONTH" \
       --json number,title,mergedAt,url \
       --template '{{range .}}#{{.number}}  {{.mergedAt}}  {{.title}}  {{.url}}{{"\n"}}{{end}}' \
       > "$DIR/merged-prs.txt" 2>/dev/null; then
    echo "write $DIR/merged-prs.txt"
  else
    echo "skip  merged-prs.txt (gh pr list failed — not authenticated?)"
  fi
else
  echo "skip  merged-prs.txt (gh not installed)"
fi

# -- 4. diffs ------------------------------------------------------------------
diff_area() {
  local name="$1"; shift
  git diff "$FROM..$TO" -- "$@" > "$DIR/diffs/$name.diff"
  echo "write $DIR/diffs/$name.diff ($(grep -c '^diff --git' "$DIR/diffs/$name.diff" || true) files)"
}
# Per-area breakdowns only. `code.diff` and `full.diff` — the two ARCHIVED artifacts the report's
# §5/§10 link — are owned by create-monthly-report.sh (already run above), so they are not
# regenerated here with a different scope under the same names.
diff_area core   Packages/FocusCore
diff_area app    App project.yml
diff_area docs   docs CHANGELOG.md ROADMAP.md README.md CLAUDE.md
diff_area devops .github scripts Makefile

# -- 5. tests ------------------------------------------------------------------
CORE_LOG="$DIR/test-results/focuscore-swift-test.txt"
echo "run   FocusCore tests (swift test --enable-code-coverage)"
if swift test --package-path Packages/FocusCore --enable-code-coverage > "$CORE_LOG" 2>&1 \
   || make -C "$ROOT" test >> "$CORE_LOG" 2>&1; then
  echo "write $CORE_LOG (PASS)"
else
  echo "write $CORE_LOG (FAIL — see log)"; FAILURES=1
fi
CODECOV_JSON="Packages/FocusCore/.build/debug/codecov/FocusCore.json"
if [[ -f "$CODECOV_JSON" ]]; then
  cp "$CODECOV_JSON" "$DIR/test-results/focuscore-codecov.json"
  echo "write $DIR/test-results/focuscore-codecov.json"
fi

if command -v xcodebuild >/dev/null 2>&1 && xcodebuild -version >/dev/null 2>&1; then
  if [[ ! -d FocusBar.xcodeproj ]] && command -v xcodegen >/dev/null 2>&1; then
    xcodegen generate >/dev/null
  fi
  if [[ -d FocusBar.xcodeproj ]]; then
    APP_LOG="$DIR/test-results/xcodebuild-test.log"
    XCRESULT="$DIR/test-results/FocusBar.xcresult"
    rm -rf "$XCRESULT"
    echo "run   app tests (xcodebuild test -scheme FocusBar)"
    if xcodebuild test -project FocusBar.xcodeproj -scheme FocusBar \
         -destination 'platform=macOS' -resultBundlePath "$XCRESULT" \
         > "$APP_LOG" 2>&1; then
      echo "write $APP_LOG (PASS)"
    else
      echo "write $APP_LOG (FAIL — see log)"; FAILURES=1
    fi
  else
    echo "skip  app tests (no FocusBar.xcodeproj and xcodegen not installed)"
  fi
else
  echo "skip  app tests (xcodebuild unavailable — full Xcode required)"
fi

# -- 6. CI / deployment logs ---------------------------------------------------
if command -v gh >/dev/null 2>&1; then
  if gh run list --limit 30 > "$DIR/deployment-logs/gh-runs.txt" 2>/dev/null; then
    echo "write $DIR/deployment-logs/gh-runs.txt"
  else
    echo "skip  gh-runs.txt (gh run list failed — no workflows yet or not authenticated)"
  fi
else
  echo "skip  gh-runs.txt (gh not installed)"
fi

echo
echo "== done. Manual steps remaining (docs/conventions/monthly-reports.md):"
echo "   - update CHANGELOG.md (Added / Changed / Fixed / Removed)"
echo "   - fill reports/$MONTH/exports/full-report.md — §5 coverage numbers from diffs/stat.txt"
echo "   - fill reports/$MONTH/15-patch.md — stat table + notable hunks"
echo "   - §8 must state what was run against the REAL app vs what was deferred, with the reason"
if [[ "$FAILURES" -ne 0 ]]; then
  echo "   ⚠ some test runs FAILED — logs in $DIR/test-results/ record the real state"
  exit 1
fi
