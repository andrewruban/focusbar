---
status: Accepted
owner: "Architect / Tech Lead"
reviewers: ["Tech Lead"]
updated_at: "2026-08-04"
feature_size: "M"
ticket: "ROADMAP Month 2 — v0.2.0 persistence & restore (trust gate, N1)"
---

# 0002 — Hold the live snapshot and the completed-focus history in one transactional store

- **Status:** Accepted
- **Date:** 2026-08-04
- **Deciders:** Architect / Tech Lead, with the developer during the design walk

## Context

Two things must become durable: the **live snapshot** (exactly one, rewritten on every state
transition) and the **completed-focus history** (append-only, kept indefinitely). When a focus
finishes, both change at once — the record is added *and* the live snapshot moves past the
completion.

If those are two independent writes, a crash between them leaves the store inconsistent in one of two
directions, and the spec's exactly-once guarantee (AC-06) then has to be earned by dedupe logic at
restore. That logic is hard here for a concrete reason found during this design pass: the frozen
engine mints the two ids by **different rules**. A live completion emits a `FocusSession` with a
random `UUID()` (`Transitions.swift:49`), while a `reconcile`-emitted completion uses
`deterministicSessionID(capturedAt:planned:)` (`Transitions.swift:24`), and `Snapshot` carries no
session id to bridge them. The two values can never be compared. This is the open question the spec
carried into design (spec §8).

## Decision drivers

- Spec **AC-06** — a completed focus appears exactly once, even after a crash at the worst moment.
- Spec **AC-06b** — a crash may at most duplicate, never lose, a completed focus.
- Spec **§8 open question** — its recorded default was "make the record write and the snapshot advance a single atomic unit".
- **QG-2 Record integrity** (§1) — the record is exact; the Engineer's totals are truthful.
- Spec **AC-05b** — damage must cost only the damaged records, which rules out serialising the whole history as one blob.
- `docs/adr/0003-persistence-swiftdata.md` — SwiftData is the project-wide persistence convention already.
- Months 5 and 8 need aggregate queries over the history (today-view, analytics).

## Considered options

1. **One SwiftData store for both** — the history as many `FocusSession` rows, the live snapshot as a single row, committed together by one `save()` (one SQLite transaction).
2. **Split store: SwiftData history + an atomically-renamed JSON file for the live snapshot** — fast, small snapshot writes and physical isolation between snapshot corruption and the history.
3. **No SwiftData: a JSONL history file + a JSON snapshot file** — simplest to build and test, and `Snapshot` is already `Codable`. Selecting this would require **superseding the standing `docs/adr/0003`**, whose only sanctioned escape hatch is "drop to a direct SQLite store behind the same ports" — flat files are not on that path. Weighed as a deliberate reversal, not a free option.

## Decision outcome

**Chosen: Option 1 — one SwiftData store.** It is the only option in which the record and the
snapshot advance commit atomically, which dissolves the identity problem instead of solving it: with
no window between the two writes, restore never encounters a "was this already recorded?" question,
so the mismatched-UUID problem never needs an answer. Options 2 and 3 both keep the window open and
would require building dedupe logic across two incompatible id schemes — the most error-prone code in
the feature, in the one month whose entire purpose is trustworthiness. Option 1 also honours the
standing project convention and leaves Month 5's aggregations queryable.

## Consequences

**Positive**
- Spec AC-06 is satisfied structurally; AC-06b's ordering requirement is met trivially because there is no ordering — there is one commit.
- The spec's §8 open question is closed by construction rather than by a dedupe algorithm.
- Row-level storage satisfies AC-05b (damage is bounded to affected rows) and keeps Month 5/8 queries native.
- Consistent with `docs/adr/0003`; no standing ADR needs superseding.

**Negative**
- The ≤50 ms per-transition write budget (spec §6) is tighter against SwiftData than against a small file write, and must be *measured*, not assumed — §10 QG-3 makes that an explicit verification step.
- Corruption of the database **file** (as opposed to a row) takes the snapshot and the history down together, so AC-05's "history remains intact and unaffected" holds at row granularity, not file granularity. This limit is recorded as a risk in §11 rather than papered over.

**Neutral**
- Writes must run off the main actor to meet the latency budget; the store adapter therefore owns its own model context rather than sharing the UI's.
- Moving to a split store later is possible but would reopen the identity question — that is the point of recording this decision.

## Links

- Spec: [[../spec.md]] — AC-06, AC-06b, AC-05b, §8
- SAD: [[../sad.md]] §4
- Related: [[0003-put-the-swiftdata-adapter-in-a-new-focusdata-package]], `docs/adr/0003-persistence-swiftdata.md`
