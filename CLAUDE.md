# FocusBar — project instructions

macOS menu-bar pomodoro timer. Swift 6, SwiftUI + AppKit, SwiftData. No third-party dependencies.
See [README.md](README.md) for setup, test, and run commands.

## The gate

`make test` is the gate — **packages *and* the app bundle**. It must be green before anything ships.

```bash
make vet && make test
```

Never gate on `make test-packages` alone: the persistence coordinator, the composition root and the
popover seam all live in `App/FocusBarTests`, and a package-only run silently ignores every one of
them. (This was a real review finding — the whole persistence wiring was once executed by no test.)

`FocusBar.xcodeproj` is **generated** from `project.yml` via `xcodegen generate` and is not in git.
Edit `project.yml`; never edit the `.xcodeproj`.

## Architecture boundaries — do not cross

- **`Packages/FocusCore`** — the headless engine: state machine, `reconcile`, and *ports*
  (`Clock`, `SessionStoring`). Imports no AppKit, no SwiftUI, **no SwiftData**. Its public API is
  frozen; `docs/features/timer-core/contracts/public-api.md` is the contract.
- **`Packages/FocusData`** — the SwiftData adapter implementing `SessionStoring`. The only place
  SwiftData appears outside the app target.
- **`App/FocusBar`** — the surface + composition root. All engine access is confined to the main
  actor via `SessionController`; all store access goes through `SessionPersistenceCoordinator`,
  which is the **only** path to the store (it is what counts consecutive write failures for AC-10,
  so a write that bypasses it is a failure nothing counts).

Adding a storage dependency to `FocusCore`, or writing to the store from anywhere but the
coordinator, breaks the design — raise it rather than doing it.

## Workflow — SDD

Features run through the SDD pipeline (spec → clarify → design → tasks → implement → review → ship)
with artifacts under `docs/features/<slug>/`. Settings: [`.claude/sdd.local.md`](.claude/sdd.local.md).

Commits carry `SDD-Task:` / `SDD-Review:` / `SDD-AC:` trailers. Work happens on a feature branch;
merging to `main` is always a human decision.

## Monthly reports — required

**Every month that ships a feature gets a technical report, written as part of shipping — in the
same pass as the changelog and the PR, before or alongside opening the MR to `main`.**

**When the user says "create a report" (or similar), invoke the `monthly-report` skill** —
`.claude/skills/monthly-report/SKILL.md`. It scaffolds the artifacts *and* fills them with measured
evidence. Do not just run the scaffold and call it done: it produces two empty skeletons, and a
report is not created until §5 embeds real code, §6 carries measured numbers, and §8 separates what
was run against the real app from what was deferred.

The scaffold alone, if you need it directly:

```bash
make report                              # current month, since the last release tag
make report MONTH=2026-09 FROM=v0.2.0    # explicit month / range
```

That produces **exactly three files** — nothing else belongs in the month's folder unless it is a
standalone evidence file backing a specific claim:

| File | What it is |
|---|---|
| `reports/<M>/exports/full-report.md` | the report — what we did, 11 sections |
| `reports/<M>/15-patch.md` | the patch info — per-area stats (auto-filled) + notable hunks |
| `reports/<M>/diffs/code.diff` | the code changes — raw git diff, regenerated every run |

The two prose files are seeded once and never overwritten; the diff always is, so re-run at ship
time to match what actually shipped.

- Convention, required sections, honesty rules:
  [`docs/conventions/monthly-reports.md`](docs/conventions/monthly-reports.md)
- Reference example: [`reports/2026-08/`](reports/2026-08/)

Do not defer the report until after the merge — the review findings and measured numbers that make
it worth having are freshest at ship time. Non-negotiables: §5 embeds **real source code** with its
comments and **states its own coverage** (what fraction of the diff it shows); §6's NFR table
carries **measured** values or says "unmeasured"; §8 separates what was run against the **real app**
from what was deferred, with the reason; §11 restates debts carried from earlier months until they
are actually cleared.

## Writing rules

- **Cite by symbol, not line number.** Line numbers in comments and docs go stale on the next edit
  to the surrounding text. Name the function, type, or assertion message instead. This was learned
  expensively — five separate review findings across rounds 18–22 were stale line-number citations.
- **Never claim verified when only compiled.** If the app was not run, say what was covered by tests
  and what was deferred, with the reason.
- **A comment explains *why*, and survives.** The dense doc comments in
  `SessionPersistenceCoordinator` are deliberate: they record which failure forced each shape so the
  next person inherits the reasoning. Match that density when touching that file; do not strip them.
