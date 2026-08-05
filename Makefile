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

test-packages:
	$(foreach pkg,$(PKGS),swift test --package-path $(pkg) $(TESTING_FLAGS) &&) true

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
