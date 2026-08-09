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

- Location: `reports/<YYYY-MM>/exports/full-report.md`
- Full convention, required sections, and honesty rules:
  [`docs/conventions/monthly-reports.md`](docs/conventions/monthly-reports.md)
- Reference example: [`reports/2026-08/exports/full-report.md`](reports/2026-08/exports/full-report.md)

Do not defer the report until after the merge — the review findings and measured numbers that make
it worth having are freshest at ship time. The report embeds **real source code** with its comments
(§5), a **measured** NFR table (§6), and an honest account of what was verified against the running
app versus what was deferred (§8).

## Writing rules

- **Cite by symbol, not line number.** Line numbers in comments and docs go stale on the next edit
  to the surrounding text. Name the function, type, or assertion message instead. This was learned
  expensively — five separate review findings across rounds 18–22 were stale line-number citations.
- **Never claim verified when only compiled.** If the app was not run, say what was covered by tests
  and what was deferred, with the reason.
- **A comment explains *why*, and survives.** The dense doc comments in
  `SessionPersistenceCoordinator` are deliberate: they record which failure forced each shape so the
  next person inherits the reasoning. Match that density when touching that file; do not strip them.
