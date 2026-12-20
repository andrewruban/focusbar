# Autonomous Report Patches Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Convert release reports into an installable, verified, sequential Git patch series while preserving the already-sent part3 artifacts.

**Architecture:** A `reports/series.tsv` manifest describes the only accepted order, initial Git base, source paths, and verification command. A reconstruction script creates one synthetic commit per part in a disposable worktree and exports a mail-format patch; a verifier applies those patches in order to a second disposable worktree and runs the gate at every boundary. Parts 4–7 are regrouped so no patch references a file first introduced by a future patch.

**Tech Stack:** Bash, Git worktrees, `git apply`, `git am`, `git format-patch`, Make, Swift/Xcode build gate.

**Spec:** `docs/superpowers/specs/2026-09-06-autonomous-report-patches-design.md`

## Global Constraints

- Preserve every existing file beneath `reports/part3/` byte-for-byte because part3 was sent.
- Do not rewrite `main`, release tags, or historical feature commits.
- Canonical patches must be mail-format files usable with `git am`.
- Every report part must name its prerequisite, purpose, apply command, rollback command, and gate.
- Every part must build and pass `make test` immediately after application in sequence.
- No source file may first appear in a later part than a file that imports or calls it.

---

### Task 1: Define the sequence manifest and public report contract

**Files:**
- Create: `reports/series.tsv`
- Create: `reports/PATCH-SERIES.md`
- Modify: `docs/conventions/part-reports.md`
- Modify: `reports/README.md`
- Modify: `CLAUDE.md`
- Modify: `Makefile`

**Interfaces:**
- Produces: TSV columns `part`, `parent`, `source_paths`, `gate`, `status` consumed by both report scripts.
- Produces: `make verify-report-series`, which invokes `scripts/reports/verify-patch-series.sh reports/series.tsv`.

- [ ] **Step 1: Write a failing manifest-contract check**

Create `scripts/reports/test-report-contract.sh` with assertions that `reports/series.tsv` has parts 1–7 in order, part3 is `sent`, part4 names part3 as its parent, and every row has `patches/partN.patch` plus `PATCH.md`.

```bash
require_line $'4\tpart3\t' reports/series.tsv
require_file reports/part4/patches/part4.patch
require_file reports/part4/PATCH.md
```

- [ ] **Step 2: Run it to verify it fails**

Run: `bash scripts/reports/test-report-contract.sh`

Expected: failure because neither manifest nor canonical patch files exist.

- [ ] **Step 3: Create the manifest and public contract**

Use the initial parent `6a723a9` for part1, `v0.1.0` for part2, and `3f82fd6` for part3. Set part4’s parent to `part3`, part5’s to `part4`, part6’s to `part5`, and part7’s to `part6`. Record `make test` in every row. Mark only part3 `sent`; part4–7 are `pending`.

Document that `patches/partN.patch` is the canonical delivery artifact, `diffs/code.diff` is a readable derivative, and `git am --3way` is the application command. Delete the convention section that permits archive-only chunks and replace it with the sequential patch contract.

- [ ] **Step 4: Wire the verifier target**

Add exactly this Make target:

```make
.PHONY: verify-report-series
verify-report-series:
	./scripts/reports/verify-patch-series.sh reports/series.tsv
```

- [ ] **Step 5: Run the contract check**

Run: `bash scripts/reports/test-report-contract.sh`

Expected: PASS for the manifest and part directories; later tasks populate the patch files before the full verifier runs.

- [ ] **Step 6: Commit**

```bash
git add reports/series.tsv reports/PATCH-SERIES.md docs/conventions/part-reports.md reports/README.md CLAUDE.md Makefile scripts/reports/test-report-contract.sh
git commit -m "docs(reports): define sequential patch contract"
```

### Task 2: Build the deterministic patch reconstruction tool

**Files:**
- Create: `scripts/reports/rebuild-patch-series.sh`
- Modify: `scripts/reports/test-report-contract.sh`

**Interfaces:**
- Consumes: `reports/series.tsv`, legacy source diffs, and current project Git objects.
- Produces: `reports/partN/patches/partN.patch`, `reports/partN/PATCH.md`, and raw `diffs/code.diff` for unsent parts.
- Must never modify: `reports/part3/**`.

- [ ] **Step 1: Extend the failing shell check**

Add a temporary-repository test that passes a fixture manifest with one source diff to `rebuild-patch-series.sh`, then asserts that the output begins with `From ` and is accepted by `git am --3way`.

