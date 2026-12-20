# Apply Part 16

## Prerequisite

Apply Part 15 first. This part is the single commit `679112b`
(`679112ba932cc6e09e30f46f1ffb4f6683631870`), based on `0b4b47bf71094bc77295d4da81894793ae69c3e8`.

## Apply

```bash
git am --3way reports/part16/patches/part16.patch
```

## Verify

```bash
make test
```

## Rollback

Use `git am --abort` while resolving an application. To discard a completed local application,
use `git reset --hard HEAD^` only when that rollback is intentional.
