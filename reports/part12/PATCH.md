# Apply Part 12

## Prerequisite

Apply Part 11 first. This part is the single commit `5e0e35c`
(`5e0e35cc30003ca2d47eac3ae6e864f2802a4463`), based on `3126c51b1e47a1e0acbbaeb92c1f7603e32a761a`.

## Apply

```bash
git am --3way reports/part12/patches/part12.patch
```

## Verify

```bash
make test
```

## Rollback

Use `git am --abort` while resolving an application. To discard a completed local application,
use `git reset --hard HEAD^` only when that rollback is intentional.
