# Security / Reliability — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Posture

FocusBar is **local-first, offline, single-user, sandboxed**. There is no network, no account, no server, no PII beyond an optional opaque task title held in memory. The July surface is a pure library — the attack surface is effectively **integrity edges**, not remote threats.

## Reliability is the headline (N1 — "never lose a session")

The whole month was structured around one reliability guarantee: an in-progress session must survive quit + sleep/wake. This is realised in `reconcile` and is the most-tested code in the repo.

- **Deterministic restore** — `reconcile(snapshot, now)` is a pure total function; identical inputs → identical state (100% of runs, KPI met).
- **Restore matrix** — ≥12 scenarios (focus not-passed / passed-with-overtime / passed-overtime-off; overtime; break passed/not; paused; awaitingNext; idle) all green.
- **Never silently lose a session** — the overtime-off past-deadline restore path *emits* the completed `FocusSession` rather than dropping it (AC-10).

## Validation & guards

- **Input guard (AC-07):** non-positive focus duration → typed `TimerError.nonPositiveFocusDuration`, at every focus entry (including auto-start chaining, so a bad duration can't drive a livelock).
- **Illegal-transition safety (AC-08):** every command in every state is a valid transition or a silent no-op — exhaustively tested; the engine never crashes on any command sequence.

## Robustness / abuse cases (integrity edges)

| Edge | Handling | Test |
|---|---|---|
| Malformed / foreign snapshot on restore | validity gate → reset to `idle`, no crash | `ReconcileScenariosTests` (AC-14) |
| System clock moved backward | elapsed clamped ≥ 0; no negative remaining/overtime | `TickTests` / `ReconcileTests` (AC-11) |
| Future snapshot timestamp | **not** a reset — clamp applies, session preserved (N1 > reset) | reconcile suite (AC-14) |
| Extremely long sleep past zero | lands in valid overtime, no overflow | reconcile suite |
| Rapid / duplicate commands | guarded/idempotent via transition rules | transition-safety suite |

## Sandbox / entitlements

- **Not yet applicable** (no app bundle). App Sandbox will be enabled with the app target; global hotkeys (later) must use sandbox-safe event monitors (no Accessibility permission) — decided in the architecture map.

## Dependencies

- **Zero third-party dependencies** — the engine uses only the Swift standard library and Swift Testing. Nothing to audit, no supply-chain surface this month.

## Backup / data-reset

- N/A — nothing persisted yet. The engine's `cancel` (reset-to-idle, discard segment) and reset-to-idle-on-corrupt-snapshot are the in-engine analogues.

## Security review verdict

**N/A** — sandboxed, offline, single local user, no accounts, no PII, no network (v1 plan §9, N4). Re-evaluate when persistence (Month 2) and, later, StoreKit land.

## Known risks / future

- Extreme-sleep overtime cap is an open question (spec §8) — currently uncapped by decision.
- First real security-relevant surface is persistence (Month 2): atomic writes are the reliability requirement there.
