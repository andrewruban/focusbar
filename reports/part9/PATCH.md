# Apply Part 9

## Prerequisite

Apply Part 8 first. This part is the single commit `c099196`
(`c099196331b204dc38c49ca377f6346377b9a7d3`), based on `90262f6bbebdb90de296701878379e5c6886ae74`.

## Apply

```bash
git am --3way reports/part9/patches/part9.patch
```

## Verify

```bash
make test
```

## Rollback

Use `git am --abort` while resolving an application. To discard a completed local application,
use `git reset --hard HEAD^` only when that rollback is intentional.
