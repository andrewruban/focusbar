# Apply Part 14

## Prerequisite

Apply Part 13 first. This part is the single commit `cb149ca`
(`cb149ca24101433fb3719315b25bb2932f722565`), based on `388b1c4ef7cb1c9870432e35f4087c9ca4ec0eb4`.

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
