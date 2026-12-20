# Apply Part 9

## Prerequisite

Apply Part 8 first. This part is the single commit `523df3d`
(`523df3db9b48ee3f6545e2faa5e1b675a8ac3e3a`), based on `684b9ae5f0d348fbbbe776e79c030cc466043bcf`.

## Apply

```bash
git am --3way reports/part9/patches/part9.patch
```

## Verify

```bash
make test
```

## Rollback

Use `git am --abort` while resolving an application. To discard a completed local application,
use `git reset --hard HEAD^` only when that rollback is intentional.
