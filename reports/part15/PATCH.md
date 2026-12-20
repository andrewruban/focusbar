# Apply Part 15

## Prerequisite

Apply Part 14 first. This part is the single commit `0b4b47b`
(`0b4b47bf71094bc77295d4da81894793ae69c3e8`), based on `a8d9b17a1ce99960b0c1e5bafddecfd96143efeb`.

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
