# FocusBar — build & test wiring.
#
# The FocusCore package uses Swift Testing. On a Command-Line-Tools-only host (no full
# Xcode), SwiftPM does not put Testing.framework / lib_TestingInterop.dylib on the compile,
# link, and runtime search paths, so we add them explicitly. Paths derive from
# `xcode-select -p`; on a full-Xcode host those dirs are absent and the flags are harmless
# no-ops (native resolution takes over).

DEVDIR   := $(shell xcode-select -p)
FW       := $(DEVDIR)/Library/Developer/Frameworks
INTEROP  := $(DEVDIR)/Library/Developer/usr/lib
PKGS     := Packages/FocusCore Packages/FocusData

TESTING_FLAGS := -Xswiftc -F -Xswiftc $(FW) \
                 -Xlinker -F -Xlinker $(FW) \
                 -Xlinker -rpath -Xlinker $(FW) \
                 -Xlinker -rpath -Xlinker $(INTEROP)

.PHONY: test test-packages test-app vet check-single-settings-container build run run-signed app-path report

# `test` is the gate. It must cover BOTH the SwiftPM packages and the app-level bundle
# (App/FocusBarTests) — the app suite is where the persistence coordinator, the composition
# root and the popover seam are tested, and a package-only gate silently ignores every one
# of them. `check-single-settings-container` (AC-12) is also a prerequisite here, not only
# of `vet` (review round 7, R7-3): it previously ran on no path `make test` or CI ever took,
# so a second `ModelContainer` at the production call site passed cleanly everywhere except a
# developer's own manual `make vet` — the guard was real but ran nowhere that mattered. It is
# a plain grep with no build cost, so paying it on every `test` run is free.
test: check-single-settings-container test-packages test-app

# `--no-parallel` is load-bearing, not caution. SwiftData/Core Data cannot load persistent
# stores concurrently from a cold model: with parallel cases the FocusData bundle died with
# EXC_BAD_ACCESS in `addPersistentStoreWithType: → createTablesForEntities: →
# createTriggersForEntities: → _generateTriggerSQL → -[__NSDictionaryM setObject:forKey:]`,
# making the gate fail spuriously (review 2026-08-05 round 2, F29).
#
# Measured on this repo: parallel 1 crash / 12 runs; parallel + a lock around ModelContainer
# construction still 2 / 25 (the fault is in the store load, which SwiftData does outside the
# initializer, so serializing construction does not reach it); `--no-parallel` 0 / 25.
# The whole package suite runs in ~1 s serially, so there is nothing to buy back here.
test-packages:
	$(foreach pkg,$(PKGS),swift test --package-path $(pkg) --no-parallel $(TESTING_FLAGS) &&) true

# The app target is an Xcode bundle.unit-test (project.yml), so it runs through xcodebuild,
# not SwiftPM. The project is generated from project.yml, so regenerate before testing to
# pick up any newly added test file.
#
# `-parallel-testing-enabled NO` is carried into CI too now (review round 8, R8-3), so the local
# and CI gates run the identical command — but its actual effect on cross-suite isolation is
# UNVERIFIED, not "load-bearing" as round 7 (R7-16) claimed: a direct measurement (running the
# full app bundle with and without the flag, comparing every test-start/test-end event) found
# IDENTICAL wall-clock timing and concurrency in both cases on this host. `-parallel-testing-
# enabled` is documented as controlling xcodebuild's own multi-destination/multi-bundle
# parallelism, not Swift Testing's in-process task-based scheduler — the two may simply be
# different levers. RestoreLatencyTests' own `.serialized` trait only keeps ITS cases from
# running concurrently with EACH OTHER; nothing currently stops Swift Testing's default
# cross-suite concurrency from interleaving other suites' work inside RestoreLatencyTests' timed
# windows (≤500ms restore, ≤2000ms migration), making a red result indistinguishable from
# contention. Tracked as open debt in sad.md §11 — a real fix needs either an `.xctestplan` with
# per-target parallelization disabled, or restructuring the timed suites under one `.serialized`
# parent, neither attempted here yet.
test-app:
	xcodegen generate
	set -o pipefail; xcodebuild test \
	  -project FocusBar.xcodeproj -scheme FocusBar \
	  -destination 'platform=macOS' -parallel-testing-enabled NO -quiet

