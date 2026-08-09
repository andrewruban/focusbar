# Convention — the monthly technical report

**Rule: every month that ships a feature gets a report. Writing it is part of shipping, not
something that happens afterwards if there's time.**

The report is the project's durable record of *what shipped and why*. Commits say what changed;
the spec says what was intended; the report is the only artifact that says **what actually
happened** — including the parts that went badly, what is still owed, and what the next person
needs to know.

## When to write it

Write the report **as part of `/sdd:ship`**, in the same pass that produces the changelog and the
PR — after review passes and the gate is green, **before or alongside opening the MR to `main`**.

Do not defer it to "after the merge." A report written after the fact loses exactly the material
that makes it worth having: the review findings are stale, the measured numbers have to be
re-derived, and the honest account of what was hard has already faded.

If a month ships more than one feature, they share one report — the report is keyed to the month
and the release, not to the feature.

## Where it goes

### The canonical artifact set — three files

Every month produces **the same three files, no more**. `2026-08` is the reference implementation.

```
reports/<YYYY-MM>/
├── exports/full-report.md     the report — what we did, 11 sections
├── 15-patch.md               the patch info — per-area stats + notable hunks
└── diffs/code.diff           the code changes — raw git diff of the month
```

Anything else in the folder is a **standalone evidence file**, added only when a specific claim
needs backing (e.g. `ac-08-sandbox-container-evidence.md`, which records a verification run that
would not otherwise be reproducible). Do not scaffold empty `test-results/`, `diagrams/`, or
per-area diff folders — an empty directory is not evidence, it is noise.

### Generating it

**With Claude Code**, say *"create a report"* — the `monthly-report` skill
(`.claude/skills/monthly-report/SKILL.md`) scaffolds the artifacts, gathers the evidence itself
(re-runs the gate, extracts the measured NFR figures, reads the review records, computes diff
coverage), drafts all eleven sections, and closes by stating what is still owed.

**By hand**, one command produces all three:

```bash
make report                              # current month, since the last release tag
make report MONTH=2026-09 FROM=v0.2.0    # explicit month / range
```

(`make report` wraps `./scripts/reports/create-monthly-report.sh <YYYY-MM> [FROM] [TO]`, which you
can also call directly.) `MONTH` defaults to the current month, `FROM` to the previous release tag,
`TO` to `HEAD`.

- `full-report.md` and `15-patch.md` are **seeded once and never overwritten** — safe to re-run.
- `diffs/code.diff` is **always regenerated**, because a stale archived diff is worse than none.
- `15-patch.md`'s per-area stat table is **auto-filled** from `git diff --shortstat` at scaffold
  time, so the numbers start correct.

Re-run it freely as the month progresses, and once more at ship time so the archived diff matches
what actually shipped. The report skeleton carries the section-by-section bar as inline comments,
so filling it in is transcription plus judgement, not archaeology.

The diff is scoped to `App/`, `Packages/`, `project.yml`, `Makefile` — the project's own source.
It deliberately excludes `reports/`, since an unscoped diff would archive the previous run's own
output and compound on every regeneration (measured: 31 k → 69 k lines in one re-run).

### Why the archived diff is required

The report's §5 embeds *curated* code — the hunks that carry a decision — which is typically
10–20 % of what changed (2026-08: 637 of 6 306 lines). That is the right ratio for reading and the
wrong one for the record. A year later the question is often *"what exactly changed that month"*,
and `git diff <prev-tag>..<tag>` stops being convenient once the tags are buried under a rewritten
history, a squashed merge, or a repo move. The diff is cheap to store and impossible to reconstruct
faithfully later — so it is committed, not left to git archaeology.

Do **not** paste thousands of diff lines into `full-report.md`; it destroys the document's
readability. `15-patch.md` is the bridge: the per-area stat table plus a "notable hunks" list
pointing into the `.diff` files.

