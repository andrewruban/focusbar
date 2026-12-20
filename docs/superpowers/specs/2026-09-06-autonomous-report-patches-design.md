# Design: autonomous sequential release patches

## Purpose

Make every release part installable as a Git patch with an explicit predecessor, its own
description, and a verification command. A recipient must be able to apply the parts in order
without reconstructing an undocumented file-slice dependency.

`reports/part3` has already been sent. Its existing report and archived diff are historical
artifacts and must not be rewritten. The migration starts with supplementary patch metadata for
existing reports, then makes `part4` onward a coherent sequence.

## Patch contract

Each part supplies:

- a canonical mail-format patch at `patches/part<N>.patch`, installable with `git am`;
- `diffs/code.diff`, the same commit as a review-friendly raw diff;
- `PATCH.md`, containing its exact parent revision, purpose, prerequisites, apply command,
  verification command, changed areas, and rollback command;
- an independent `exports/full-report.md` narrative that describes only that part's delivered
  increment and its remaining dependencies.

The canonical command is:

```bash
git checkout <declared-parent>
git am reports/part<N>/patches/part<N>.patch
make test
```

The parent is always the commit created by the preceding part in the series. `part1` begins at
the committed predecessor of `v0.1.0`; `part2` begins at `v0.1.0`; `part3` begins at
`3f82fd6`; and `part4` begins at the reconstructed `part3` patch commit.

## Series shape

The already-sent `part3` remains the foundation increment: settings domain/storage/UI types.
The later increments become a dependency-respecting sequence:

1. `part4` — production composition and settings integration, built on part3.
2. `part5` — render-site test support and UI tests. The shared view-tree helpers move here,
   eliminating the current dependency from part5 onto part7.
3. `part6` — controller and composition integration tests.
4. `part7` — remaining unit, restore, persistence, and benchmark tests.

No part may reference a source file introduced in a later part. Every part must compile and pass
its declared gate immediately after its patch is applied to the declared parent.

## Metadata and validation

`reports/series.tsv` is the single manifest. Each row records part number, parent commit, patch
path, raw-diff path, gate command, and status. It deliberately separates delivery status from
patch identity; `reports/README.md` remains the human send-status index.

`scripts/reports/verify-patch-series.sh` validates that:

1. every manifest patch is mail-format and applies with `git am --signoff` disabled;
2. every raw diff equals the commit diff represented by its patch;
3. parent commits form one uninterrupted chain;
4. the declared gate succeeds after each application;
5. no part's sources reference files introduced by a later manifest row.

Validation runs in a temporary worktree or temporary extracted repository and never changes the
current branch.

## Compatibility and migration

The existing `SUMMARY.txt` files remain as the quick index. The old `15-patch.md` files remain
as historical maps, but `PATCH.md` becomes the authoritative installation guide. The convention
and generator are updated so future parts use this shape at creation time; they must not create
an archive-only file chunk.

The stored patch series is a reconstruction for delivery and review. It does not rewrite `main`,
release tags, or existing feature commits.

## Acceptance criteria

- `part1` through `part7` each contain a canonical patch and an autonomous application guide.
- `part3`'s already-sent files remain byte-for-byte unchanged.
- Applying parts in order from their declared initial parent succeeds.
- `make test` succeeds at every declared part boundary.
- Parts 4–7 have independent narratives and no forward source dependency.
- Future report generation refuses archive-only split chunks and documents the new patch contract.
