---
status: Living
updated_at: "2026-09-25"
---

# Domain Context — session-flow

## Glossary

- Chained focus — a focus session started via startNext() or autoStartNextFocus/autoStartBreak (not manually via start() from .idle); it inherits the focus intent of the previous focus at the app layer, because the frozen startNext() does not accept a title directly. NOT manually-started focus (from .idle via start(), which receives its title directly from the engine).
- Focus intent — an optional one-line task name the user may enter before starting a focus session; stored as FocusSession.title and Snapshot.title in the frozen FocusCore. NOT post-session note (that is written after the session ends and describes the outcome, not the intent).
- Live completion — a FocusSession emitted while the app was actively running in real time (the ordinary path). NOT reconciled completion.
- Post-session note — optional one-line text about what was done, which the user may add after a focus session ends; stored in the app + persistence layer, NOT in the frozen FocusCore. NOT focus intent (that is entered before the start and describes the intent, not the outcome).
- Reconciled completion — a FocusSession materialized after the fact by TimerEngine.reconcile() at relaunch or wake-from-sleep, for a session that ended while the app was not observing it. No notification or sound fires for it at all. NOT live completion.
- Recent-task history — a local list of focus-intent names, capped at the 20 most recent unique (case-insensitive) entries, that feeds autocomplete when entering a new intent. NOT session history / worklog (the full log of completed sessions from the Today view, Month 5 — this term is only the list of text names for autocomplete).
