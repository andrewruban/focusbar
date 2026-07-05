#!/usr/bin/env bash
#
# create-monthly-report.sh — scaffold a monthly technical report for FocusBar.
#
# Usage:  ./scripts/reports/create-monthly-report.sh YYYY-MM
# Example:./scripts/reports/create-monthly-report.sh 2026-07
#
# Creates reports/<YYYY-MM>/ with the 15 numbered files + work-log.md, each
# pre-seeded with a title header and a checklist, plus the evidence subfolders.
# Idempotent: existing files are never overwritten.
#
set -euo pipefail

MONTH="${1:-}"
if [[ -z "$MONTH" ]]; then
  echo "usage: $0 YYYY-MM" >&2
  exit 2
fi
if [[ ! "$MONTH" =~ ^[0-9]{4}-[0-9]{2}$ ]]; then
  echo "error: month must be YYYY-MM (got '$MONTH')" >&2
  exit 2
fi

# Resolve repo root from this script's location (scripts/reports/).
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
DIR="$ROOT/reports/$MONTH"

mkdir -p "$DIR"/{diffs,test-results,deployment-logs,diagrams,exports}

# seed <filename> <title> <checklist-items...>
seed() {
  local file="$DIR/$1"; shift
  local title="$1"; shift
  if [[ -e "$file" ]]; then
    echo "skip  $file (exists)"
    return
  fi
  {
    echo "# $title — $MONTH"
    echo
    echo "> Status: DRAFT · Version: vX.Y.Z · Fill before tagging the release."
    echo
    echo "## Checklist"
    echo
    for item in "$@"; do
      echo "- [ ] $item"
    done
    echo
    echo "## Content"
    echo
    echo "<!-- Write the section here. -->"
  } > "$file"
  echo "write $file"
}

seed 00-executive-summary.md   "Executive Summary" \
  "Version released + release tag" "Problem solved this month" \
  "Main changes (bullets)" "Result achieved" "What can be verified by hand" \
  "Link to release tag / DMG" "Proof-of-work artifacts list"

seed 01-product-goal.md        "Product Goal" \
  "Business goal" "User problem" "Expected result" "Done criteria" \
  "In scope" "Out of scope" "Why these tasks this month"

seed 02-feature-overview.md    "Feature Overview" \
  "Feature list" "User stories" "Acceptance criteria" \
  "Before/after behavior" "Limitations" "Usage examples" "User impact"

seed 03-core-changes.md        "Core (FocusCore) Changes" \
  "New/changed engine API (if any)" "Business logic" "Validation" \
  "Error handling" "Integration points" "Breaking changes"

seed 04-app-changes.md         "App (SwiftUI / Menu Bar) Changes" \
  "New views/screens" "Menu-bar / popover changes" "Controls & forms" \
  "Loading/empty/error states" "Accessibility improvements" "UX improvements"

seed 05-persistence-changes.md "Persistence (SwiftData) Changes" \
  "New models/fields" "Migrations (up/down)" "Indexes" "Seed data" \
  "Relationship changes" "ERD diagram (diagrams/)" "Rollback plan" "Impact on existing data"

seed 06-devops-infrastructure.md "DevOps / Infrastructure" \
  "XcodeGen / project changes" "GitHub Actions pipeline" "Code signing" \
  "Notarization" "DMG / appcast" "Healthchecks / smoke" "Deployment commands" "Rollback commands"

seed 07-testing-qa.md          "Testing / QA" \
  "Unit tests" "Integration tests" "Engine property/fuzz tests" \
  "Smoke tests after build" "Regression checklist" "Coverage" \
  "Known test gaps" "Test-results location (test-results/)"

seed 08-security-reliability.md "Security / Reliability" \
  "Validation & guards" "Sandbox / entitlements" "Dependency updates" \
  "Reliability improvements (N1 restore)" "Backup / data-reset" "Known risks" "Future improvements"

seed 09-code-changes.md        "Code Changes (annotated git diff)" \
  "diffs/ generated per area (git diff <last-tag>..HEAD)" \
  "Annotate notable hunks with file:line" "Explain what changed and why" \
  "Link commits / PRs"

seed 10-technical-decisions.md "Technical Decisions (ADR-style)" \
  "Decision(s) made" "Why this approach" "Alternatives considered" \
  "Trade-offs" "Consequences for future work"

seed 11-known-issues.md        "Known Issues" \
  "Unresolved items" "Current limitations" "Known bugs" "Tech debt introduced" \
  "Workarounds" "Priority per issue"

seed 12-next-month-roadmap.md  "Next-Month Roadmap" \
  "Planned features" "Tech debt" "DevOps tasks" "Testing tasks" \
  "Documentation tasks" "Expected release version" "Expected risks" "Dependencies / blockers"

seed 13-release-notes.md       "Release Notes" \
  "Version number" "Release date" "Added" "Changed" "Fixed" "Removed" \
  "Migration notes" "Deployment notes" "Rollback plan"

seed 14-evidence-index.md      "Evidence Index" \
  "Branch(es)" "Merged PRs" "Commit range" "Release tag" \
  "Diffs (diffs/)" "Test results (test-results/)" "Deployment logs (deployment-logs/)" \
  "Migration files" "Docs updated" "Diagrams (diagrams/)"

seed work-log.md               "Work Log" \
  "Week 1: Done / Problems / Decisions / Commits" \
  "Week 2: Done / Problems / Decisions / Commits" \
  "Week 3: Done / Problems / Decisions / Commits" \
  "Week 4: Done / Problems / Decisions / Commits"

# 15-patch.md — the single consolidated patch file for the month.
# Holds the actual code changes as an embedded git diff (fenced ```diff block).
PATCH_FILE="$DIR/15-patch.md"
if [[ -e "$PATCH_FILE" ]]; then
  echo "skip  $PATCH_FILE (exists)"
else
  cat > "$PATCH_FILE" <<EOF
# Code Patch — $MONTH

> Status: DRAFT · Version: vX.Y.Z · The full month's code changes as a single patch.

## How to (re)generate

Replace \`<prev-tag>\` with the previous month's release tag (or the first commit
of the month), and \`<this-tag>\` with this month's tag:

\`\`\`bash
# Human-readable unified diff, embedded below:
git diff <prev-tag>..<this-tag> > reports/$MONTH/diffs/full.diff

# Mailbox-format patch series (one commit per patch), for archival / re-apply:
git format-patch <prev-tag>..<this-tag> -o reports/$MONTH/diffs/
\`\`\`

Then paste the contents of \`diffs/full.diff\` into the block below.

## Patch

\`\`\`diff
<!-- paste: git diff <prev-tag>..<this-tag> -->
\`\`\`

## Notes

<!-- Call out the most important hunks: what changed, where (file:line), and why. -->
EOF
  echo "write $PATCH_FILE"
fi

echo
echo "done: reports/$MONTH/ scaffolded."
