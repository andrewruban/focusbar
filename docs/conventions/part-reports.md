# Convention — the release part report

**Rule: every shipped feature/release gets a report. Writing it is part of shipping, not something
that happens afterwards if there's time.**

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

**Every feature/release gets its own part — never shared, however close together they ship.**
Parts are numbered sequentially (part1, part2, part3, …) by the order features ship, **not keyed
to calendar time**: two features can merge in the same week (as parts 2 and 3 both did, in August
2026) and each still gets its own folder. This replaced an earlier calendar-month-keyed convention
(`reports/<YYYY-MM>/`) that forced two unrelated features to share one report the one time it
happened — see the "Note on history" below.

## Where it goes

### The canonical artifact set — five files

Every part produces the following artifacts. The canonical delivery artifact is the mail-format
patch, not an archive-only raw diff.

```
reports/part<N>/
├── exports/full-report.md     the report — what we did, 11 sections
├── PATCH.md                  exact prerequisite, apply, verify, and rollback instructions
├── patches/part<N>.patch     canonical patch, applied with git am --3way
├── diffs/code.diff           review-friendly raw diff of the canonical patch
├── patch-paths.txt           source paths owned by this increment
├── 15-patch.md               optional historical hunk map
└── SUMMARY.txt                1-3 plain-text sentences — what this part's code is about
```

`PATCH.md` must state the predecessor (or historical base), a narrow incremental goal, and the gate
command. Every other delivery artifact must stand on its own and must not name or link to a later
part. A recipient must not need a later part to compile the applied increment.

Do not include a “Next — Part …” section, a future-part index, or an announcement of later prepared
work anywhere in `reports/partN/`. The immediate predecessor is permitted only in `PATCH.md` and
technical patch metadata. Keep the internal delivery plan in `reports/README.md`,
`reports/series.tsv`, or documentation outside the folder.

For an implementation increment the gate must build the production app. A test-only increment may
use the production build until the final test bundle is complete; the final part in a test series
must run the full `make test` gate and state that earlier test increments are not independently
test-executable.

`part3` is a documented historical exception: it was sent before this contract and is preserved
unchanged. Its app source becomes buildable at the first subsequent delivery boundary, `part4`.

`SUMMARY.txt` exists for a fast scan across `reports/` without opening any part's full report —
plain text, no markdown, 1–3 sentences, written for someone deciding whether to open the part at
all. It describes only the current increment; it never points to another part.

Anything else in the folder is a **standalone evidence file**, added only when a specific claim
needs backing (e.g. `ac-08-sandbox-container-evidence.md` in `reports/part2/`, which records a
verification run that would not otherwise be reproducible). Do not scaffold empty `test-results/`,
`diagrams/`, or per-area diff folders — an empty directory is not evidence, it is noise.

### `reports/README.md` — the send-status index

