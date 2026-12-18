# Apply Part 11

## Prerequisite

Apply Part 10 first. This part is the single commit `4253e99`
(`4253e99d89d159b577040443e68df452e9b233ca`), based on `f3324a8946e760cac5bac65592160c2c71f72f91`.

## Apply

```bash
git am --3way reports/part11/patches/part11.patch
```

## Verify

```bash
make test
```

## Rollback

Use `git am --abort` while resolving an application. To discard a completed local application,
use `git reset --hard HEAD^` only when that rollback is intentional.
