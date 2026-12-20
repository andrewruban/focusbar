# FocusBar

A macOS menu-bar pomodoro timer for engineers — with **overtime as a first-class state** (it keeps
counting past zero instead of hard-stopping) and a durable, truthful record of the work you actually
did.

No Dock icon, no main window, no network, no account. Everything lives on-device inside the app's
sandbox container.

**Installing a release:** [docs/user-guide/install.md](docs/user-guide/install.md). Privacy:
[PRIVACY.md](PRIVACY.md). Support: [SUPPORT.md](SUPPORT.md).

---

## Requirements

| Tool | Why | Install |
|---|---|---|
| macOS 14+ | deployment target | — |
| Xcode (full install, not just CLT) | the app target + `xcodebuild test` | App Store |
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | `FocusBar.xcodeproj` is generated from `project.yml` and is **not** committed | `brew install xcodegen` |

Swift 6, SwiftUI + AppKit, SwiftData. Two local SwiftPM packages (`Packages/FocusCore`,
`Packages/FocusData`) — no third-party dependencies.

---

## Quick start

```bash
# 1. Generate the Xcode project (required — the .xcodeproj is not in git)
xcodegen generate

# 2. Compile-check both packages
make vet

# 3. Run the full test gate (packages + app bundle)
make test

# 4. Build and launch the app
make run
```

---

## Testing

`make test` is **the gate** — it must be green before anything ships. It covers both the SwiftPM
packages and the app-level bundle; a package-only run silently ignores the persistence coordinator,
the composition root, and the popover seam, which is where most of the app's behaviour lives.

```bash
make test            # everything: packages + app  (the gate)
make test-packages   # FocusCore + FocusData only  (~1 s)
make test-app        # App/FocusBarTests only      (~10 s)
make vet             # compile-check, no tests
```

As of `today-worklog` (2026-12-17): **950 tests** — 89 `FocusCore` + 83 `FocusData` + 778 app-level.

### Running one suite or one test

```bash
# One app suite
xcodebuild test -project FocusBar.xcodeproj -scheme FocusBar \
  -destination 'platform=macOS' \
  -only-testing:FocusBarTests/RestoreLatencyTests

# One package suite (Swift Testing filter, regex on the test name)
swift test --package-path Packages/FocusData --no-parallel \
  --filter "upsert"
```

`--no-parallel` on the packages is load-bearing, not caution: SwiftData cannot load persistent
stores concurrently from a cold model, and parallel cases crashed the `FocusData` bundle 1 run in
12. See the comment in the [Makefile](Makefile) for the measurements.

### Seeing the NFR numbers

The performance tests print their measurements, which `-quiet` hides. Drop the flag to see them:

```bash
swift test --package-path Packages/FocusData --no-parallel 2>&1 | grep -E "p50|per-record"
# SessionStore.recordCompletedFocus: p50=0.37ms p95=0.59ms (budget: ≤50ms)
# per-record: 413 bytes retained, 3318 bytes including journal

xcodebuild test -project FocusBar.xcodeproj -scheme FocusBar \
  -destination 'platform=macOS' \
  -only-testing:FocusBarTests/RestoreLatencyTests 2>&1 | grep "restore with"
# restore with 1000 stored records: 14 ms (budget: ≤500 ms)
```

---

## Running the app by hand

```bash
make run
```

FocusBar is a **menu-bar agent**: it has no Dock icon and no window. Look for the timer glyph in the
menu bar at the top-right of the screen; left-click it to open the popover.

To drive a session: click the menu-bar item → pick a length (quick-pick or custom minutes) → **Start**.
From there the popover shows only the commands valid in the current state — Pause/Resume, End Early,
Finish (in overtime), Convert to Break, Start Next, Stop.

To quit: right-click the menu-bar item and choose **Quit FocusBar** — the same menu opens the
popover and Settings — or use **Quit FocusBar** at the bottom of the popover. ⌘Q does the same
while FocusBar is the active app — with its Settings window in front, for one. `pkill -x FocusBar` ends the process
without letting the app save first; use it only when the app does not respond.

### Today and the worklog

The popover has a **Timer | Today** switch and always opens on Timer. Today shows the current
calendar day — focus time, sessions, pomodoros, overtime, and one line per completed focus — and
follows the store while it is open. **Copy as Markdown** puts that day on the clipboard in a fixed,
locale-independent format; it is the only way worklog data leaves the app. **Settings → Worklog →
Count overtime as focus time** (on by default) changes how the focus total is added up, not what is
stored. Switching sides never touches a running session.

User guide: [`docs/user-guide/worklog.md`](docs/user-guide/worklog.md). Design and decisions:
[`docs/features/today-worklog/`](docs/features/today-worklog/).

### App settings

