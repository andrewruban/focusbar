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

.PHONY: test test-packages test-app test-release test-build app-icon vet build app-build run run-signed app-path report verify-report-series

# `test` is the gate. It must cover BOTH the SwiftPM packages and the app-level bundle
# (App/FocusBarTests) — the app suite is where the persistence coordinator, the composition
# root and the popover seam are tested, and a package-only gate silently ignores every one
# of them. This includes AC-12 (one physical settings container, no second store location):
# review round 4 (F7) through round 13 mechanized that as a build-time `grep`-based text scan
# (`check-single-settings-container.sh`), redesigned four times across rounds 8–13 as each
# round found a new bypass. Round 14 retired it: a source-text scan can only ever approximate
# "no second ModelContainer", and was defeated by ordinary Swift (leading-dot type inference,
# an in-zone `typealias`, scope gaps) faster than it could be patched. AC-12 is now enforced by
# `CompositionSettingsWiringTests.launchProductionStoreWiringSharesOnePhysicalContainer`, an
# app-bundle test that calls the REAL production entry point
# (`AppComposition.resolveLaunchStores`, which `applicationDidFinishLaunching` calls and
# nothing else) and proves BEHAVIORALLY — by writing through both stores and reopening the
# same URL from independent instances — that they share one physical file. See that function's
# own doc comment and `sad.md` §11 for the full history and the three residuals this still
# doesn't cover.
#
# The third suite, `test-release`, is release-packaging's (ADR-0006): the release scripts' own
# cases, plus — as later tasks add them — one real ad-hoc Release build, its disk image, and the
# release check run on it and on deliberately broken copies. It is in the gate, not a separate CI
# step, so that a contributor who runs only the gate still runs it.
test: test-packages test-app test-release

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
#
# The result bundle and `scripts/check-test-run.sh` close a hole in the gate itself (session-flow
# review round 18, R18-G1): a test case that crashes the test host makes xcodebuild restart the
# runner and carry on, and it can still exit 0 with the bundle saying "Passed" — the crashed case
# is just missing. A mutation run did exactly that in 1 of 4 attempts (601 of 602 cases), and in
# 6 of 7 in round 19. The script fails the gate on the restart the action log records; what that
# does and does not catch (a crash at test-host teardown, for one) is in its header. The bundle is
# removed first because xcodebuild refuses to overwrite one; `.build/` is gitignored.
APP_TEST_RESULTS := .build/app-tests.xcresult

test-app:
	xcodegen generate
	rm -rf $(APP_TEST_RESULTS)
	set -o pipefail; xcodebuild test \
	  -project FocusBar.xcodeproj -scheme FocusBar \
	  -destination 'platform=macOS' -parallel-testing-enabled NO -quiet \
	  -resultBundlePath $(APP_TEST_RESULTS)
	scripts/check-test-run.sh $(APP_TEST_RESULTS)

# The release suite — see `test` above and the header of scripts/release/tests/run.sh.
test-release:
	scripts/release/tests/run.sh

# The Maintainer's one command for a checked test build (release-packaging AC-06): an ad-hoc
# Release build in a disk image named as a test build, with the release check run on it. Needs no
# credentials and is not for distribution; run the gate first. See docs/deployment/README.md.
test-build:
	scripts/release/test-build.sh

# Regenerates the app icon's ten PNGs and its Contents.json from the master drawing
# (release-packaging AC-12). Commit the result with the change to the drawing; the release suite's
# icon case fails the gate if the committed images and the master disagree.
app-icon:
	swift scripts/release/make-app-icon.swift --write App/FocusBar/Assets.xcassets/AppIcon.appiconset

vet:
	$(foreach pkg,$(PKGS),swift build --package-path $(pkg) &&) true

build: vet

app-build:
	xcodegen generate
	xcodebuild build -project FocusBar.xcodeproj -scheme FocusBar -destination 'platform=macOS' -quiet

# --- Running the app by hand -------------------------------------------------
#
# FocusBar is a menu-bar agent (LSUIElement): no Dock icon, no window. After `run`,
# look for the timer glyph at the top-right of the screen. Quit with "Quit FocusBar" — in the
# popover, or in the menu a right click on the glyph shows;
# `pkill -x FocusBar` ends the process without letting the app save first.

# Where xcodebuild puts the product, for each of the two configurations below. Queried rather
# than hardcoded — DerivedData paths contain a per-checkout hash.
BUILD_SETTINGS := xcodebuild -project FocusBar.xcodeproj -scheme FocusBar -showBuildSettings
PRODUCTS_DIR    = $(shell $(BUILD_SETTINGS) 2>/dev/null | grep -m1 " BUILT_PRODUCTS_DIR" | awk '{print $$3}')

app-path:
	@echo "$(PRODUCTS_DIR)/FocusBar.app"

# --- Release part report ------------------------------------------------------
#
# Scaffolds the next sequential one-commit patch part — see
# docs/conventions/part-reports.md. One part per shipped feature/release, numbered
# sequentially — NOT keyed to calendar time, since more than one feature can ship in the
# same month (parts 2 and 3 both shipped in August 2026). Defaults to the next unused part
# number; override with PART=N. The range is always HEAD^..HEAD.
#
#   make report                     # next part, from HEAD^..HEAD
#   make report PART=8
#
# A generated part is immutable. Commit its artifacts before beginning the next code step.
PART ?= $(shell n=1; while [ -d reports/part$$n ]; do n=$$((n+1)); done; echo $$n)
report:
	./scripts/reports/create-part-report.sh $(PART)

verify-report-series:
	./scripts/reports/verify-patch-series.sh reports/series.tsv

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
# (reports/part2/ac-08-sandbox-container-evidence.md). Same thing as `run`.
run-signed: run
