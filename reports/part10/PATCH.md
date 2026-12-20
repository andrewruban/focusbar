# Apply Part 10

## Prerequisite

Apply Part 9 first. This part is the single commit `aab1e27`
(`aab1e272820bca4ac44a613d05d66af854025a7a`), based on `523df3db9b48ee3f6545e2faa5e1b675a8ac3e3a`.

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
