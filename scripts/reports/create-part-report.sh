#!/usr/bin/env bash
#
# create-part-report.sh — scaffold a release part's report artifacts for FocusBar.
#
# Usage:  ./scripts/reports/create-part-report.sh PART
# Example:./scripts/reports/create-part-report.sh 8
#
# Produces the canonical artifact set defined in docs/conventions/part-reports.md.
# One part per committed product-development step, numbered sequentially — NOT keyed to calendar
# time. Each has one predecessor and is applied after that predecessor.
#
#   reports/partN/exports/full-report.md   the narrative record (11 sections)   [seeded once]
#   reports/partN/PATCH.md                 prerequisite + apply/verify guide     [seeded once]
#   reports/partN/patches/partN.patch      canonical mail-format Git patch       [REGENERATED]
#   reports/partN/diffs/code.diff          review-friendly raw diff               [REGENERATED]
#   reports/partN/15-patch.md              optional hunk map                     [seeded once]
#
# A generated part is immutable. This script rejects an existing part folder rather than
# silently changing an archived patch.
#
# A new part always represents the one committed development step at HEAD. Historical reports are
# reconstructed by rebuild-patch-series.sh; this generator never creates an arbitrary file archive.
#
set -euo pipefail

PART="${1:-}"
if [[ -z "$PART" ]]; then
  echo "usage: $0 PART" >&2
  exit 2
