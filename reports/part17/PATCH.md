# Apply Part 17

## Prerequisite

Apply Part 16 first. This part is the single commit `30b2848`
(`30b28481b2d69132a5386365fce0bd3b32adcaa3`), based on `679112ba932cc6e09e30f46f1ffb4f6683631870`.

## Apply

```bash
git am --3way reports/part17/patches/part17.patch
```

## Verify

```bash
make test
```

## Rollback

Use `git am --abort` while resolving an application. To discard a completed local application,
use `git reset --hard HEAD^` only when that rollback is intentional.
