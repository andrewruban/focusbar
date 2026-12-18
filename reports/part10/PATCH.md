# Apply Part 10

## Prerequisite

Apply Part 9 first. This part is the single commit `f3324a8`
(`f3324a8946e760cac5bac65592160c2c71f72f91`), based on `c099196331b204dc38c49ca377f6346377b9a7d3`.

## Apply

```bash
git am --3way reports/part10/patches/part10.patch
```

## Verify

```bash
make test
```

## Rollback

Use `git am --abort` while resolving an application. To discard a completed local application,
use `git reset --hard HEAD^` only when that rollback is intentional.
