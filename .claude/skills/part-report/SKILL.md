---
name: part-report
description: >
  Use to produce FocusBar's release-part technical report — scaffold the patch artifacts AND fill the
  report with real, measured evidence. A part is one committed product-development step, applied
  after its predecessor in the sequence. Triggers on "create a report", "create the report", "write the part report",
  "part report", "report for part {N}", "make the report", "/part-report",
  "створи звіт", "звіт за фічу", "напиши звіт по частині". Runs `make report` for the scaffold, then
  gathers the evidence itself — re-runs the gate, extracts the measured NFR numbers, reads the review
  records, computes the diff coverage — and drafts all 11 sections. Ends by stating plainly what is
  still owed. Do NOT use for the per-feature changelog (that is `/sdd:ship`) or the roadmap.
---

# Release part report

The convention is [`docs/conventions/part-reports.md`](../../../docs/conventions/part-reports.md);
the reference implementations are [`reports/part2/`](../../../reports/part2/) and
[`reports/part3/`](../../../reports/part3/). Read the convention before drafting — this file is the
procedure, that one is the standard.

**The scaffold is 5% of the job.** `make report` produces the patch, raw diff, path map, application
guide, and two prose skeletons.
A report is not "created" until §5 embeds real code, §6 carries measured numbers, and §8 separates
what was actually run from what was deferred. Never report success on the scaffold alone.

## 1. Resolve the part and range

Default to the next unused part number. A new part has exactly one source range: `HEAD^..HEAD`.
It is not a release-long archive, and neither a tag nor `FROM` / `TO` arguments may widen it.
Before generating, confirm that `HEAD` is the one committed product-development step being
documented. A part number is a one-way door: its folder and manifest record are immutable.

```bash
ls reports/ | grep '^part'          # which part numbers already exist
git log -1 --oneline HEAD           # the one code commit to archive
git diff --stat HEAD^..HEAD -- App Packages project.yml Makefile
```

If `reports/partN` already exists, do not regenerate or overwrite it. Fix or extend the report in a
new, explicit follow-up instead. **Never merge two different development steps into one part.**

## 2. Scaffold

```bash
make report                       # next part from HEAD^..HEAD
make report PART=8                # explicit next part number
```

The generator creates the canonical mail patch, raw diff, patch paths, prose skeletons, and a
`reports/series.tsv` row with immutable endpoint SHAs. Commit those generated artifacts before the
next code step. The generated part is a patch in a sequence, so its `PATCH.md` must identify and
require the preceding part.

## Delivery-folder privacy

Content in `reports/partN/` **must not name or link to a later part**. Do not write a “Next — Part
…” section, a future-part index, or prose that announces later prepared work. The one exception is
the immediate predecessor in `PATCH.md`, because it is required to apply the patch in sequence.
Keep the full internal delivery plan only in `reports/README.md`, `reports/series.tsv`, and project
documentation outside the delivery folder.

## 3. Gather the evidence — measure, never assert

Every number in the report is something you ran. Collect before drafting:

```bash
make vet && make test                    # the gate — record the real result, including failures
git diff HEAD^..HEAD --shortstat -- App Packages project.yml Makefile
git log -1 --oneline HEAD
ls docs/features/*/adr/                  # the ADRs to summarise by consequence
ls docs/features/*/_review/              # rounds + verdicts
```

The performance tests print their measurements, which `-quiet` hides — get the real figures:

```bash
swift test --package-path Packages/FocusData --no-parallel 2>&1 | grep -E "p50|per-record"
xcodebuild test -project FocusBar.xcodeproj -scheme FocusBar -destination 'platform=macOS' \
  -only-testing:FocusBarTests/RestoreLatencyTests 2>&1 | grep "restore with"
```

**Run the app, not just the tests** (§8 depends on this). `make run-signed` for anything touching
the sandbox — App Sandbox only activates on a signed binary. Record what you actually observed, and
what you could not.

## 4. Draft the eleven sections

Follow the skeleton's inline comments and the convention's section table. The three that carry the
report's value, and the ways they go wrong:

- **§5 Code** — embed *real source with its doc comments*, not summaries. Curation is fine;
  unrepresented **categories** are not. Confirm each appears: every new module; any change to a
  frozen/shared component (show in full, however small); the user-facing surface and its copy; at
  least one real test with its comments; the build/config change that turned the feature on. State
  the coverage honestly at the top ("embeds N of M changed lines, counted by lines inside fenced
  code blocks — not estimated"). A reader who cannot tell whether they are seeing everything will
  assume they are, and be wrong.
- **§6 NFRs** — measured values or the word "unmeasured". Never imply a budget passed.
- **§8 Verification** — separate *run against the real app* from *covered by tests* from *not
  checked*. "Tests pass" is never written as "it works". Name each deferral and its reason.

Then `15-patch.md`: the stat table arrives pre-filled; add the "what it is" column and the
notable-hunks list — for each, *why* it is worth reading (the decision it carries, or the review
finding that forced its shape).

## 5. Carry the debts forward

Re-read the previous part's §11 and restate anything still open, with the fact that it is overdue
visible. A debt that quietly disappears between reports is the failure this section exists to
prevent. Check the feature's `spec.md` §8 open questions too.

## 6. Close honestly

Report: the three file paths, the gate result, what was verified against the running app, and —
explicitly — **what is still owed**. If the report is a skeleton with sections unfilled, say that
plainly rather than calling it done. Then validate the sequence before committing:

```bash
bash scripts/reports/test-report-contract.sh
make verify-report-series
```

## Conventions this repo enforces

- **Cite by symbol, not line number** — line numbers in prose go stale on the next edit. This was
  learned expensively; see `reports/part2/` §7.
- **Never paste thousands of diff lines into the report** — `diffs/code.diff` holds them,
  `15-patch.md` maps them.
- Keep the canonical artifact set generated by `make report`; add standalone evidence only when it
  backs a specific claim (e.g. `ac-08-sandbox-container-evidence.md`).
- **One committed product step per part, always** — never share a part across two commits. The
  source patch is applied after its listed predecessor, in manifest order.
- **Delivery-folder privacy** — the part must not name or link to a later part; run the report
  contract before committing to enforce this.
