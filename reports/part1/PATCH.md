# Apply Part 1

## Purpose

This is a self-contained increment in the FocusBar release-patch series. Its exact changed source
paths are listed in [patch-paths.txt](patch-paths.txt); the complete review diff is
[diffs/code.diff](diffs/code.diff).

## Prerequisite


Start from the historical base commit `1c67ad9`.

## Apply

```bash
git am --3way reports/part1/patches/part1.patch
```

## Verify

```bash
make test
```

## Rollback

While an application is in progress, use `git am --abort`. After it has completed, use
`git reset --hard HEAD^` only if discarding this just-applied local patch is intended.
