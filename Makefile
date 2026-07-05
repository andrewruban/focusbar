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
PKG      := Packages/FocusCore

TESTING_FLAGS := -Xswiftc -F -Xswiftc $(FW) \
                 -Xlinker -F -Xlinker $(FW) \
                 -Xlinker -rpath -Xlinker $(FW) \
                 -Xlinker -rpath -Xlinker $(INTEROP)

.PHONY: test vet build

test:
	swift test --package-path $(PKG) $(TESTING_FLAGS)

vet:
	swift build --package-path $(PKG)

build: vet
