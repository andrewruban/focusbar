# Apply Part 14

## Prerequisite

Apply Part 13 first. This part is the single commit `a8d9b17`
(`a8d9b17a1ce99960b0c1e5bafddecfd96143efeb`), based on `497d999d88c2213ce689e51b95ce2d4513d3db25`.

## Apply

```bash
git am --3way reports/part14/patches/part14.patch
```

## Verify

```bash
make test
```

## Rollback

Use `git am --abort` while resolving an application. To discard a completed local application,
use `git reset --hard HEAD^` only when that rollback is intentional.
