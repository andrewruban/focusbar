# FocusBar release patch series

Every part now has a canonical mail-format patch under `partN/patches/partN.patch` and an
installation guide at `partN/PATCH.md`.

## Delivery order

- Parts 1 and 2 are independent legacy releases; each guide names its historical base.
- Part 3 is the settings-presets foundation and was already sent on 2026-08-31. Its historical
  app source is incomplete until Part 4; use its documented `make test-packages` gate.
- Send Part 4 next, then Part 5, Part 6, and Part 7. Do not reorder them.

For every received part, run the gate named in its `PATCH.md`. Parts 4–6 use:

```bash
xcodegen generate && xcodebuild build -project FocusBar.xcodeproj -scheme FocusBar -destination 'platform=macOS' -quiet
```

Part 7 closes the full suite with:

```bash
make test
```

If `git am` stops with a conflict, inspect and resolve it, then use `git am --continue`; abandon
the current application with `git am --abort`. The stored series itself can be validated without
changing the current checkout:

```bash
make verify-report-series
```