fi
if [[ $# -ne 1 ]]; then
  echo "error: a new part must be exactly one committed step; usage: $0 PART" >&2
  exit 2
fi
# Accept a bare number ("4") or a "partN" spelling ("part4") — normalize to the number.
PART="${PART#part}"
if [[ ! "$PART" =~ ^[0-9]+$ ]]; then
  echo "error: PART must be a positive integer, optionally prefixed 'part' (got '$1')" >&2
  exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"
DIR="$ROOT/reports/part$PART"
ONE_COMMIT_RANGE="HEAD^..HEAD"
SOURCE_BASE="$(git rev-parse HEAD^)"
SOURCE_HEAD="$(git rev-parse HEAD)"

previous_part="$(awk -F '\t' '$1 !~ /^#/ && $1 != "" { part=$1 } END { print part }' reports/series.tsv)"
[[ -n "$previous_part" ]] || { echo "error: reports/series.tsv has no prior part" >&2; exit 2; }
[[ "$PART" -eq $((previous_part + 1)) ]] || {
  echo "error: part$PART must immediately follow part$previous_part" >&2
  exit 2
}
[[ ! -e "$DIR" ]] || { echo "error: reports/part$PART already exists" >&2; exit 2; }

mkdir -p "$DIR"/{exports,diffs,patches}

echo "== part report scaffold: part$PART   range: $ONE_COMMIT_RANGE   predecessor: part$previous_part"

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
# FocusBar — Technical Report — Part $PART

> **Milestone:** \`vX.Y.Z\` — **"<name>"** · **Status:** <SHIPPED (merged + tagged) | REVIEWED, READY TO SHIP — not yet merged>
> **Feature:** \`<slug>\` · **Size:** <XS-XL> · **Surface:** \`<surface>\`
> **Head:** \`$(git rev-parse --short HEAD)\` · **Feature range:** \`$ONE_COMMIT_RANGE\`
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> \`docs/conventions/part-reports.md\`.

---

## 1. Executive summary

<!-- Someone who missed this part understands what shipped and how it's proven, in under a minute.
     Lead with what changed for the user, then: how it's proven, the review verdict, the NFR headline. -->

---

## 2. Product goal & the problem

<!-- Why THIS part, and what breaks downstream if it doesn't land. State the committed approach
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
> **<N> of this part's <M> changed source lines (~<P> %)** — the hunks that carry a decision.
> **The complete diff is archived**: [\`../diffs/code.diff\`](../diffs/code.diff), mapped in
> [\`../15-patch.md\`](../15-patch.md).

<!-- The heart of the report: REAL source with its doc comments intact, not summaries.
     Curation is fine; unrepresented CATEGORIES are not. Before calling §5 done, confirm each of
     these appears somewhere (see docs/conventions/part-reports.md):
       - every new module/package
       - any change to a frozen or shared component (show in full, however small)
       - the user-facing surface — the view, the copy
       - at least one real test, with its comments
       - the build/config change that turned the feature on
     Get the coverage numbers from the per-area table this script prints, or by counting lines
     inside fenced code blocks in this section once it's drafted. -->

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
     This section is where the part is honest about what went wrong. -->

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
| Archived patch | [\`../diffs/code.diff\`](../diffs/code.diff) · [\`../15-patch.md\`](../15-patch.md) |
| Gate | |

---

## 11. Known issues & what's next

<!-- Everything still owed, INCLUDING debts carried from earlier parts — restated every part
     until actually cleared, with the fact that they are overdue visible. -->

**Owed / open — carried forward:**

**Next — Part $((PART + 1)):**
EOF

# --- the code diff: always regenerated ----------------------------------------
# Only the project's own source. The archived diff itself lives under reports/partN/diffs/, so it
# is never in scope — an unfiltered diff would embed a previous run's own output and compound on
# every regeneration (observed: 31k -> 69k lines in a single re-run before this was scoped down).
git diff "$ONE_COMMIT_RANGE" -- App Packages project.yml Makefile > "$DIR/diffs/code.diff"
CODE_LINES=$(wc -l < "$DIR/diffs/code.diff" | tr -d ' ')
echo "write reports/part$PART/diffs/code.diff ($CODE_LINES lines)"
git format-patch --stdout --no-signature "$ONE_COMMIT_RANGE" > "$DIR/patches/part$PART.patch"
echo "write reports/part$PART/patches/part$PART.patch"

seed "$DIR/PATCH.md" <<EOF
# Apply Part $PART

## Prerequisite

Apply Part $previous_part first. This part is the single commit \`$(git rev-parse --short HEAD)\`
(\`$SOURCE_HEAD\`), based on \`$SOURCE_BASE\`.

## Apply

\`\`\`bash
git am --3way reports/part$PART/patches/part$PART.patch
\`\`\`

## Verify

\`\`\`bash
make test
\`\`\`

## Rollback

Use \`git am --abort\` while resolving an application. To discard a completed local application,
use \`git reset --hard HEAD^\` only when that rollback is intentional.
EOF

seed "$DIR/patch-paths.txt" <<EOF
App
Packages
project.yml
Makefile
EOF

# --- per-area stat, for the patch map's table ---------------------------------
# `git diff --shortstat` -> "N files changed, I insertions(+), D deletions(-)"; pull out the numbers.
area_row() {
  local label="$1"; shift
  local s; s=$(git diff "$ONE_COMMIT_RANGE" --shortstat -- "$@")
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
SOURCE_TOTAL=$(git diff "$ONE_COMMIT_RANGE" --shortstat -- App Packages project.yml Makefile | sed 's/^ *//')

# --- the patch map ------------------------------------------------------------
seed "$DIR/15-patch.md" <<EOF
# Code Patch — Part $PART

> **Version:** \`vX.Y.Z\` · **Range:** \`$ONE_COMMIT_RANGE\` · **Predecessor:** \`part$previous_part\`
> This part's code changes, archived as a raw diff alongside this file.

The patch is **not inlined here** — at $CODE_LINES lines it would drown the document. It lives at
[\`diffs/code.diff\`](diffs/code.diff); this file is the map to it.

## How to (re)generate

\`\`\`bash
./scripts/reports/create-part-report.sh $PART
\`\`\`

The part maps exactly one committed development step. Re-running is rejected once the folder exists.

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

append_manifest_row() {
  printf '%s\tpart%s\t%s\t%s\treports/part%s/patch-paths.txt\tmake test\tpending\n' \
    "$PART" "$previous_part" "$SOURCE_BASE" "$SOURCE_HEAD" "$PART" >> reports/series.tsv
}

append_manifest_row

echo
echo "== done. Canonical sequential patch artifacts:"
echo "   reports/part$PART/exports/full-report.md   the report — fill it"
echo "   reports/part$PART/PATCH.md                 apply and verification guide"
echo "   reports/part$PART/patches/part$PART.patch  canonical git-am patch"
echo "   reports/part$PART/15-patch.md              patch info — stat table pre-filled, annotate hunks"
echo "   reports/part$PART/diffs/code.diff           the code changes — generated"
echo "   convention: docs/conventions/part-reports.md"
