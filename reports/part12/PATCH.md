# Apply Part 12

## Prerequisite

Apply Part 11 first. This part is the single commit `16308c1`
(`16308c1b2ffd5fb6c1517862846e6129d8f75ba6`), based on `4253e99d89d159b577040443e68df452e9b233ca`.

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