vet: check-single-settings-container
	$(foreach pkg,$(PKGS),swift build --package-path $(pkg) &&) true

# AC-12 mechanization (review round 5, NEW-8; round 6, RD6-6): a plain text-count guard, run
# OUTSIDE the App Sandbox as a build-time script — not an in-process xcodebuild test, which
# round 5 tried and reverted because the sandboxed test host hangs on a TCC prompt reading
# arbitrary source files.
#
# Redesigned (review round 11, R11-1) from spelling enumeration to a TOKEN-SCOPE scan, after
# four straight rounds (R8-2, R9-2, R10-2) each patched one more spelling of "construct a
# ModelContainer" — a computed property (`static var x: ModelContainer { try .init(...) }`,
# round 11's own bypass) carries none of the four previously-matched spellings, and the next
# one wouldn't either. The question a spelling list can never fully answer — "is this text a
# ModelContainer construction?" — has an easier, exactly-answerable sibling: "does the literal
# token `ModelContainer` appear anywhere in this small file outside the one function that's
# allowed to mention it at all?" `FocusBarApp.swift` has exactly one legitimate zone: the
# `ResolvedStore` struct (whose `container: ModelContainer` field only ever holds the ONE
# instance `makeStoreContainer` below it builds) through the end of `makeStoreContainer` itself
# (the on-disk attempt, the no-URL default, the in-memory fallback). `makeStores(from:)` and its
# one production caller, `applicationDidFinishLaunching`, both derive `SessionStore`/
# `SettingsStore` from that SAME resolved container and mention `ModelContainer` nowhere — any
# future edit that does, ANY spelling, is exactly the AC-12 violation this guards against.
#
# The zone's bounds are computed structurally (awk brace-depth counting from `static func
# makeStoreContainer`'s own line to where its brace depth returns to 0), not by a second guess
# at spelling — comment lines are stripped first (`grep -v '^\s*//'`) so doc-comment mentions of
# the word never count on either side of the line.
#
# Residual, honestly: still a text scan, not a parser — it cannot see a `ModelContainer` built
# through a type-erased return (`-> Any`, `-> some P`) or reflection, where the literal token
# never appears anywhere at all; nor a brace inside a string literal or interpolation within the
# zone (would mis-locate the zone boundary). Tracked in sad.md §11.
#
# Two more bypasses closed (review round 12, R12-1/R12-2 — round 11's redesign closed the
# SPELLING axis but left two others open):
# - Counts OCCURRENCES (`grep -Eo … | wc -l`), not matching LINES (`grep -Ec`): the old line-count
#   form couldn't see a second, genuinely separate construction appended to an already-matching
#   line inside the zone — mutation-proven, guard passed, whole gate green.
# - Scans EVERY `.swift` file under `App/FocusBar`, not one hardcoded filename: a second container
#   built in a brand-new file — never mentioning `ModelContainer` in `FocusBarApp.swift` at all —
#   previously passed untouched, mutation-proven with a real second on-disk store wired at the one
#   reachable production call site.
# Mutation-verified (round 12): both bypasses above now trip the guard; the round-11 bypasses
# (computed property, typealias-then-use, line-appended construction) still do too.
check-single-settings-container:
	@zonefile=App/FocusBar/FocusBarApp.swift; \
	read start end <<< "$$(awk ' \
		/struct ResolvedStore \{/ { start=NR } \
		/static func makeStoreContainer/ { infunc=1 } \
		infunc { \
			depth += gsub(/\{/,"{") - gsub(/\}/,"}"); \
			if (depth==0) { end=NR; infunc=0 } \
		} \
		END { print start, end } \
	' "$$zonefile")"; \
	if [ -z "$$start" ] || [ -z "$$end" ]; then \
		echo "error: could not locate the ResolvedStore/makeStoreContainer zone in $$zonefile — AC-12 guard cannot run"; \
		exit 1; \
	fi; \
	total_outside=0; \
	for f in $$(find App/FocusBar -name '*.swift'); do \
		if [ "$$f" = "$$zonefile" ]; then \
			inside=$$(sed -n "$${start},$${end}p" "$$f" | grep -v '^\s*//' | grep -Eo '\bModelContainer\b' | wc -l | tr -d ' '); \
			count=$$(grep -v '^\s*//' "$$f" | grep -Eo '\bModelContainer\b' | wc -l | tr -d ' '); \
			outside=$$((count - inside)); \
			if [ "$$inside" -ne 5 ]; then \
				echo "error: expected exactly 5 ModelContainer mentions inside makeStoreContainer's zone (lines $$start-$$end) in $$zonefile, found $$inside — if this is a legitimate refactor (not a new construction), update the expected count in this recipe after confirming no second store was actually added"; \
				exit 1; \
			fi; \
		else \
			outside=$$(grep -v '^\s*//' "$$f" | grep -Eo '\bModelContainer\b' | wc -l | tr -d ' '); \
		fi; \
		total_outside=$$((total_outside + outside)); \
	done; \
	if [ "$$total_outside" -ne 0 ]; then \
		echo "error: ModelContainer is mentioned $$total_outside time(s) outside makeStoreContainer's zone across App/FocusBar — a second container for settings would violate AC-12"; \
		exit 1; \
	fi

