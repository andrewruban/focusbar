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
grep -Fq $'3\tinitial\tff2bb85\t' reports/series.tsv || fail 'part3 must retain its historical base'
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

echo 'report-contract: PASS'
