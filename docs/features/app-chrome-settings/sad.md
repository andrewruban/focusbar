---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-12-19"
feature_size: "M"
target_surfaces: [desktop-app]
---

# Software Architecture Document — app-chrome-settings

## 1. Introduction and goals

**Intent.** Add an "App" section to the existing settings window — open at login, show Dock icon,
menu-bar title format — and, set apart beneath it, "Reset local data…", which removes everything
FocusBar has stored and returns it to a first launch without a relaunch. Each setting applies at
once and shows what is really in effect; open at login shows the state macOS reports, including the
state in which macOS waits for the Engineer's approval. Reset asks first, with real counts, is
refused during a session in progress and in a launch whose stored data could not be opened, and is
all-or-nothing (spec §1, §2).

**Top-3 quality goals (1-liners; full scenarios in §10):**

1. **A reset that cannot destroy by accident or by halves** — nothing is removed without an explicit
   confirmation, nothing is removed underneath a session, and a reset either removes every stored
   kind or leaves everything as it was.
2. **Settings that tell the truth** — every setting shown is the one in effect; open at login is
   read from macOS each time the window is shown, never remembered.
3. **The timer's signals survive every presentation** — in every format overtime stays distinct
   without colour, assistive technology hears the same thing whatever the format, and the app can
   always be brought forward even when its menu-bar item cannot be seen.

**Stakeholders.**

| Role | Interest | Sign-off owner? |
|---|---|---|
| Engineer | Has FocusBar at login, in the Dock and as narrow in the menu bar as wanted; starts over cleanly on purpose | No |
| Tech Lead | SAD approval; keeps the frozen engine contract and the single path to the store intact | Yes |

**Who decided what.** The owner's standing instruction of 2026-12-17 is to take the recommended
option at every decision in this pipeline; the owner's only input to this feature is "go" on
2026-12-19, which chose Month 6 as the next work. Every decision in this document and its ADRs was
therefore taken by the document's author as the recommended option and has **not** been reviewed by
the owner. The ADRs name "the author, under the owner's standing instruction" as decider.

## 2. Constraints

**Technical.**
- Swift 6 language mode; macOS 14.0 minimum (`project.yml` `deploymentTarget`, `Package.swift`
  `.macOS(.v14)`); SwiftUI with AppKit where SwiftUI cannot reach; SwiftData for persistence. No
  third-party dependencies.
- `Packages/FocusCore` is frozen (`docs/features/timer-core/contracts/public-api.md`) and imports
  no storage framework. Returning to idle uses the engine's existing `cancel()`, reached through
  `SessionController.cancel()` — the same path as the Stop control.
- `Packages/FocusData` is the only place SwiftData appears outside the app target. The store is one
  `ModelContainer` shared by four actor adapters (`SessionStore`, `SettingsStore`,
  `SessionEnrichmentStore`, `WorklogStore`; `AppComposition.makeStores(from:)`), each opening its
  own `ModelContext` per call. The current schema, `SchemaV4`, holds seven stored kinds.
- All store access from the app goes through `SessionPersistenceCoordinator` (`CLAUDE.md`), which is
  `@MainActor`, counts write failures and knows whether the store is durable this launch
  (`markStoreNotDurable`).
- Two values already live outside the store, in the app's standard preferences domain: the
  note-prompt boundary pair (`NotePromptModel.swift`, `UserDefaults: NotePromptBoundaryStoring`).
- The app is a menu-bar agent twice over: `Info.plist` sets `LSUIElement`, and `AppDelegate.main()`
  sets `AppConfiguration.activationPolicy` (`.accessory`) before the run loop starts.
- App Sandbox is on (`FocusBar.entitlements`). The system's login-item service for the main app
  needs no entitlement; it does need the app to be installed where the system can find it, which a
  build run from Xcode's derived-data folder may not satisfy.
- The gate is `make vet && make test` — packages and the app bundle. The test host runs the app as
  an agent with no visible Dock and no real login item; it cannot show either.

**Organisational.**
- One owner working with coding agents; no second human reviewer. `ROADMAP.md` puts this in Month 6
  (`v1.0.0`); there is no hard deadline. Size M, route standard (`.size`, `.route`).

**Conventions.**
- `CLAUDE.md` — architecture boundaries and writing rules: cite by symbol, never by line number;
  never claim verified when only compiled; a comment explains why.
- Ports that the engine never consults are declared in `FocusData`, not `FocusCore`
  (`session-flow` ADR-0002), and have no default implementations, so a missing method is a compile
  error.
