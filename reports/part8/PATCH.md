# Apply Part 8

## Prerequisite

Apply Part 7 first. This part is the single commit `90262f6`
(`90262f6bbebdb90de296701878379e5c6886ae74`), based on `8b3a98cd95fe35275d76302ab08b45b3599b7cf8`.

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
