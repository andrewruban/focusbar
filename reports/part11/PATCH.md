# Apply Part 11

## Prerequisite

Apply Part 10 first. This part is the single commit `3126c51`
(`3126c51b1e47a1e0acbbaeb92c1f7603e32a761a`), based on `aab1e272820bca4ac44a613d05d66af854025a7a`.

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