```bash
head -n 1 "$fixture/reports/part1/patches/part1.patch" | grep -q '^From '
git -C "$consumer" am --3way "$fixture/reports/part1/patches/part1.patch"
```

- [ ] **Step 2: Run the check to verify it fails**

Run: `bash scripts/reports/test-report-contract.sh`

Expected: failure because `rebuild-patch-series.sh` does not exist.

- [ ] **Step 3: Implement reconstruction in a disposable worktree**

The script must parse tab-separated rows, create a `mktemp -d` root, create each worktree from the initial base or the preceding reconstructed worktree, apply only that row’s listed source files, create a synthetic commit using `git -c commit.gpgSign=false commit`, and write the canonical mail patch using:

```bash
git -C "$worktree" format-patch --stdout --no-signature HEAD^..HEAD > "$repo/reports/part$part/patches/part$part.patch"
git -C "$worktree" diff HEAD^ HEAD -- App Packages project.yml Makefile > "$repo/reports/part$part/diffs/code.diff"
```

Use `trap` to remove all temporary worktrees and temporary directories. Refuse to write any `reports/part3` path. Create `PATCH.md` from a template that includes the exact `git am --3way` command, predecessor part, rollback `git am --abort` command, and gate command.

- [ ] **Step 4: Run the fixture check**

Run: `bash scripts/reports/test-report-contract.sh`

Expected: PASS; the exported fixture patch applies through `git am`.

- [ ] **Step 5: Commit**

```bash
git add scripts/reports/rebuild-patch-series.sh scripts/reports/test-report-contract.sh
git commit -m "feat(reports): reconstruct mail-format patch series"
```

### Task 3: Regroup settings-presets into dependency-safe patches

**Files:**
- Modify: `reports/series.tsv`
- Modify: `reports/part4/diffs/code.diff`
- Modify: `reports/part5/diffs/code.diff`
- Modify: `reports/part6/diffs/code.diff`
- Modify: `reports/part7/diffs/code.diff`

**Interfaces:**
- Consumes: the source state after part3 and the full `3f82fd6..37030c0` change.
- Produces: an ordered source partition where `App/FocusBarTests/Support/ViewTreeSearch.swift` belongs to part5.

- [ ] **Step 1: Add the forward-dependency regression assertion**

Add to `test-report-contract.sh` a check that part5’s source list contains `ViewTreeSearch.swift`, part7’s list does not, and each part’s raw diff can apply after all prior patches in the fixture sequence.

```bash
require_line 'App/FocusBarTests/Support/ViewTreeSearch.swift' "$part5_paths"
reject_line 'App/FocusBarTests/Support/ViewTreeSearch.swift' "$part7_paths"
```

- [ ] **Step 2: Run it to verify it fails**

Run: `bash scripts/reports/test-report-contract.sh`

Expected: failure because ViewTreeSearch is currently in part7 while part5 calls it.

- [ ] **Step 3: Update semantic file groups**

Keep all current production files in part4. Add `App/FocusBarTests/Support/ViewTreeSearch.swift` to part5 alongside the render-site suites. Keep the two existing-suite extensions in part6. Keep the remaining test files in part7 and remove the helper from that group. Regenerate unsent raw diffs with `rebuild-patch-series.sh`; do not change part3’s archive.

- [ ] **Step 4: Run the dependency check**

Run: `bash scripts/reports/test-report-contract.sh`

Expected: PASS; no part references a helper introduced in a later part.

- [ ] **Step 5: Commit**

```bash
git add reports/series.tsv reports/part{4,5,6,7}/diffs/code.diff scripts/reports/test-report-contract.sh
git commit -m "fix(reports): remove forward patch dependency"
```

### Task 4: Make every part independently describable for delivery

**Files:**
- Create: `reports/part1/patches/part1.patch`, `reports/part1/PATCH.md`
- Create: `reports/part2/patches/part2.patch`, `reports/part2/PATCH.md`
- Create: `reports/part3/patches/part3.patch`, `reports/part3/PATCH.md`
- Create: `reports/part{4,5,6,7}/patches/partN.patch`, `reports/part{4,5,6,7}/PATCH.md`
- Modify: `reports/part{4,5,6,7}/exports/full-report.md`
- Modify: `reports/part{4,5,6,7}/15-patch.md`
- Modify: `reports/part1/SUMMARY.txt`
- Modify: `reports/part2/SUMMARY.txt`

