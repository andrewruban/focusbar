# Apply Part 7

## Purpose

This is a self-contained increment in the FocusBar release-patch series. Its exact changed source
paths are listed in [patch-paths.txt](patch-paths.txt); the complete review diff is
[diffs/code.diff](diffs/code.diff).

## Prerequisite


Apply [Part 6](../part6/PATCH.md) first. This patch is intentionally based on the
tree produced by that predecessor, not directly on the current `main` branch.

## Apply

```bash
git am --3way reports/part7/patches/part7.patch
```

## Verify

```bash
make test
```

## Rollback

While an application is in progress, use `git am --abort`. After it has completed, use
`git reset --hard HEAD^` only if discarding this just-applied local patch is intended.
