#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

fail() {
  echo "report-contract: $*" >&2
  exit 1
}

require_file() {
  [[ -f "$1" ]] || fail "missing $1"
}

require_text() {
  local needle="$1" file="$2"
  grep -Fqx "$needle" "$file" >/dev/null || fail "missing '$needle' in $file"
}

require_file reports/series.tsv
for part in 1 2 3 4 5 6 7; do
  grep -Eq "^$part\\t" reports/series.tsv || fail "missing part$part manifest row"
  require_file "reports/part$part/patch-paths.txt"
  require_file "reports/part$part/PATCH.md"
  require_file "reports/part$part/patches/part$part.patch"
done

grep -Fq $'4\tpart3\t' reports/series.tsv || fail 'part4 must follow part3'
# Part 3's base was `ff2bb85` before the 2026-12-20 author e-mail rewrite renamed every commit
# (docs/history/commit-map-2026-12-20.tsv).
grep -Fq $'3\tinitial\t3f82fd6\t' reports/series.tsv || fail 'part3 must retain its historical base'
require_text 'App/FocusBarTests/Support/ViewTreeSearch.swift' reports/part5/patch-paths.txt
if grep -Fqx 'App/FocusBarTests/Support/ViewTreeSearch.swift' reports/part7/patch-paths.txt; then
  fail 'part7 still owns ViewTreeSearch, which part5 needs first'
fi

for part in 4 5 6 7; do
  for section in {1..11}; do
    grep -Eq "^## $section\." "reports/part$part/exports/full-report.md" \
      || fail "part$part report lacks section $section"
  done
  ! grep -qi 'no separate narrative' "reports/part$part/exports/full-report.md" \
    || fail "part$part still declares itself a narrative stub"
done

# Future parts are one committed development step. The generator must not quietly archive an
# arbitrary range or emit a patch without recording its predecessor in the sequence manifest.
grep -Fq 'ONE_COMMIT_RANGE="HEAD^..HEAD"' scripts/reports/create-part-report.sh \
  || fail 'generator does not constrain a new part to HEAD^..HEAD'
grep -Fq 'append_manifest_row' scripts/reports/create-part-report.sh \
  || fail 'generator does not append the new part to reports/series.tsv'
grep -Fq 'previous_part' scripts/reports/create-part-report.sh \
  || fail 'generator does not derive the predecessor part'
grep -Fq 'SOURCE_BASE="$(git rev-parse HEAD^)"' scripts/reports/create-part-report.sh \
  || fail 'generator does not record an immutable source base'
grep -Fq 'SOURCE_HEAD="$(git rev-parse HEAD)"' scripts/reports/create-part-report.sh \
  || fail 'generator does not record an immutable source head'
! grep -Fq 'Next — Part $((PART + 1))' scripts/reports/create-part-report.sh \
  || fail 'generator seeds a reference to the next part'
grep -Fq 'must not name or link to a later part' CLAUDE.md \
  || fail 'CLAUDE.md does not protect delivery folders from future-part references'
grep -Fq 'must not name or link to a later part' .claude/skills/part-report/SKILL.md \
  || fail 'part-report skill does not protect delivery folders from future-part references'

# A delivery folder must not advertise prepared later parts. PATCH.md may name only its immediate
# predecessor, because that is necessary to apply a sequential git-am patch. The shared reports
# index and manifest deliberately retain the full internal delivery plan.
assert_no_later_part() {
  local part="$1" later="$2"
  shift 2
  local pattern="part[[:space:]]*[$later-9]|reports/part[$later-9]|\.\./part[$later-9]"
  for file in "$@"; do
    ! rg -qi "$pattern" "$file" || fail "part$part delivery content advertises a later part: $file"
  done
}

assert_no_later_part 1 2 reports/part1/exports/full-report.md reports/part1/PATCH.md
assert_no_later_part 2 3 reports/part2/exports/full-report.md reports/part2/15-patch.md reports/part2/PATCH.md
assert_no_later_part 3 4 reports/part3/exports/full-report.md reports/part3/15-patch.md reports/part3/PATCH.md
assert_no_later_part 4 5 reports/part4/exports/full-report.md reports/part4/15-patch.md reports/part4/PATCH.md
assert_no_later_part 5 6 reports/part5/exports/full-report.md reports/part5/15-patch.md reports/part5/PATCH.md
assert_no_later_part 6 7 reports/part6/exports/full-report.md reports/part6/15-patch.md reports/part6/PATCH.md

echo 'report-contract: PASS'
