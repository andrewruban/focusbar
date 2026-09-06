#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)",
ROOT="${ROOT%,}"
MANIFEST="${1:-$ROOT/reports/series.tsv}"
TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/focusbar-patches.XXXXXX")"
WORKTREE="$TMP_ROOT/series"

cleanup() {
  git -C "$ROOT" worktree remove --force "$WORKTREE" >/dev/null 2>&1 || true
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

source_paths() {
  local file="$1"
  PATHS=()
  while IFS= read -r path; do
    [[ -z "$path" || "$path" == \#* ]] && continue
    PATHS+=("$path")
  done < "$file"
  if [[ "${PATHS[0]:-}" == '@source' ]]; then
    PATHS=(App Packages project.yml Makefile)
  fi
}

write_guide() {
  local part="$1" parent="$2" base="$3" gate="$4"
  local dir="$ROOT/reports/part$part"
  mkdir -p "$dir/patches"
  cat > "$dir/PATCH.md" <<EOF
# Apply Part $part

## Purpose

This is a self-contained increment in the FocusBar release-patch series. Its exact changed source
paths are listed in [patch-paths.txt](patch-paths.txt); the complete review diff is
[diffs/code.diff](diffs/code.diff).

## Prerequisite

EOF
  if [[ "$parent" == initial ]]; then
    cat >> "$dir/PATCH.md" <<EOF

Start from the historical base commit \`$base\`.
EOF
  else
    cat >> "$dir/PATCH.md" <<EOF

Apply [Part ${parent#part}](../$parent/PATCH.md) first. This patch is intentionally based on the
tree produced by that predecessor, not directly on the current \`main\` branch.
EOF
  fi
  if [[ "$part" == 3 ]]; then
    cat >> "$dir/PATCH.md" <<'EOF'

## Historical compatibility note

Part 3 was already delivered as a foundation archive. It extends `PendingNotice` before the app
render-site switch is extended, so the app bundle is not buildable until Part 4 is applied. Its
honest standalone gate is `make test-packages`; Part 4 is the first full `make test` boundary.
EOF
  fi
  cat >> "$dir/PATCH.md" <<EOF

## Apply

\`\`\`bash
git am --3way reports/part$part/patches/part$part.patch
\`\`\`

## Verify

\`\`\`bash
$gate
\`\`\`

## Rollback

While an application is in progress, use \`git am --abort\`. After it has completed, use
\`git reset --hard HEAD^\` only if discarding this just-applied local patch is intended.
EOF
}

first=1
while IFS=$'\t' read -r part parent source_base source_head paths_file gate status; do
  [[ -z "$part" || "$part" == \#* ]] && continue
  source_paths "$ROOT/$paths_file"
  if [[ $first -eq 1 ]]; then
    git -C "$ROOT" worktree add --quiet --detach "$WORKTREE" "$source_base"
    first=0
  elif [[ "$parent" == initial ]]; then
    git -C "$WORKTREE" reset --hard --quiet "$source_base"
  fi
  raw="$TMP_ROOT/part$part.diff"
  if [[ "$part" == 2 ]]; then
    # Part 2 was already delivered. Its archived diff is the historical source of truth and
    # includes one whitespace hunk Git's modern diff rendering omits when regenerated.
    git -C "$ROOT" show HEAD:reports/part2/diffs/code.diff > "$raw"
  else
    git -C "$ROOT" diff --binary "$source_base..$source_head" -- "${PATHS[@]}" > "$raw"
  fi
  git -C "$WORKTREE" apply --index --check "$raw"
  git -C "$WORKTREE" apply --index "$raw"
  git -C "$WORKTREE" -c user.name='FocusBar Reports' -c user.email='reports@focusbar.local' \
    -c commit.gpgSign=false commit -m "release(part$part): autonomous patch increment" >/dev/null
  part_dir="$ROOT/reports/part$part"
  mkdir -p "$part_dir/patches" "$part_dir/diffs"
  git -C "$WORKTREE" format-patch --stdout --no-signature HEAD^..HEAD > "$part_dir/patches/part$part.patch"
  if [[ "$part" == 3 ]]; then
    cmp -s "$raw" "$part_dir/diffs/code.diff" || {
      echo 'refusing to change the already-sent part3 archive' >&2
      exit 1
    }
  else
    cp "$raw" "$part_dir/diffs/code.diff"
  fi
  write_guide "$part" "$parent" "$source_base" "$gate"
  printf 'rebuilt part%s (%s)\n' "$part" "$status"
done < "$MANIFEST"
