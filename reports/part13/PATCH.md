# Apply Part 13

## Prerequisite

Apply Part 12 first. This part is the single commit `497d999`
(`497d999d88c2213ce689e51b95ce2d4513d3db25`), based on `5e0e35cc30003ca2d47eac3ae6e864f2802a4463`.

## Apply

```bash
git am --3way reports/part13/patches/part13.patch
```

## Verify

```bash
make test
```

## Rollback

Use `git am --abort` while resolving an application. To discard a completed local application,
use `git reset --hard HEAD^` only when that rollback is intentional.
