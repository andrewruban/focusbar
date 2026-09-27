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

## Release part reports — required

**Every shipped feature/release gets a technical report, written as part of shipping — in the same
pass as the changelog and the PR, before or alongside opening the MR to `main`.**

Reports are numbered **parts** (`part1`, `part2`, `part3`, …) in shipping order — **not keyed to
calendar time**. Two features can ship in the same week; each still gets its own part, never a
shared folder (this replaced an earlier calendar-month-keyed scheme that forced exactly that
collision once — see `docs/conventions/part-reports.md`'s "Note on history").

**When the user says "create a report" (or similar), invoke the `part-report` skill** —
`.claude/skills/part-report/SKILL.md`. It scaffolds the artifacts *and* fills them with measured
evidence. Do not just run the scaffold and call it done: it produces two empty skeletons, and a
report is not created until §5 embeds real code, §6 carries measured numbers, and §8 separates what
was run against the real app from what was deferred.

The scaffold alone, if you need it directly:

```bash
make report                       # next unused part, generated from HEAD^..HEAD
make report PART=8                 # explicit next part number, same one-commit rule
```

Every new part is an installable **step in the sequence**: name its predecessor/base, ship a
canonical mail-format patch, and pass its declared gate immediately after application.

**Delivery-folder privacy:** content inside `reports/partN/` must not name or link to a later part.
Do not add a “Next — Part …” section, a future-part index, or a statement about work that will
arrive later. Only `PATCH.md` and its technical metadata may name the immediate predecessor needed
for `git am`; `reports/README.md`, `reports/series.tsv`, and project documentation may retain the
internal delivery plan.

| File | What it is |
|---|---|
| `reports/part<N>/exports/full-report.md` | the report — what we did, 11 sections |
| `reports/part<N>/PATCH.md` | prerequisite, `git am --3way` command, gate, rollback |
| `reports/part<N>/patches/part<N>.patch` | canonical mail-format patch, regenerated at ship time |
| `reports/part<N>/diffs/code.diff` | review-friendly raw diff of the canonical patch |
| `reports/part<N>/patch-paths.txt` | exact source paths owned by this increment |
| `reports/part<N>/15-patch.md` | optional historical hunk map |

The generated part is immutable. Commit its report artifacts before beginning the next code step;
do not regenerate an existing part.

- Convention, required sections, honesty rules:
  [`docs/conventions/part-reports.md`](docs/conventions/part-reports.md)
- Reference examples: [`reports/part2/`](reports/part2/), [`reports/part3/`](reports/part3/)

Do not defer the report until after the merge — the review findings and measured numbers that make
it worth having are freshest at ship time. Non-negotiables: §5 embeds **real source code** with its
comments and **states its own coverage** (what fraction of the diff it shows); §6's NFR table
carries **measured** values or says "unmeasured"; §8 separates what was run against the **real app**
from what was deferred, with the reason; §11 restates debts carried from earlier parts until they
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
- **A fix commit re-reads every comment inside the symbol it touches, and greps for every other file
  quoting the same claim — then the artifact sweep runs after the last code change, never before it.**
  Learned expensively on `session-flow`: for three review rounds running, the fix for one round's
  "comment asserts something the code disproves" finding introduced a fresh instance of the same
  class — round 5's fix for a false ⌘Q-safety comment left a second false sentence three lines below
  it; round 5's fix for a non-existent banner-copy claim added a new false claim about note storage
  to the very paragraph it corrected (both found in round 6: R6-F9, R6-F10). Both happened because
  the fix touched the code or the one sentence a reviewer had cited, without re-reading the rest of
  the symbol's doc or checking who else quotes it — and because a batch of doc corrections landed
  *before* a later batch changed the code those docs described, not after. When a fix rewrites a doc claim, hold it to the same standard as code: state
  only what an executable assertion or a named call site can back, and prefer making a wrong value a
  compile error (a non-defaulted parameter, e.g.) over describing why it would be bad if wrong.
