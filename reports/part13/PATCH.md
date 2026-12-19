# Apply Part 13

## Prerequisite

Apply Part 12 first. This part is the single commit `388b1c4`
(`388b1c4ef7cb1c9870432e35f4087c9ca4ec0eb4`), based on `16308c1b2ffd5fb6c1517862846e6129d8f75ba6`.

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