**Settings → App** holds the settings about how FocusBar sits on the Mac: **Open at login** (it shows
what macOS reports, including when macOS is waiting for your approval), **Show in the Dock and app
switcher** (off by default), and **Menu bar shows** — icon and time, time only, or icon only; overtime
stays distinguishable in all three. **Reset local data…** removes every record and setting after a
confirmation that defaults to Cancel, and is refused while a session is in progress. Run FocusBar from
Applications when testing open at login: a copy run from the build folder registers that copy.
Opening FocusBar again from Finder, Launchpad or Spotlight while it runs brings the settings window
forward.

User guide: [`docs/user-guide/app-settings.md`](docs/user-guide/app-settings.md). Design and
decisions: [`docs/features/app-chrome-settings/`](docs/features/app-chrome-settings/).

### Global shortcuts

**⌃⌥⌘P** starts, pauses or resumes from any app; **⌃⌥⌘F** pressed twice within two seconds finishes
the focus. Each press shows a short confirmation on the pointer's display that takes no focus and is
read by VoiceOver. A press the popover would not allow in that state does nothing and says why. The
shortcuts need no permission, stay on the same physical keys in every keyboard layout, and are turned
on or off together in **Settings → Global shortcuts**. Running the test suite never claims them: tests
use a recording double.

User guide: [`docs/user-guide/global-shortcuts.md`](docs/user-guide/global-shortcuts.md). Design and
decisions: [`docs/features/global-hotkeys/`](docs/features/global-hotkeys/).

### Verifying persistence by hand

The interesting behaviour is that a session survives quitting. Start a focus, quit, relaunch — the
timer comes back advanced by the real elapsed time, and the popover shows a "session resumed" notice.

You can inspect the store directly:

```bash
STORE=~/Library/Containers/com.focusbar.app/Data/Library/Application\ Support/default.store

# The single live-session row (AC-07: there is never more than one)
sqlite3 "$STORE" "SELECT ZSNAPSHOTDATA FROM ZSTOREDLIVESNAPSHOT;"

# The completed-focus history
sqlite3 "$STORE" "SELECT COUNT(*) FROM ZSTOREDFOCUSSESSION;"
```

### Why `make run` signs the build

`project.yml` sets `CODE_SIGNING_ALLOWED: NO` for ordinary dev builds, and **App Sandbox only takes
effect on a signed binary** — so `make run` overrides that and builds ad-hoc signed. This is not
ceremony:

- An **unsigned** launch has no container, so SwiftData resolves its default location and the app
  writes a real session store to `~/Library/Application Support/default.store` — outside any
  sandbox, in a path shared with every other app that takes the default. AC-08 forbids exactly this,
  and `CompositionDegradedStoreTests` fails the gate when it finds one.
- Signed, it matches what actually ships, which is what you want to be driving by hand.

`make run-signed` is the same target under the name the AC-08 evidence doc uses. To check the
entitlement directly:

```bash
codesign -d --entitlements - --xml "$(make -s app-path)" | tr '<' '\n' | grep -A1 sandbox
# → key>com.apple.security.app-sandbox
```

Full evidence and method: [`reports/part2/ac-08-sandbox-container-evidence.md`](reports/part2/ac-08-sandbox-container-evidence.md).

---

## Layout

```
App/FocusBar/          menu-bar surface, composition root, persistence coordinator
App/FocusBarTests/     app-level unit + integration tests
Packages/FocusCore/    headless engine — state machine, reconcile, ports. No AppKit, no SwiftData.
Packages/FocusData/    SwiftData adapter — versioned schema (SchemaV1…V4), SessionStore, WorklogStore
docs/features/<slug>/  per-feature SDD artifacts: spec, sad, ADRs, data-model, tasks, reviews
docs/architecture-map.md
reports/part<N>/       release-part technical reports (see below) — one per shipped feature
project.yml            XcodeGen source of truth — edit this, never the .xcodeproj
```

`FocusCore` is frozen with respect to storage: it defines the `SessionStoring` port, and the adapter
lives outside it in `FocusData`. Adding a dependency on SwiftData to `FocusCore` breaks that boundary.

---

## Development workflow

This repo uses [SDD](.claude/sdd.local.md) — spec → design → tasks → implement → review → ship, with
artifacts under `docs/features/<slug>/`. Settings live in [`.claude/sdd.local.md`](.claude/sdd.local.md).

**After every feature ships, write its part report:**

```bash
make report      # scaffolds reports/part<N>/ — the report, the patch map, the code diff
```

See [`docs/conventions/part-reports.md`](docs/conventions/part-reports.md). Reports are the
project's durable record of what shipped and why; they are not optional. Safe to re-run — the prose
files are never overwritten, only the diff is refreshed.

## Releases

See [CHANGELOG.md](CHANGELOG.md).

| Version | Milestone |
|---|---|
| `v0.3.0` | Settings presets — three named rhythm presets, durable tunable settings (`reports/part3/`) |
| `v0.2.0` | Session persistence — the trust gate (durable sessions, restore, exactly-once history) (`reports/part2/`) |
| `v0.1.0` | Menu-bar MVP — the first clickable build (`reports/part1/`) |
| `v0.0.1` | Timer core & project foundation |
