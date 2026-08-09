#!/usr/bin/env bash
#
# create-monthly-report.sh — scaffold a month's report artifacts for FocusBar.
#
# Usage:  ./scripts/reports/create-monthly-report.sh YYYY-MM [FROM] [TO]
# Example:./scripts/reports/create-monthly-report.sh 2026-09 v0.2.0 HEAD
#
# Produces the canonical artifact set defined in docs/conventions/monthly-reports.md —
# the shape 2026-08 established:
#
#   reports/<M>/exports/full-report.md   the narrative record (11 sections)   [seeded once]
#   reports/<M>/15-patch.md              the patch map: stats + notable hunks [seeded once]
#   reports/<M>/work-log.md              weekly log + the dogfood window      [seeded once]
#   reports/<M>/diffs/code.diff          archived source diff                 [REGENERATED]
#   reports/<M>/diffs/full.diff          archived diff incl. docs             [REGENERATED]
#   reports/<M>/diffs/stat.txt           per-area stat table                  [REGENERATED]
#
# Prose files are seeded once and NEVER overwritten — re-running is safe and is the
# intended way to refresh the diffs as the month progresses. The diffs are always
# regenerated, because a stale archived diff is worse than none.
#
# FROM defaults to the previous release tag; TO defaults to HEAD. FROM is exclusive,
# per git range semantics. On a repo with no tags yet, FROM falls back to the root commit.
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
if [[ -n "${2:-}" ]]; then
  FROM="$2"
elif git describe --tags --exact-match "$TO" >/dev/null 2>&1; then
  FROM="$(git describe --tags --abbrev=0 "$TO^" 2>/dev/null || git rev-list --max-parents=0 "$TO" | tail -1)"
else
  FROM="$(git describe --tags --abbrev=0 "$TO" 2>/dev/null || git rev-list --max-parents=0 "$TO" | tail -1)"
fi

mkdir -p "$DIR"/{exports,diffs}

echo "== monthly report scaffold: $MONTH   range: $FROM..$TO"

# --- seed <path> — write only if absent; body arrives on stdin -----------------
seed() {
  local file="$1"
  if [[ -e "$file" ]]; then
    echo "skip  ${file#$ROOT/} (exists)"
    cat > /dev/null
    return
  fi
  cat > "$file"
  echo "write ${file#$ROOT/}"
}

# --- the report ---------------------------------------------------------------
seed "$DIR/exports/full-report.md" <<EOF
# FocusBar — Monthly Technical Report — $MONTH