Whether a part has actually been sent (to whoever reports go to) is tracked in **one file**,
[`reports/README.md`](../../reports/README.md), not in the part's own folder name or content.
Update that one table when a part goes out. This is deliberate: a part's folder name is linked from
several places (other parts' headers, this doc, `CLAUDE.md`, `README.md`) — encoding status in the
name (`part1-done`) would mean re-fixing every link each time status changes. Status is metadata
about the part, not identity of the part, so it lives separately.

### Legacy archive pattern — split code chunks (do not use for new reports)

A feature whose diff is large enough that `diffs/code.diff` stopped being a readable single sitting
(target: **each chunk ≈15–20 A4 pages, roughly 1,300–2,000 diff lines at ~100 lines/page**) spans
**multiple consecutive parts** — `settings-presets` (`v0.3.0`) is the reference example, spanning
parts 3–7 (its 8,314-line diff split into five chunks by architecture layer: new modules, extensions
to existing files, and three test groupings).

This historical shape is retained only to explain the already-sent `settings-presets` report.
**Do not use it for a new feature.** New parts must have their own report and canonical patch.
The legacy narrative did not split: one feature got exactly one 11-section report — written
in the *first* part number the feature occupies (`settings-presets`' narrative lives in `part3`,
not duplicated across parts 4–7). Splitting the narrative into partial copies was considered and
rejected: it would either duplicate the AC table/architecture/review-round account across every
chunk (drift risk — the same finding restated five times, five chances for the copies to disagree)
or truncate them arbitrarily (the AC table doesn't have a natural byte-1500 cut point). The whole
point of §5's curation is *code read alongside its narrative* — detaching a diff chunk from the
narrative that explains it defeats that.

**Each subsequent legacy part got only the code artifacts** — `15-patch.md` (a real patch
map: per-file breakdown, notable hunks, regeneration command scoped to exactly that chunk's file
list) and `diffs/code.diff` (that chunk's exact diff — the five chunks together reconstruct the
whole feature's diff with **zero overlap and zero gaps**; verify this with `grep -c '^diff --git'`
across the chunks vs. the unsplit range before calling the split done). `exports/full-report.md` in
these parts is a short stub pointing back to the narrative part — not empty, not a duplicate, just
enough to orient a reader who opened this folder directly.

**Chunk boundaries follow architecture, not a blind line-count cut.** Never split a single file's
diff across two parts. Group by logical cohesion first (new modules together, extensions to
existing files together, tests grouped by what they exercise) and let the resulting sizes fall
where they do — close to the 15–20pp target is the goal, not a hard requirement each chunk must hit
exactly. This legacy arrangement must not be copied into a new delivery folder: a modern part keeps
its own narrative and must not index, link to, or announce later parts.

This is the one exception to "every feature/release gets its own part" above: it does not mean the
*feature* spans multiple parts conceptually (there is still exactly one `v0.3.0`, one PR, one
narrative) — only that its *code archive* does, for the same reason `15-patch.md` exists at all:
a reader should never have to choose between "read everything" and "read nothing."

### Generating it

**With Claude Code**, say *"create a report"* — the `part-report` skill
(`.claude/skills/part-report/SKILL.md`) scaffolds the artifacts, gathers the evidence itself
(re-runs the gate, extracts the measured NFR figures, reads the review records, computes diff
coverage), drafts all eleven sections, and closes by stating what is still owed.

**By hand**, one command produces all three:

```bash
make report                     # next unused part, generated from HEAD^..HEAD
make report PART=8              # explicit next part number, same one-commit rule
```

(`make report` wraps `./scripts/reports/create-part-report.sh <PART>`, which you can also call
directly — `PART` accepts a bare number or a `partN` spelling.) `PART` defaults to the
next number not already used under `reports/`. The part is always exactly the already-committed
product change at `HEAD^..HEAD`; the manifest records both endpoint SHAs, not moving `HEAD` names.

- A new folder is created once. Re-running for that part is rejected: a part is an immutable,
  one-commit archive, not a mutable release bundle.
- `15-patch.md`'s per-area stat table is **auto-filled** from `git diff --shortstat` at scaffold
  time, so the numbers start correct.

Run it immediately after the one code commit, then commit the generated report artifacts before
starting the next code step. The report skeleton carries the section-by-section bar as inline
comments, so filling it in is transcription plus judgement, not archaeology.

The diff is scoped to `App/`, `Packages/`, `project.yml`, `Makefile` — the project's own source.
It deliberately excludes `reports/`, since an unscoped diff would archive a previous run's own
output and compound on every regeneration (measured: 31 k → 69 k lines in one re-run).

### Why the archived diff is required

The report's §5 embeds *curated* code — the hunks that carry a decision — which is typically
5–20 % of what changed (part2: 637 of 6 306 lines, ~10 %; part3: 368 of ~8 300 lines, ~4.4 %, being
even more test-weighted). That is the right ratio for reading and the wrong one for the record. A
year later the question is often *"what exactly changed in that part"*, and `git diff
<prev-tag>..<tag>` stops being convenient once the tags are buried under a rewritten history, a
squashed merge, or a repo move. The diff is cheap to store and impossible to reconstruct faithfully
later — so it is committed, not left to git archaeology.

Do **not** paste thousands of diff lines into `full-report.md`; it destroys the document's
readability. `15-patch.md` is the bridge: the per-area stat table plus a "notable hunks" list
pointing into the `.diff` files.

> **Note on history.** Before August 2026 the scaffold emitted 15 numbered section files that were
> meant to be consolidated by hand; neither of the first two reports kept them — both consolidated
> to a single `exports/full-report.md` — so the script generates that shape directly. Separately,
> reports were briefly keyed to calendar month (`reports/<YYYY-MM>/`) rather than to the release —
> that shape forced `v0.2.0` (session-persistence) and `v0.3.0` (settings-presets) to share one
> `reports/2026-08/` folder purely because both merged in the same August. That folder was split
> back into `reports/part2/` and `reports/part3/` and the convention changed to the part-numbering
> scheme described here, specifically so two features landing close together never have to share a
> report again. If you find a `NN-*.md` file, or a `reports/<YYYY-MM>/` folder, it is a relic of one
> of those two earlier shapes, not the current convention.

## What it must contain

Follow the shape of [`reports/part2/exports/full-report.md`](../../reports/part2/exports/full-report.md)
or [`reports/part3/exports/full-report.md`](../../reports/part3/exports/full-report.md) — the two
most complete examples. The header block, then:

| § | Section | The bar it has to clear |
|---|---|---|
| 1 | Executive summary | Someone who missed this part understands what shipped and how it's proven, in under a minute |
| 2 | Product goal & the problem | Why *this* part, and what breaks downstream if it doesn't land |
| 3 | AC delivered | A table: every acceptance criterion → the outcome → where it lives in code |
| 4 | Architecture & key decisions | Each ADR in one line of *consequence*, not restated title. Include the module-boundary statement |
| 5 | **Code — curated key sources** | The heart of the report. Real source, inline, with its comments |
| 6 | Testing / QA | Counts, levels, the gate command, and a **measured** NFR table — numbers, not "within budget" |
| 7 | Independent review | Rounds, verdicts, the substantive defects, and *why* it took the rounds it did |
| 8 | Verification — it actually runs | What was exercised against the real app, and **what was deferred, with the reason** |
| 9 | Release status | Merged + tagged, or explicitly not — plus anything blocking whoever opens the PR |
| 10 | Evidence index | The table that lets someone re-derive every claim above |
| 11 | Known issues & what's next | Everything still owed, including debts carried from earlier parts |

### §5 is the point

The report embeds **actual source code**, not a file list and not a summary of the code. Pick the
sources that carry this part's real decisions — the atomic write, the race fix, the guard that took
several rounds to get right — and paste them with their doc comments intact. The comments are
usually the most valuable part: they record *why* the shape is what it is.

This is what distinguishes the report from the changelog. The changelog tells a user what they can
now do. The report tells a future engineer why the code looks like that.

**Curation is not an excuse for gaps.** §5 selects, but it must not leave a *category* unrepresented.
Before calling it done, check that each of these appears somewhere:

- every **new module or package**, at least its shape;
- any change to a **frozen or shared component** — these get shown in full, however small, precisely
  because they cross a boundary the project promised not to cross casually;
- the **user-facing surface** — the view, the copy, the thing the user actually meets;
- at least one **real test**, with its comments (parts 1–3 all make this a closing subsection);
- the **build/config** change that turned the feature on.

State the coverage honestly at the top of §5 — "embeds ~370 of 8 300 changed lines (~4.4 %), counted
by lines inside fenced code blocks, not estimated" — and link the archived diff for the rest. A
reader who cannot tell whether they are seeing everything will assume they are, and be wrong.

## Rules that keep it honest

1. **Numbers are measured, never asserted.** "Restore latency 14 ms against a 500 ms budget" — run
   it and quote it. If a budget was not measured, say it is unmeasured; do not imply it passed.
2. **Deferred work is named as deferred.** §8 must distinguish *verified against the running app*
   from *covered by tests only* from *not checked*. "Tests pass" is never written as "it works."
3. **Debts carry forward until cleared.** An owed item from an earlier part gets restated in §11
   every part until it is actually done, with the fact that it is overdue visible.
4. **Status is the truth at write time.** If the PR is not open and the tag does not exist, §9 says
   so. A report that reads as shipped when it is not is worse than no report.
5. **Cite by symbol, not by line number.** Line-number citations in prose go stale on the next edit.
   Name the function, the type, or the assertion message. (This rule was learned the expensive way —
   see `reports/part2/` §7.)

## Why this rule exists

FocusBar is built through an SDD pipeline that already produces a lot of per-feature paper — spec,
SAD, ADRs, review records. None of it is written from the vantage point of *this part is over, what
do we actually have?* The report is the only place the project answers that, and the only place the
uncomfortable answers (22 and 17 review rounds; the dogfood window never ran; the click-through
smoke test owed since Part 1) are collected where they cannot be quietly dropped.