**Interfaces:**
- Consumes: reconstructed patch chain from Task 2.
- Produces: one standalone delivery package per part, with `PATCH.md` as its install guide.

- [ ] **Step 1: Add report-content assertions**

Require each `PATCH.md` to include `Prerequisite`, `Apply`, `Verify`, and `Rollback`. Require each part4–7 report to have all eleven numbered sections and reject the phrase `no separate narrative`.

- [ ] **Step 2: Run assertions to verify they fail**

Run: `bash scripts/reports/test-report-contract.sh`

Expected: failure because parts4–7 contain narrative stubs and no `PATCH.md` files.

- [ ] **Step 3: Generate canonical patches and write guides**

Run the reconstruction script for parts 1–7. Preserve every original `reports/part3/**` file; only add its new `patches/part3.patch` and `PATCH.md`. For part1, add its missing raw diff and retain the existing full report. Remove the accidental `Napisanie AUTORSKIE;` prefix from only unsent/unsent-summary text; do not alter part3’s sent summary.

- [ ] **Step 4: Replace part4–7 stubs with their own reports**

For each report include: its exact incremental goal; prerequisite part; files changed; acceptance criteria limited to that increment; architecture boundary; curated code references; test/gate result; release state `pending delivery`; evidence index; and known work required by the next part. Do not describe a later increment as delivered.

- [ ] **Step 5: Run report-content assertions**

Run: `bash scripts/reports/test-report-contract.sh`

Expected: PASS; each part is self-explanatory without a link to part3’s narrative.

- [ ] **Step 6: Commit**

```bash
git add reports
git commit -m "docs(reports): make release parts independently deliverable"
```

### Task 5: Verify the real series end to end

**Files:**
- Create: `scripts/reports/verify-patch-series.sh`
- Modify: `scripts/reports/test-report-contract.sh`

**Interfaces:**
- Consumes: `reports/series.tsv` and canonical mail patches.
- Produces: exit status 0 only if each patch applies in order, source diffs match, and `make test` passes at every boundary.

- [ ] **Step 1: Add a failing verifier fixture**

The fixture must corrupt one patch hunk and assert that the verifier returns non-zero before calling the gate.

```bash
if bash scripts/reports/verify-patch-series.sh "$broken_manifest"; then
  echo 'expected broken patch verification to fail' >&2
  exit 1
fi
```

- [ ] **Step 2: Run it to verify it fails**

Run: `bash scripts/reports/test-report-contract.sh`

Expected: failure because the verifier has not been implemented.

- [ ] **Step 3: Implement the verifier**

Create a temporary detached worktree at the initial manifest parent. For each row: run `git am --3way --no-gpg-sign`, compare `git diff HEAD^ HEAD -- App Packages project.yml Makefile` to that part’s `diffs/code.diff`, run the row’s `make test` command, then continue from the resulting worktree `HEAD`. On any failure, print the part number and retain the failure output; cleanup with a shell `trap`.

- [ ] **Step 4: Run the fixture and full verifier**

Run: `bash scripts/reports/test-report-contract.sh && make verify-report-series`

Expected: fixture rejects corruption; real sequence applies and all seven part boundaries pass `make test`.

- [ ] **Step 5: Run repository hygiene checks**

Run: `git diff --check && git status --short`

Expected: no whitespace errors; only intentional report/script/document changes before commit.

- [ ] **Step 6: Commit**

```bash
git add scripts/reports/verify-patch-series.sh scripts/reports/test-report-contract.sh Makefile reports
git commit -m "test(reports): verify autonomous patch series"
```

### Task 6: Final audit and delivery handoff

**Files:**
- Modify: `reports/README.md`
- Modify: `CHANGELOG.md`

**Interfaces:**
- Consumes: successful series verifier.
- Produces: a human-readable handoff that says part3 was already delivered and part4 is the next patch to send.

- [ ] **Step 1: Add the send-order note**

State in `reports/README.md` that the recipient who has applied part3 must receive part4 next, then parts 5–7 in order. Leave part3’s sent date unchanged and parts4–7 as unsent.

- [ ] **Step 2: Run the final verification**

Run: `make verify-report-series && git diff --check`

Expected: all patch applications, gates, and formatting checks pass.

- [ ] **Step 3: Commit**

```bash
git add reports/README.md CHANGELOG.md
git commit -m "docs(reports): document patch delivery order"
```
