# FocusBar — Technical Report — Part 12

> **Milestone:** `v0.5.0` — **"Today view & worklog"** (fixes inside it) · **Status:** merged via PR #10 and tagged `v0.5.0` (see §9)
> **Features touched:** `today-worklog`, `menu-bar-mvp`, `settings-presets` · **Size:** S · **Surface:** the popover, the menu-bar item, the settings window
> **Head:** `16308c1` — the five fixes' source as one committed step, taken from `main` at
> `18d2dea` onto `4253e99` · **Feature range:** `HEAD^..HEAD`
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`.

---

## 1. Executive summary

On 2026-12-18 the owner ran the `v0.5.0` build of FocusBar as a real app for the first time —
five runs in one afternoon. The gate had been green throughout. Each run showed a defect nothing
in the test suite could see:

1. **The Today side counted the day's sessions and showed none of them.** The session list was
   drawn zero points high.
2. **There was no way to quit.** No control, and ⌘Q did nothing — older than this release.
3. **The settings window opened about 110 points wide**, its field labels gone.
4. **The popover opened up to ~190 points below the menu bar.** Visible in the first run's
   screenshot too, so older than the day's fixes.
5. **The open popover stayed up after a click anywhere else.**

All five are fixed in this part. At the owner's request, the menu-bar item also gained a menu
on a right click: Open FocusBar, Settings…, Quit FocusBar. **13 files, +775 / −33; about a third
of it production code (+235 / −14 in `App/FocusBar`), the rest tests.**

Four of the five have one cause: a popover or a window gives hosted SwiftUI content the
**smallest** size it accepts, or keeps the size it **last** had. The test host cannot show a
popover and leaves a shown window one point wide, and every hosted test had measured the size
content *asks* for, in a window larger than it needed.

**How it's proven:**

- Each fix has a pinning test that failed first, on an assertion, and passes now (§6).
- Each layout or position fix was reproduced and measured **outside the app**, with a real
  status item, popover or window, before and after (§6).
- `make vet && make test` at `16308c1` on the applied patch chain: exit 0 — FocusCore 89, FocusData 83, app bundle 798 (797 passed, 1 skipped), no test-host restart.
- CI was green on every commit that carried these fixes, and on `main` after the merge (§6).
- The owner's runs confirmed, one by one: the popover's quit control, the popover's position,
  Copy as Markdown. After the fifth run the owner reported that everything seemed to work — not
  item by item (§8).

**What it does not prove:** that the global mouse monitor behaves under the app sandbox on every
machine, that the settings window fits a small display (it does not scroll), and that no other
view in the app takes the size it is offered (§11).

---

## 2. Product goal & the problem

`v0.5.0` had passed review, its gate and CI, and had never been run. It was not run because a
build from that branch migrates the owner's real store to schema v4 irreversibly; the run was left
to the owner, with a backup first. The first run took a minute to show that the feature's main
screen did not show the day's sessions.

**The committed approach:** fix each defect where it starts, pin it with a test that names the
mechanism, and record each in a fix record next to the feature it belongs to. A defect is
evidence about the specification as well as the code: one had no acceptance criterion at all
(quitting), and one gained it (`menu-bar-mvp` AC-08).

---

## 3. Feature overview — what each fix delivers

| Defect | Feature · AC | Fix | Fix record |
|---|---|---|---|
| Session list zero points high | `today-worklog` · AC-01, AC-06 | The list takes its content's own height under the 220 pt cap | `docs/features/today-worklog/_fixes/2026-12-18-session-list-collapsed.md` |
| No way to quit | `menu-bar-mvp` · **AC-08, added by this fix** | "Quit FocusBar" in the popover footer; ⌘Q item in the app menu; right-click menu on the item | `docs/features/menu-bar-mvp/_fixes/2026-12-18-no-way-to-quit.md` |
| Settings window ~110 pt wide | `settings-presets` · AC-01, AC-01b | The window hosts its content at 340 pt and the content's own height | `docs/features/settings-presets/_fixes/2026-12-18-settings-window-collapsed.md` |
| Popover opened below the menu bar | `menu-bar-mvp` · AC-04 | The popover is sized to its content before each show | `docs/features/menu-bar-mvp/_fixes/2026-12-18-popover-opens-below-menu-bar.md` |
| Popover stayed open on an outside click | `menu-bar-mvp` · AC-04 | While open, a global mouse-down monitor closes it | `docs/features/menu-bar-mvp/_fixes/2026-12-18-popover-stays-open-on-outside-click.md` |

**AC-08 is the author's wording**, added under the owner's standing instruction to take the
recommended option; the owner asked for the menu, not for the criterion's text.

---

## 4. Architecture & key decisions

No ADR. Every change is in `App/FocusBar`; `Packages/FocusCore` and `Packages/FocusData` are
untouched, and no new path to the store exists — quitting goes through `NSApp.terminate`, which
asks `applicationShouldTerminate`, the flush-before-exit path session-persistence built.

- **Size at the host, not inside the view — for the settings window.** The first attempt fixed
  the width inside `SettingsView`; three render-site tests that prove which text is drawn by
  comparing the view's width across inputs failed, because a fixed-width view has one width. The
  size moved to `SettingsWindowController.sized`, where the window that offers too little is.
- **Inside the view — for the session list.** The list's height is its own business: under a cap,
  as tall as its lines. `fixedSize` on the vertical axis only.
- **The status item keeps no menu.** A status item with `menu` set shows it on every click and
  never sends its action; the menu is popped up under the button for a secondary click only, so
  the primary click still opens the popover.
- **A global monitor, not activation, for the outside click.** Making FocusBar the active app on
  each opening would let `.transient` close the popover, but would take keyboard focus from the
  app the Engineer is in every time they glance at the timer.
- **Seams that a test can replace:** `quitApp`, `presentContextMenu`, `watchOutsideClicks` are
  settable closures, the shape `SettingsWindowController.activateApp` already had — a test cannot
  end its own host, sit in a menu-tracking loop, or receive system-wide events.

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything.** **331 embedded lines** of
> source, counted inside the fenced blocks, against **808 changed lines** in the patch
> (+775 / −33): about **41.0 %**, and the embedded lines include unchanged code around the
> changes. Every production change is shown except small connecting pieces: the composition's
> call sites that hand the quit and settings actions over (named under §5.6), `PopoverView`'s
> `onQuit` property, `quitButtonTitle` and the factory parameter, `MenuBarController`'s
> `popoverContentSize` (read by a test) and the one line that ends the outside-click watch when
> the popover closes. Most tests are not shown; three pinning tests are. **The complete diff is archived**
> at [`../diffs/code.diff`](../diffs/code.diff), mapped in [`../15-patch.md`](../15-patch.md).

### 5.1 The session list takes its own height — `TodayView.sessionList`

```swift
        .frame(maxHeight: Self.listMaxHeight)
        // Without this the list takes whatever height it is offered, down to none — and a shown
        // popover offers its content the least it accepts, so the list was zero points high there
        // while the figures above it counted the sessions (fix record 2026-12-18). `fixedSize`
        // makes the height the content's own, which the frame above still caps.
        .fixedSize(horizontal: false, vertical: true)
    }
