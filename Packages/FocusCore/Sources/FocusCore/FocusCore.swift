// FocusCore — the timer-core engine (SDD feature `timer-core`).
//
// A pure value-type reducer: `TimerEngine` plus the observable `TimerState`, the emitted
// `FocusSession` record, and the serializable `Snapshot`. No persistence, UI, or I/O — the
// host drives `tick()` and owns the observable state. See docs/features/timer-core/.