> **Milestone:** \`vX.Y.Z\` — **"<name>"** · **Status:** <SHIPPED (merged + tagged) | REVIEWED, READY TO SHIP — not yet merged>
> **Feature:** \`<slug>\` · **Size:** <XS-XL> · **Surface:** \`<surface>\`
> **Head:** \`<sha>\` · **Feature range:** \`$FROM..<sha>\`
> This single file **is** the month's report — narrative + the curated key source code inline.

---

## 1. Executive summary

<!-- Someone who missed the month understands what shipped and how it's proven, in under a minute.
     Lead with what changed for the user, then: how it's proven, the review verdict, the NFR headline. -->

---

## 2. Product goal & the problem

<!-- Why THIS month, and what breaks downstream if it doesn't land. State the committed approach
     and the constraint that shaped it. -->

---

## 3. Feature overview — acceptance criteria delivered

<!-- A table: every AC -> the outcome -> where it lives in code. Every AC, not a selection. -->

| AC | Outcome | Where |
|----|---------|-------|
| **AC-01** | | |

---

## 4. Architecture & key decisions

<!-- Each ADR in one line of CONSEQUENCE, not a restated title. Include the module-boundary
     statement: what was NOT allowed to change, and confirmation it didn't. An ASCII diagram earns
     its place if the wiring is non-obvious. -->

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything.** This section embeds
> **<N> of the month's <M> changed source lines (~<P> %)** — the hunks that carry a decision.
> **The complete diff is archived**: [\`../diffs/code.diff\`](../diffs/code.diff) and
> [\`../diffs/full.diff\`](../diffs/full.diff), mapped in [\`../15-patch.md\`](../15-patch.md).

<!-- The heart of the report: REAL source with its doc comments intact, not summaries.
     Curation is fine; unrepresented CATEGORIES are not. Before calling §5 done, confirm each of
     these appears somewhere (see docs/conventions/monthly-reports.md):
       - every new module/package
       - any change to a frozen or shared component (show in full, however small)
       - the user-facing surface — the view, the copy
       - at least one real test, with its comments
       - the build/config change that turned the feature on
     Get the coverage numbers from: reports/$MONTH/diffs/stat.txt -->

### 5.1 <title>

---

## 6. Testing / QA

<!-- Counts, levels, the gate command, and a MEASURED NFR table. Numbers, not "within budget".
     If a budget was not measured, say it is unmeasured — never imply it passed. -->

**Measured NFRs:**

| Aspect | Target | Measured |
|---|---|---|
| | | |

---

## 7. Independent review

<!-- Rounds and verdicts, the substantive defects (a table), and WHY it took the rounds it did.
     This section is where the month is honest about what went wrong. -->

---

## 8. Verification — it actually runs

<!-- What was exercised against the REAL running app, and what was DEFERRED with the reason.
     "Tests pass" is never written as "it works". -->

**Deferred (honest).**

---

## 9. Release status

| Step | State |
|---|---|
| Implementation | |
| Review | |
| Gate (\`make vet && make test\`) | |
| Changelog | |
| PR | |
| Merge to \`main\` | |
| Tag | |

---

## 10. Evidence index

<!-- The table that lets someone re-derive every claim above. -->

| Item | Value |
|------|-------|
| Archived patch | [\`../diffs/code.diff\`](../diffs/code.diff) · [\`../diffs/full.diff\`](../diffs/full.diff) · [\`../15-patch.md\`](../15-patch.md) |
| Gate | |

---

## 11. Known issues & next month

<!-- Everything still owed, INCLUDING debts carried from earlier months — restated every month
     until actually cleared, with the fact that they are overdue visible. -->

**Owed / open — carried forward:**

**Next month:**
EOF

# --- the code diff: always regenerated ----------------------------------------
# Only the project's own source. The archived diff itself lives under reports/<M>/diffs/, so it is
# never in scope — an unfiltered diff would embed the previous run's output and compound on every
# regeneration (observed: 31k -> 69k lines in a single re-run before this was scoped down).
git diff "$FROM..$TO" -- App Packages project.yml Makefile > "$DIR/diffs/code.diff"
CODE_LINES=$(wc -l < "$DIR/diffs/code.diff" | tr -d ' ')
echo "write reports/$MONTH/diffs/code.diff ($CODE_LINES lines)"

# --- per-area stat, for the patch map's table ---------------------------------
# `git diff --shortstat` -> "N files changed, I insertions(+), D deletions(-)"; pull out the numbers.
area_row() {
  local label="$1"; shift
  local s; s=$(git diff "$FROM..$TO" --shortstat -- "$@")
  local files ins del
  files=$(echo "$s" | grep -oE '[0-9]+ files? changed' | grep -oE '[0-9]+' || echo 0)
  ins=$(echo "$s"   | grep -oE '[0-9]+ insertions?' | grep -oE '[0-9]+' || echo 0)
  del=$(echo "$s"   | grep -oE '[0-9]+ deletions?'  | grep -oE '[0-9]+' || echo 0)
  printf '| `%s` | %s | +%s / −%s | |\n' "$label" "${files:-0}" "${ins:-0}" "${del:-0}"
}

STAT_TABLE=$(
  area_row "Packages/FocusCore"   Packages/FocusCore
  area_row "Packages/FocusData"   Packages/FocusData
  area_row "App/FocusBar"         App/FocusBar
  area_row "App/FocusBarTests"    App/FocusBarTests
  area_row "project.yml, Makefile" project.yml Makefile
)
SOURCE_TOTAL=$(git diff "$FROM..$TO" --shortstat -- App Packages project.yml Makefile | sed 's/^ *//')

# --- the patch map ------------------------------------------------------------
seed "$DIR/15-patch.md" <<EOF
# Code Patch — $MONTH

> **Version:** \`vX.Y.Z\` · **Range:** \`$FROM..<sha>\`
> The month's code changes, archived as a raw diff alongside this file.

The patch is **not inlined here** — at $CODE_LINES lines it would drown the document. It lives at
[\`diffs/code.diff\`](diffs/code.diff); this file is the map to it.

## How to (re)generate

\`\`\`bash
./scripts/reports/create-monthly-report.sh $MONTH $FROM <tag-or-HEAD>
\`\`\`

Re-running never touches this file or the report — only the diff is refreshed.

## What changed, per area

> Auto-filled at scaffold time from \`git diff --shortstat\`. Fill the last column.
> **Source total: $SOURCE_TOTAL.**

| Area | Files | Lines | What it is |
|---|---:|---:|---|
$STAT_TABLE

## Notable hunks

<!-- Read-these-first list. For each: the file, and WHY it is worth reading — the decision it
     carries, or the review finding that forced its shape. -->

## What the diff does *not* show

<!-- e.g. work rewritten across review rounds (only the surviving version survives in the diff);
     generated files that aren't tracked. -->
EOF

echo
echo "== done. Three artifacts:"
echo "   reports/$MONTH/exports/full-report.md   the report — fill it"
echo "   reports/$MONTH/15-patch.md              patch info — stat table pre-filled, annotate hunks"
echo "   reports/$MONTH/diffs/code.diff          the code changes — generated"
echo "   convention: docs/conventions/monthly-reports.md"