```

### 5.2 The popover is sized before it is shown, and watched while open — `MenuBarController`

```swift
    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            onWillShowPopover?()
            sizePopoverToContent()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            startOutsideClickWatch()
        }
    }

    /// Gives the popover its content's current size before it is shown.
    ///
    /// `NSPopover` places itself for the size it last had. Content that became shorter while the
    /// popover was closed — the focus form giving way to a running focus's controls — left it
    /// placed for the old height; it then shrank to the content keeping its BOTTOM edge, so its
    /// top dropped away from the menu bar by the difference (fix record
    /// 2026-12-18-popover-opens-below-menu-bar; measured outside the app, 190 pt for a 190 pt
    /// shrink). After `onWillShowPopover`, so a change that hook makes is counted. Resizes while
    /// the popover is shown were measured to keep its top edge and need nothing here.
    private func sizePopoverToContent() {
        guard let content = popover.contentViewController else { return }
        content.view.layoutSubtreeIfNeeded()
        popover.contentSize = content.view.fittingSize
    }
```

The watch for a click outside the app:

```swift
    /// Starts watching for a mouse press outside the app, and returns what stops the watch.
    /// Settable so a test can stand in for the system-wide monitor and fire it by hand.
    ///
    /// Why the popover needs it: it is `.transient`, which closes it for a click its own app sees.
    /// FocusBar has no Dock icon and is not the active app while the Engineer works elsewhere, so
    /// a click in another app never reaches it and the popover stayed up (fix record
    /// 2026-12-18-popover-stays-open-on-outside-click). A global monitor is told of exactly the
    /// events that go to other apps — a press on FocusBar's own status item or inside the popover
    /// is not one of them.
    var watchOutsideClicks: (_ onClick: @escaping @MainActor () -> Void) -> (() -> Void) = { onClick in
        let monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { _ in
            // A global monitor's handler is called on the main thread.
            MainActor.assumeIsolated { onClick() }
        }
        return { if let monitor { NSEvent.removeMonitor(monitor) } }
    }

    /// Stops the watch running for the open popover; `nil` while none runs.
    private var stopWatchingOutsideClicks: (() -> Void)?

    /// One watch at most: a start ends whatever was running first.
    private func startOutsideClickWatch() {
        endOutsideClickWatch()
        stopWatchingOutsideClicks = watchOutsideClicks { [weak self] in
            self?.endOutsideClickWatch()
            self?.popover.performClose(nil)
        }
    }

    private func endOutsideClickWatch() {
        stopWatchingOutsideClicks?()
        stopWatchingOutsideClicks = nil
    }