> **Note on history.** Before 2026-08 the scaffold emitted 15 numbered section files that were
> meant to be consolidated by hand. Neither month kept them — both consolidated to a single
> `exports/full-report.md` — so the script now generates that shape directly. If you find a
> `NN-*.md` file in an old month, it is a relic, not the convention.

## What it must contain

Follow the shape of [`reports/2026-08/exports/full-report.md`](../../reports/2026-08/exports/full-report.md)
— currently the most complete example. The header block, then:

| § | Section | The bar it has to clear |
|---|---|---|
| 1 | Executive summary | Someone who missed the month understands what shipped and how it's proven, in under a minute |
| 2 | Product goal & the problem | Why *this* month, and what breaks downstream if it doesn't land |
| 3 | AC delivered | A table: every acceptance criterion → the outcome → where it lives in code |
| 4 | Architecture & key decisions | Each ADR in one line of *consequence*, not restated title. Include the module-boundary statement |
| 5 | **Code — curated key sources** | The heart of the report. Real source, inline, with its comments |
| 6 | Testing / QA | Counts, levels, the gate command, and a **measured** NFR table — numbers, not "within budget" |
| 7 | Independent review | Rounds, verdicts, the substantive defects, and *why* it took the rounds it did |
| 8 | Verification — it actually runs | What was exercised against the real app, and **what was deferred, with the reason** |
| 9 | Release status | Merged + tagged, or explicitly not — plus anything blocking whoever opens the PR |
| 10 | Evidence index | The table that lets someone re-derive every claim above |
| 11 | Known issues & next month | Everything still owed, including debts carried from earlier months |

### §5 is the point

The report embeds **actual source code**, not a file list and not a summary of the code. Pick the
sources that carry the month's real decisions — the atomic write, the race fix, the guard that took
four rounds to get right — and paste them with their doc comments intact. The comments are usually
the most valuable part: they record *why* the shape is what it is.

This is what distinguishes the report from the changelog. The changelog tells a user what they can
now do. The report tells a future engineer why the code looks like that.

**Curation is not an excuse for gaps.** §5 selects, but it must not leave a *category* unrepresented.
Before calling it done, check that each of these appears somewhere:

- every **new module or package**, at least its shape;
- any change to a **frozen or shared component** — these get shown in full, however small, precisely
  because they cross a boundary the project promised not to cross casually;
- the **user-facing surface** — the view, the copy, the thing the user actually meets;
- at least one **real test**, with its comments (Month 1 and Month 2 both make this the closing
  subsection);
- the **build/config** change that turned the feature on.

State the coverage honestly at the top of §5 — "embeds ~900 of 6 306 changed lines" — and link the
archived diff for the rest. A reader who cannot tell whether they are seeing everything will assume
they are, and be wrong.

## Rules that keep it honest

1. **Numbers are measured, never asserted.** "Restore latency 14 ms against a 500 ms budget" — run
   it and quote it. If a budget was not measured, say it is unmeasured; do not imply it passed.
2. **Deferred work is named as deferred.** §8 must distinguish *verified against the running app*
   from *covered by tests only* from *not checked*. "Tests pass" is never written as "it works."
3. **Debts carry forward until cleared.** An owed item from an earlier month gets restated in §11
   every month until it is actually done, with the fact that it is overdue visible.
4. **Status is the truth at write time.** If the PR is not open and the tag does not exist, §9 says
   so. A report that reads as shipped when it is not is worse than no report.
5. **Cite by symbol, not by line number.** Line-number citations in prose go stale on the next edit.
   Name the function, the type, or the assertion message. (This rule was learned the expensive way —
   see `2026-08` §7.)

## Why this rule exists

FocusBar is built through an SDD pipeline that already produces a lot of per-feature paper — spec,
SAD, ADRs, review records. None of it is written from the vantage point of *the month is over, what
do we actually have?* The report is the only place the project answers that, and the only place the
uncomfortable answers (22 review rounds; the dogfood window never ran; the click-through smoke test
owed since July) are collected where they cannot be quietly dropped.
