# Apply Part 3

## Purpose

This is a self-contained increment in the FocusBar release-patch series. Its exact changed source
paths are listed in [patch-paths.txt](patch-paths.txt); the complete review diff is
[diffs/code.diff](diffs/code.diff).

## Prerequisite


Start from the historical base commit `ff2bb85`.

## Historical compatibility note

This foundation archive changes a shared enum before every render site is updated, so its app
bundle does not build in isolation. Its honest standalone gate is `make test-packages`.

## Apply

```bash
git am --3way reports/part3/patches/part3.patch
```

## Verify

```bash
make test-packages
```

## Rollback

While an application is in progress, use `git am --abort`. After it has completed, use
`git reset --hard HEAD^` only if discarding this just-applied local patch is intended.