- A system service the app talks to sits behind an app-layer protocol with a production adapter and
  a test double (`Pasteboarding`, `session-flow` ADR-0003's notification seam).
- A dependency production always supplies is a required parameter, not a defaulted optional
  (`session-flow` review R7-F2).
- Tests use Swift Testing. Hosted-view tests that count AppKit controls broke on a macOS update
  (`HostedToggleBridging`); new UI is tested through its models.

**Regulatory / external.**
- No network and no telemetry (N4). No new entitlement.
- Security review: N/A, per spec §6.1 — no new authorization boundary; the destructive path is
  covered by AC-09 to AC-16.

## 3. Context and scope

FocusBar is a single-user, local-only menu-bar timer. This feature changes how the app presents
itself to macOS — whether macOS starts it at login, whether it appears in the Dock and the app
switcher, what its menu-bar item draws — and adds the one action that removes everything it has
stored. Three of these four touch state owned by macOS rather than by FocusBar, which is what makes
"show what is really in effect" (quality goal 2) a design problem rather than a binding.

<!-- brownfield: scanned 2026-12-19 at c84ec65. `docs/architecture-map.md` (reflects a2588bf,
     greenfield bootstrap) predates the code and was not used. Findings that shape this design:
     the agent presentation is fixed twice (Info.plist and `AppDelegate.main()`); the menu-bar title
     is a pure function of state (`TitleFormatter`) and the item's accessibility value is the bare
     time (`MenuBarController.syncTitle`); the store is one container shared by four actor adapters;
     the note-prompt boundary lives in the preferences domain, outside the store; the coordinator
     already drains in-flight writes (`drainPendingOperations`) and tracks durability;
     `SettingsWindowController.show()` has an `onWillShow` hook and reuses one window; Stop is
     offered in every running state (`SessionAction.validActions(for:)`). -->

**External systems (in / out):**

| Actor or system | Type | Interaction |
|---|---|---|
| Engineer | Person | Changes the three settings, asks for a reset and confirms or cancels it, approves the login item in System Settings |
| macOS login-item service | System (external) | Registers and unregisters FocusBar to open at login; reports its state (on, waiting for approval, off, not found); opens the Login Items pane of System Settings |
| macOS Dock and app switcher | System (external) | Show FocusBar when its presentation is regular; deliver a reopen when its Dock icon is clicked or it is opened again from Finder |
| macOS menu bar | System (external) | Draws the status item; may hide it behind the notch or other items |
| Assistive technology (VoiceOver) | System (external) | Announces the status item's label and value |
| System Settings | System (external) | Where the Engineer approves or removes the login item, outside FocusBar |

**C4 Context (L1):**

```mermaid
C4Context
    title app-chrome-settings — System Context

    Person(engineer, "Engineer", "Chooses how FocusBar presents itself; resets its local data")

    System(focusbar, "FocusBar", "macOS menu-bar focus timer — this feature adds the App settings and Reset local data")
    System_Ext(loginitems, "macOS login-item service", "Opens FocusBar at login; reports registration and approval state")
    System_Ext(dock, "macOS Dock and app switcher", "Shows FocusBar when its presentation is regular; delivers reopen")
    System_Ext(menubar, "macOS menu bar", "Draws the status item; may hide it")
    System_Ext(ax, "Assistive technology", "Announces the status item")
    System_Ext(settings, "System Settings", "Where the login item is approved or removed")

    Rel(engineer, focusbar, "Changes settings, confirms a reset", "local UI")
    Rel(focusbar, loginitems, "Registers, unregisters, reads state", "ServiceManagement")
    Rel(focusbar, dock, "Switches presentation", "AppKit")
    Rel(dock, focusbar, "Reopen on Dock click or re-open", "AppKit")
    Rel(focusbar, menubar, "Draws the title in the chosen format", "AppKit")
    Rel(ax, focusbar, "Reads label and value", "Accessibility")
    Rel(engineer, settings, "Approves or removes the login item")
    Rel(settings, loginitems, "Changes approval")
```

## 4. Solution strategy

**Target surface.** `desktop-app` only — the existing menu-bar app; no new runnable unit.
**UI architecture:** a new SwiftUI section inside the existing settings window, backed by an
`@Observable` main-actor model, and the system's own alert for the reset confirmation — as every
earlier settings feature did (`settings-presets` ADR-0003). Neither choice had a live alternative,
so neither is an ADR.

**Top strategic choices (the seeds for ADRs):**

1. **The two presentation preferences live in the preferences domain, not the store.** The Dock
   presentation has to be chosen in `AppDelegate.main()`, before the run loop and long before the
   store opens (an open may take up to ten seconds, `AppComposition.storeOpenTimeout`); the menu-bar
   title is drawn the moment `makeMenuBar` builds the item; and both must keep working in a launch
   whose store could not be opened. A synchronous, always-available preference satisfies all
   three; a store row satisfies none without a second, pre-store copy. → ADR-0001.
2. **A reset removes every stored kind in one store transaction, through a port of its own, and
   only the coordinator calls it.** One `ModelContext` deletes every model of the current schema and
   saves once, so the store is all-or-nothing on its own (quality goal 1). The list of kinds comes
   from the schema itself, so a kind added later is covered — or fails the completeness test — by
   construction. → ADR-0002.
3. **The reset is a fixed sequence with a latch.** Refusals are judged at the moment of confirming;
   from then until the end no session can start; the store goes first, then the preferences, then
   the login item — so a store failure leaves everything as it was, and macOS refusing the last step
   cannot undo the first. → ADR-0003.
4. **The first-launch state is re-seeded in place.** After the store is empty each live model is
   reloaded from it — the reloads that already run at launch — rather than relaunching the process,
   which the spec rules out (AC-09) and which would race the exit flush. → ADR-0004.

Two further choices are made where they apply: open at login is read from macOS through an
app-layer port on every showing of the window and never cached (§5, ADR-0005), and the Dock icon is
a runtime switch of the presentation, with the bundle kept a menu-bar agent (§8, ADR-0006).

Each tactical decision in later sections traces to one of these seeds. Tactical decisions that
contradict a strategic choice are red flags and belong in §11.
