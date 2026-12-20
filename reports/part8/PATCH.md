# Apply Part 8

## Prerequisite

Apply Part 7 first. This part is the single commit `684b9ae`
(`684b9ae5f0d348fbbbe776e79c030cc466043bcf`), based on `37030c0d8d06cda7649dbb8e935d8982742bc0cd`.

## Apply

```bash
git am --3way reports/part8/patches/part8.patch
```

## Verify

```bash
make test
```

## Rollback

Use `git am --abort` while resolving an application. To discard a completed local application,
use `git reset --hard HEAD^` only when that rollback is intentional.
