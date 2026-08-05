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

.PHONY: test test-packages test-app vet build

# `test` is the gate. It must cover BOTH the SwiftPM packages and the app-level bundle
# (App/FocusBarTests) — the app suite is where the persistence coordinator, the composition
# root and the popover seam are tested, and a package-only gate silently ignores every one
# of them.
test: test-packages test-app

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
test-app:
	xcodegen generate
	set -o pipefail; xcodebuild test \
	  -project FocusBar.xcodeproj -scheme FocusBar \
	  -destination 'platform=macOS' -quiet

vet:
	$(foreach pkg,$(PKGS),swift build --package-path $(pkg) &&) true

build: vet