build: vet

# --- Running the app by hand -------------------------------------------------
#
# FocusBar is a menu-bar agent (LSUIElement): no Dock icon, no window. After `run`,
# look for the timer glyph at the top-right of the screen. Quit with ⌘Q or `pkill -x FocusBar`.

# Where xcodebuild puts the product, for each of the two configurations below. Queried rather
# than hardcoded — DerivedData paths contain a per-checkout hash.
BUILD_SETTINGS := xcodebuild -project FocusBar.xcodeproj -scheme FocusBar -showBuildSettings
PRODUCTS_DIR    = $(shell $(BUILD_SETTINGS) 2>/dev/null | grep -m1 " BUILT_PRODUCTS_DIR" | awk '{print $$3}')

app-path:
	@echo "$(PRODUCTS_DIR)/FocusBar.app"

# --- Monthly report ----------------------------------------------------------
#
# Scaffolds this month's three artifacts (report, patch map, code diff) — see
# docs/conventions/monthly-reports.md. Defaults to the current month; override with
# MONTH=YYYY-MM, and FROM/TO to pin the range (FROM defaults to the previous release tag).
#
#   make report                          # current month, since the last tag
#   make report MONTH=2026-09 FROM=v0.2.0
#
# Safe to re-run: the report and patch map are never overwritten, only the diff is refreshed.
MONTH ?= $(shell date +%Y-%m)
report:
	./scripts/reports/create-monthly-report.sh $(MONTH) $(FROM) $(TO)

# `run` builds AD-HOC SIGNED, deliberately — do not "simplify" this to a plain build.
#
# project.yml sets CODE_SIGNING_ALLOWED=NO, and App Sandbox only takes effect on a SIGNED binary.
# An unsigned launch therefore has no container, so SwiftData resolves its default location and the
# app writes a real session store to ~/Library/Application Support/default.store — outside any
# sandbox, in a user-visible path shared with every other app that takes the default. That is
# precisely what AC-08 forbids, and `CompositionDegradedStoreTests.testRunWritesNoStoreToTheDefault‐
# Location` fails the gate when it happens (the F27 guard). An unsigned `run` target broke `make
# test` exactly this way the day it was added.
#
# Signing also makes `run` match what actually ships, which is what you want to be driving by hand.
run:
	xcodegen generate
	xcodebuild build -project FocusBar.xcodeproj -scheme FocusBar \
	  -destination 'platform=macOS' -configuration Debug -quiet \
	  CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_IDENTITY=-
	@pkill -x FocusBar 2>/dev/null || true
	open "$(PRODUCTS_DIR)/FocusBar.app"
	@echo "launched (signed + sandboxed) — look for the timer glyph in the menu bar"
	@echo "store: ~/Library/Containers/com.focusbar.app/Data/Library/Application Support/"

# Kept as the explicit name the AC-08 evidence doc refers to
# (reports/2026-08/ac-08-sandbox-container-evidence.md). Same thing as `run`.
run-signed: run
