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

```
reports/<YYYY-MM>/exports/full-report.md      ← the report; this single file IS the month's record
reports/<YYYY-MM>/<other evidence>.md         ← standalone evidence (e.g. an AC verification run)
```

`scripts/reports/create-monthly-report.sh <YYYY-MM>` scaffolds 15 numbered section files plus
`work-log.md` and evidence subfolders. It is **optional** — a drafting aid. The committed end state
is the single consolidated `exports/full-report.md`, which is what both `2026-07` and `2026-08` look
like. Use the script if the blank page is hard; delete the scaffolding when you consolidate.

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
