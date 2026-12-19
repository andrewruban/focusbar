# Apply Part 15

## Prerequisite

Apply Part 14 first. This part is the single commit `de83495`
(`de8349576c7c17b0ac328f2142e10389a04829e8`), based on `cb149ca24101433fb3719315b25bb2932f722565`.

## Apply

```bash
git am --3way reports/part15/patches/part15.patch
```

## Verify

```bash
make test
```

## Rollback

Use `git am --abort` while resolving an application. To discard a completed local application,
use `git reset --hard HEAD^` only when that rollback is intentional.
