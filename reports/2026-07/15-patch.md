# Code Patch — 2026-07

> Status: DRAFT · Version: vX.Y.Z · The full month's code changes as a single patch.

## How to (re)generate

Replace `<prev-tag>` with the previous month's release tag (or the first commit
of the month), and `<this-tag>` with this month's tag:

```bash
# Human-readable unified diff, embedded below:
git diff <prev-tag>..<this-tag> > reports/2026-07/diffs/full.diff

# Mailbox-format patch series (one commit per patch), for archival / re-apply:
git format-patch <prev-tag>..<this-tag> -o reports/2026-07/diffs/
```

Then paste the contents of `diffs/full.diff` into the block below.

## Patch

```diff
<!-- paste: git diff <prev-tag>..<this-tag> -->
```

## Notes

<!-- Call out the most important hunks: what changed, where (file:line), and why. -->