```

### 5.3 The menu on the menu-bar item — `MenuBarController`

```swift
    /// Opens the settings window from the status item's menu. Set by `wirePersistence` once the
    /// window controller exists; until then the menu has no settings item.
    var openSettings: (() -> Void)?

    /// Puts the status item's menu on screen. A settable property because showing a menu runs
    /// AppKit's menu-tracking loop until the menu is dismissed, which a test cannot sit through.
    ///
    /// Production pops the menu up under the button. It is deliberately NOT assigned to
    /// `statusItem.menu`: a status item that has a menu shows it on every click and never sends
    /// its action, which would take the popover away from the primary click.
    lazy var presentContextMenu: (NSMenu) -> Void = { [weak self] menu in
        guard let button = self?.statusItem.button else { return }
        // Just under the button's bottom edge, in the button's own coordinates.
        let bottom = button.isFlipped ? button.bounds.maxY : button.bounds.minY
        let gap: CGFloat = button.isFlipped ? 5 : -5
        menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: bottom + gap), in: button)
    }

    static let openMenuItemTitle = "Open FocusBar"
    static let settingsMenuItemTitle = "Settings…"

    /// Whether `event` is the click that asks for the menu rather than the popover: a right
    /// click, or a control-click — the same gesture on a one-button pointer. No event at all (a
    /// programmatic click) is a primary click.
    static func isSecondaryClick(_ event: NSEvent?) -> Bool {
        guard let event else { return false }
        return event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))
    }

    /// The menu a secondary click on the status item shows — the way out and the way in that do
    /// not need the popover (fix record 2026-12-18-no-way-to-quit, the owner's follow-up: a menu
    /// on the icon is where a menu-bar app's quit is looked for). Built per click, so it reflects
    /// whether `openSettings` has been wired yet.
    func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self.menuActions
            menu.addItem(item)
        }
        add(Self.openMenuItemTitle, #selector(MenuActions.open))
        if openSettings != nil {
            add(Self.settingsMenuItemTitle, #selector(MenuActions.openSettings))
        }
        menu.addItem(.separator())
        add(PopoverView.quitButtonTitle, #selector(MenuActions.quit))
        return menu
    }

    /// What a click on the status item does: the menu for a secondary click, the popover
    /// otherwise.
    func handleClick(isSecondary: Bool) {
        guard isSecondary else {
            togglePopover()
            return
        }
        // An open popover would stay up behind the menu; it is `.transient`, and a click on the
        // status item is not one it closes for.
        if popover.isShown { popover.performClose(nil) }
        presentContextMenu(makeContextMenu())
    }

    /// The target of the menu's items. Held here for the controller's lifetime, because an
    /// `NSMenuItem`'s `target` is not a strong reference.
    private lazy var menuActions = MenuActions(owner: self)

    @MainActor
    private final class MenuActions: NSObject {
        private weak var owner: MenuBarController?
        init(owner: MenuBarController) { self.owner = owner }
        @objc func open() {
            guard let owner, !owner.popover.isShown else { return }
            owner.togglePopover()
        }
        @objc func openSettings() { owner?.openSettings?() }
        @objc func quit() { owner?.quitApp() }
    }
```

How a click reaches it:

```swift
    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(statusItemClicked)
        // A button sends its action for a left mouse-up only unless told otherwise; without the
        // right one AppKit never tells this controller about a secondary click.
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    /// The button's action. Which click it was is read from the event AppKit is dispatching.
    @objc private func statusItemClicked() {
        handleClick(isSecondary: Self.isSecondaryClick(NSApp.currentEvent))
    }
```

### 5.4 The quit action and the popover footer

```swift
    /// What the popover's Quit control does. A settable property — the shape
    /// `SettingsWindowController.activateApp` already has — so a test can observe a real click on
    /// the hosted control without ending the test host. `terminate` goes through
    /// `applicationShouldTerminate`, i.e. the same flush-before-exit path ⌘Q takes.
    var quitApp: () -> Void = { NSApp.terminate(nil) }

    /// The closure the composition hands to `PopoverView.onQuit`. It reads `quitApp` when it is
    /// called, not when it is built, so replacing `quitApp` later still takes effect.
    var quitAction: () -> Void {
        { [weak self] in self?.quitApp() }
    }
```

```swift
            // One footer row for both controls: quit leading, settings trailing, far enough apart
            // that reaching for one is not a click on the other.
            if onOpenSettings != nil || onQuit != nil {
                Divider()
                HStack {
                    if let onQuit {
                        Button(Self.quitButtonTitle, action: onQuit)
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                    Spacer()
                    if let onOpenSettings {
                        Button("Settings…", action: onOpenSettings)
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
```

### 5.5 ⌘Q in the app menu — `AppComposition.makeAppMenu`

```swift
extension AppComposition {
    /// The app's main menu (T14, AC-01b): FocusBar has no Dock icon and no other window, so this
    /// menu exists purely to carry key equivalents — ⌘, and ⌘Q. macOS only routes a key equivalent
    /// through `NSApp.mainMenu`, there is no lower-level hook for an `.accessory` app. Setting
    /// `NSApp.mainMenu` does not itself add a Dock icon or change `activationPolicy`.
    ///
    /// ⌘Q had no item here until fix 2026-12-18-no-way-to-quit, so it did nothing. Its action is
    /// `terminate:` with no target: the responder chain delivers it to `NSApp`, which asks
    /// `applicationShouldTerminate` — the flush-before-exit path. Like ⌘, it is routed only while
    /// FocusBar is the active app; the popover's own quit control is the way out otherwise.
    @MainActor
    static func makeAppMenu(target: SettingsMenuTarget) -> NSMenu {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        let settingsItem = NSMenuItem(
            title: "Settings…", action: #selector(SettingsMenuTarget.openSettingsAction), keyEquivalent: ","
        )
        settingsItem.keyEquivalentModifierMask = .command
        settingsItem.target = target
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: PopoverView.quitButtonTitle, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = .command
        appMenu.addItem(quitItem)
        return mainMenu
    }
```

### 5.6 The settings window's size — `SettingsWindowController`

```swift
    /// The width the window lays its content out at.
    static let contentWidth: CGFloat = 340

    /// `content` at a definite width and its own height — what `show()` hosts.
    ///
    /// A window created around a hosting controller takes the smallest size the hosted content
    /// accepts, and a `Text` gives all of its width up. Hosted as it came, the settings content
    /// opened about a hundred points wide in the real app: field labels gone, toggle titles cut
    /// short (fix record 2026-12-18-settings-window-collapsed). The size is set here, where the
    /// window is, and not inside `SettingsView`: the view stays measurable at any width, which is
    /// what its render-site tests compare. A fixed width rather than the content's ideal one,
    /// because the ideal width is that of the longest line and the notes are sentences.
    static func sized(_ content: AnyView) -> AnyView {
        AnyView(
            content
                .frame(width: contentWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        )
    }

    /// Opens the window, or brings the existing one forward — never a second window (AC-01b).
    func show() {
        hasSurfacedCommitFailureSinceOpen = false
        onWillShow?()
        if let window {
            resyncContent?()
            window.makeKeyAndOrderFront(nil)
            activateApp()
            return
        }
        let hosting = NSHostingController(rootView: Self.sized(makeContent()))
        let newWindow = NSWindow(contentViewController: hosting)
```

Not shown: `AppComposition.makeMenuBar` and both of `wirePersistence`'s popover swaps pass
`onQuit: menuBar.quitAction`, and `wirePersistence` sets `menuBar.openSettings` to the same
`openSettingsAction` instance the popover's "Settings…" uses.

### 5.7 Three pinning tests

The list's height must not depend on the height offered — what a popover does to it:

```swift
    /// The smallest and the largest height the view accepts at `Hosted.size.width`.
    ///
    /// Why these two and not `fittingSize`: a shown `NSPopover` sizes its hosted content to the
    /// SMALLEST height that content accepts, and every other hosted test here gives the view a
    /// 300x400 window, i.e. more than it needs. A list that takes whatever height it is offered
    /// looks right in that window and is zero points high in the popover — which is how the real
    /// app showed "Sessions: 1" with no session under it (fix record 2026-12-18).
    private func acceptedHeights(_ rig: TodayModelRig) -> (smallest: CGFloat, largest: CGFloat) {
        let controller = NSHostingController(rootView: TodayView(model: rig.model))
        let width = Hosted.size.width
        return (
            controller.sizeThatFits(in: NSSize(width: width, height: 0)).height,
            controller.sizeThatFits(in: NSSize(width: width, height: 10_000)).height
        )
    }

    @Test("the view's height does not depend on the height it is offered, for 1, 3 and 60 sessions")
    func heightIsTheSameWhateverIsOffered() async throws {
        for count in [1, 3, 60] {
            let rig = try await loadedRig(manyEntries(count))
            defer { rig.model.hide() }
            let heights = acceptedHeights(rig)
            let fitting = fittingHeight(rig)

            #expect(abs(heights.smallest - fitting) < 0.5,
                    "\(count) sessions: offered no height the view shrinks to \(heights.smallest), below its fitting \(fitting) — the list gives its height up")
            #expect(abs(heights.largest - fitting) < 0.5,
                    "\(count) sessions: offered spare height the view grows to \(heights.largest), past its fitting \(fitting)")
        }
    }

    @Test("at the smallest height the view accepts, one session's line still has its height")
    func listIsVisibleAtTheSmallestAcceptedHeight() async throws {
        let rig = try await loadedRig(manyEntries(1))
        defer { rig.model.hide() }
        let hosted = Hosted(rig.model)
        defer { hosted.close() }

        hosted.window.setContentSize(NSSize(width: Hosted.size.width, height: acceptedHeights(rig).smallest))
        hosted.host.layoutSubtreeIfNeeded()

        let scroll = try #require(scrollViews(in: hosted.host).first)
        let content = try #require(scroll.documentView)
        try #require(content.frame.height > 1, "sanity: one session's line has a height of its own")
        #expect(scroll.frame.height >= content.frame.height - 0.5,
                "the list is \(scroll.frame.height) pt high for a \(content.frame.height) pt line")
```

The popover is sized to its content, including content that changed in the same turn:

```swift
    @Test("a primary click sizes the popover to its content's current size before showing it")
    func clickSizesThePopoverToItsContent() throws {
        let model = ResizableContentModel()
        let menu = MenuBarController(controller: SessionController(clock: TestClock()), statusBar: NSStatusBar())
        menu.setPopoverContent(ResizableContent(model: model))

        menu.handleClick(isSecondary: false)
        #expect(abs(menu.popoverContentSize.height - 300) < 0.5, "opened at \(menu.popoverContentSize.height) pt for 300 pt of content")

        // Shorter, and changed in the same turn as the next click — as a pre-open hook would.
        model.height = 110
        menu.handleClick(isSecondary: false)
        #expect(abs(menu.popoverContentSize.height - 110) < 0.5, "opened at \(menu.popoverContentSize.height) pt for 110 pt of content")
        #expect(abs(menu.popoverContentSize.width - 260) < 0.5)
    }
```

The outside-click watch runs while the popover is open and ends on a press outside:

```swift
    @Test("opening the popover starts one watch for outside clicks; a press outside stops it")
    func outsideClickEndsTheWatch() throws {
        let menu = controllerWithPopover()
        let watch = OutsideClickWatch()
        watch.install(on: menu)
        #expect(watch.started == 0, "nothing to watch for before the popover is opened")

        menu.handleClick(isSecondary: false)
        #expect(watch.started == 1)
        #expect(watch.running == 1)

        let pressOutside = try #require(watch.fire, "the watch must have been given a handler")
        pressOutside()

        #expect(watch.running == 0, "a press outside must end the watch it was caught by")
        #expect(watch.started == 1)
    }
```

---

## 6. Testing / QA

- **Counts:** FocusCore 89, FocusData 83 (unchanged); app bundle **798**, up from 778 — 20 more
  tests; several existing tests that pick the popover's controls by position were updated for
  the new footer control.
- **Gate command:** `make vet && make test`, then `scripts/check-test-run.sh`.
- **Red first.** Each fix's pinning test failed on its assertion before the fix:

  | Fix | Test | Failing line before the fix |
  |---|---|---|
  | Session list | `TodayViewTests.listIsVisibleAtTheSmallestAcceptedHeight` | "the list is 0.0 pt high for a 15.0 pt line" |
  | No way to quit | `PopoverViewQuitControlTests.quitControlIsRenderedAndWired` and seven more | "the quit control must render when its action is wired" |
  | Right-click menu | `MenuBarControllerTests.buttonSendsActionOnBothMouseUps` | `mask.contains(.rightMouseUp)` |
  | Settings window | `SettingsWindowControllerTests.shownContentDoesNotShrinkBelowItsFittingSize` | "offered no width the content shrinks to 112.0 pt" — recorded with the test's first form, against the bare view; the final form was not run against an unfixed `show()` |
  | Popover position | `MenuBarControllerTests.clickSizesThePopoverToItsContent` | "opened at 0.0 pt for 300 pt of content" |
  | Outside click | `MenuBarControllerTests.outsideClickEndsTheWatch` | `watch.started → 0` |

- **Runs:**

  | Where | Tree | Result |
  |---|---|---|
  | Development machine | `16308c1` on the applied chain | exit 0 — FocusCore 89, FocusData 83, app bundle 798 (797 passed, 1 skipped), no test-host restart |
  | Development machine | `sdd/today-worklog` after the last fix | exit 0: 89 + 83; 797 of 798 passed, 1 skipped |
  | CI, PR #10 | `97ed4f9`, `0ae56ff`, `05ce0ac`, `ebc9107`, `9a352ba` — runs 50278712134, 50286458982, 50289561048, 50291785713, 50294070613 | success, both jobs, each |
  | CI, `main` | `18d2dea`, the merge commit — run 50294796769 | success, both jobs |

**Measured outside the app** (a throwaway AppKit program on the development machine, with a real
status item, popover or window, hosting layouts shaped like the app's):

| Aspect | Before | After |
|---|---|---|
| Session list height in a shown popover, 1 / 3 / 30 sessions | 0 pt / 0 pt / 98 pt | 15 pt / 57 pt / 220 pt (the cap) |
| Settings window content size | 112 × 105 pt (fitting 372 × 151) | 340 × 164 pt (= fitting) |
| Gap between menu bar and popover top, after content shrank 190 pt while closed | 177 pt (−13 pt when it had not shrunk) | −4 pt in every case tried |

**Measured NFRs:** none of the product's numeric NFRs is touched by these changes, and none was
re-measured.

---

## 7. Independent review

**None.** No clean-context review round was run on any of the five fixes. Each was written,
pinned and gated by its author, and each was then looked at by the owner in the running app — the
check a review could not have done, and not a substitute for one.

The size of the change (13 files, more than one module of the app) is past the point where the
SDD `fix` procedure recommends a review. It was not run.

---

## 8. Verification — it actually runs

**Run against the real app, by the owner, 2026-12-18** (builds of `8ed52cf`, `97ed4f9`,
`0ae56ff`, `05ce0ac`, `ebc9107`, by `make run`, after backing the store up):

- **Seen working, one by one:** the popover's "Quit FocusBar" ends the app (second run); the
  popover opens directly under the menu-bar item (fourth run's screenshot); Copy as Markdown puts
  the day on the clipboard — the owner pasted it back: the dated heading, the three summary lines,
  four sessions oldest first, one "Untitled" (fourth run).
- **Reported together, not item by item:** after the fifth run the owner wrote that everything
  seemed to work. That covers, without a separate word on each: the session lines on screen, the
  settings window's width, the right-click menu, the popover closing on an outside click.
- **Seen in passing on the owner's screenshots:** the store opened under the new schema; the
  restore notice and the note prompt sit above the Timer | Today switch.

**Covered by tests only:** the menu's Settings… opening the singleton window; ⌘Q's menu item and
its action; the watch ending when the popover closes by other means.

**Deferred (honest).**
- **⌘Q while only the popover is open** — it is routed only to the active app, and whether a
  status-item popover makes FocusBar active was not observed.
- **The flush-before-exit path** ran in the real app for the first time with these builds; that
  the session survived a Quit was not reported separately.
- **The squashed commit ran on one host.** CI ran the feature branch and `main`, whose `App` and
  `Packages` are identical to `16308c1`; the commit itself has not run on the CI runner.
- **The earlier parts' gates were not re-run** (§9).

---

## 9. Release status — **merged, tagged `v0.5.0`**

| Step | State |
|---|---|
| Implementation | ✅ `4b942c1`, `537eee7`, `e30aebb`, `9c81a21`, `1432ac2`, `28cb90f` on `sdd/today-worklog` |
| Review | ⚠️ none (§7) |
| Gate (`make vet && make test`) | ✅ at `16308c1`; ✅ CI on every carrying commit and on `main` |
| Changelog | ✅ `CHANGELOG.md` `[v0.5.0]`; `docs/features/today-worklog/changelog.md` |
| PR | ✅ PR #10 — the same PR as the feature |
| Merge to `main` | ✅ `18d2dea`, 2026-12-18, at the owner's request |
| Tag | ✅ `v0.5.0`, annotated, on `18d2dea` |
| Patch series | ✅ structure verified through this part (`verify-patch-series.sh --skip-gate`); earlier parts' gates not re-run |

- **Migration / rollback:** none of its own. The release's `SchemaV3 → SchemaV4` migration is the
  preceding parts'; once a v4 build has opened a store, an older build cannot open it.
- **About this part's commit:** `16308c1` carries the source change from `8ed52cf` to `18d2dea`
  for `App`, `Packages`, `project.yml` and the `Makefile`'s run comment, based on `4253e99`. `App`,
  `Packages` and `project.yml` are byte-identical to `main` at `18d2dea`. It does not carry `main`'s
  report-tooling `Makefile` targets or `.github/workflows/ci.yml`, as before.

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone | `v0.5.0`: Today view & worklog — merged (`18d2dea`), tagged |
| Source commits | `4b942c1`, `537eee7`, `e30aebb`, `9c81a21`, `1432ac2`, `28cb90f` on `sdd/today-worklog` |
| This part's commit | `16308c1` (base `4253e99`), 13 files, +775 / −33 |
| **Archived patch** | [`../patches/part12.patch`](../patches/part12.patch) · [`../diffs/code.diff`](../diffs/code.diff) · [`../15-patch.md`](../15-patch.md) |
| Fix records | the five listed in §3 |
| Spec change | `docs/features/menu-bar-mvp/spec.md` AC-08, marked `added-by-fix` |
| The reports | the owner's five runs and screenshots, 2026-12-18 |
| CI | runs 50278712134, 50286458982, 50289561048, 50291785713, 50294070613 (PR #10); 50294796769 (`main`) |
| Gate | `make vet && make test` → exit 0 — FocusCore 89, FocusData 83, app bundle 798 (797 passed, 1 skipped), no test-host restart |

---

## 11. Known issues & what's next

**Owed from this part:**

- **No independent review** of the five fixes (§7).
- **Other views were not audited** for content that takes the size it is offered. Four of five
  defects were that one class; only the places the owner hit were fixed.
- **The settings window does not scroll.** With every section present it is tall; on a small
  display the Worklog section at its bottom may be out of reach. Not observed either way.
- **The global mouse monitor** is untested in the test host by construction; that it receives
  other apps' events under the sandbox rests on the owner's fifth run.
- **The note prompt names an untitled session "your last focus", in quotes** — older text, seen
  on every screenshot of the day, left as it is.
- **AC-08's wording is the author's** and open to the owner.

**Carried forward from the preceding parts, still open:**

- **The author-default decisions of `today-worklog`** remain open to the owner — first among them,
  overtime inflated by a sleeping Mac counts towards the day's total.
- **The suite was not audited for sleeper-double races** beyond the two fixed before.
- **Toggle render sites are proven in CI only**, and a count only a bridging host can check can go
  stale unnoticed.
- **Why CI was red from August is not known.** **`.github/workflows/ci.yml` is outside the patch
  sequence.**
- **The report contract's later-part check does not run on the development machine** (`rg` is not
  installed there, and the script passes without it).
- **The VoiceOver pass.** Owed since Part 1.
- **Unmeasured:** notification delivery latency; the Today side's drawing time; the real
  pasteboard write's duration; the `SchemaV3 → SchemaV4` migration's duration; settings-window
  first paint.
- **`NotePromptModel.refresh()` is unbounded**; **⌘Q during an in-flight `attachNote` can lose that
  note**; **a failed automatic `recordTaskName` pins the enrichment banner**; **no code-level
  timeout on the store open**.
- **Three untestable seams, accepted:** the notification delegate method bodies, the focus
  picker's rendered start buttons, the note prompt's Save click.
- **Dogfood KPIs:** session-flow's and today-worklog's 14-day windows have not run — `v0.5.0` was
  tagged without its; the `v0.2.0` KPI is unmet. Tags `v0.2.0` and `v0.3.0` do not exist;
  `MARKETING_VERSION` in `project.yml` is still `0.1.0`.
- **The app-bundle wall-clock benchmarks are not isolated from cross-suite interleaving.**
- **settings-presets AC-12 residency test residuals**; **`session-persistence` spec §8 open
  questions** (F18, F19, F20/F63, F161); **two FocusBar instances at once remains undefined.**

Restated from the preceding parts' §11 and not re-verified item by item; nothing in this part's
diff touches them, except the real-app run of `today-worklog`, which this part's runs closed in
the terms §8 states.
