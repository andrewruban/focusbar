#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MANIFEST="${1:-$ROOT/reports/series.tsv}"
RUN_GATE=1
[[ "${2:-}" == --skip-gate ]] && RUN_GATE=0
TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/focusbar-patch-verify.XXXXXX")"
WORKTREE="$TMP_ROOT/consumer"

cleanup() {
  git -C "$ROOT" worktree remove --force "$WORKTREE" >/dev/null 2>&1 || true
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

first=1
while IFS=$'\t' read -r part parent source_base source_head paths_file gate status; do
  [[ -z "$part" || "$part" == \#* ]] && continue
  if [[ $first -eq 1 ]]; then
    git -C "$ROOT" worktree add --quiet --detach "$WORKTREE" "$source_base"
    first=0
  elif [[ "$parent" == initial ]]; then
    git -C "$WORKTREE" am --abort >/dev/null 2>&1 || true
    git -C "$WORKTREE" reset --hard --quiet "$source_base"
  fi

  patch="$ROOT/reports/part$part/patches/part$part.patch"
  raw="$ROOT/reports/part$part/diffs/code.diff"
  [[ -f "$patch" && -f "$raw" ]] || { echo "part$part: missing patch artifact" >&2; exit 1; }
  git -C "$WORKTREE" am --3way --no-gpg-sign "$patch" >/dev/null
  actual="$TMP_ROOT/part$part.actual.diff"
  git -C "$WORKTREE" diff HEAD^ HEAD -- App Packages project.yml Makefile > "$actual"
  cmp -s "$actual" "$raw" || { echo "part$part: canonical patch and raw diff differ" >&2; exit 1; }
  if [[ $RUN_GATE -eq 1 ]]; then
    (cd "$WORKTREE" && eval "$gate")
  fi
  printf 'verified part%s (%s)\n' "$part" "$status"
done < "$MANIFEST"

echo 'patch-series: PASS'
