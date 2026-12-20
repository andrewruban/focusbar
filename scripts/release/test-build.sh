#!/bin/bash
# `make test-build` — the Maintainer's one command for a checked test build (release-packaging
# AC-06; sad.md §6 "A test build on the Maintainer's Mac").
#
# Needs no credentials. Builds FocusBar ad hoc (build-app.sh --test), puts it in a disk image whose
# name says it is a test build and not for distribution, and runs the release check on both in test
# mode. The last lines say where the image is, how long it took, and that it is not for
# distribution. It does not run the gate — it checks packaging, not behaviour — so run
# `make vet && make test` first (docs/deployment/README.md).
#
# The release suite makes its fixture with this command, so every gate run exercises it.

set -euo pipefail
. "$(dirname "$0")/lib.sh"

started=$(date +%s)
version=$(rel_marketing_version)
build=$(cd "$REL_ROOT" && rel_build_number)
out=${TEST_BUILD_OUT:-$REL_ROOT/.build/test-build}
image="$out/FocusBar-$version-build$build-TEST-BUILD-not-for-distribution.dmg"

app_line=$("$REL_ROOT/scripts/release/build-app.sh" --test | tee /dev/stderr | grep '^app: ') \
    || rel_fail "building" "build-app.sh --test failed"
app=${app_line#app: }

rel_step "making the disk image" "$REL_ROOT/scripts/release/make-dmg.sh" "$app" "$image"
rel_step "the release check" "$REL_ROOT/scripts/release/check-release.sh" --mode test \
    --version "$version" --build "$build" --app "$app" --image "$image"

echo "app: $app"
echo "image: $image"
echo "test build: done in $(( $(date +%s) - started )) s"
echo "This image is a test build, signed only ad hoc: it is not for distribution."
echo "macOS on another Mac will not open it without an override; a signed release needs the Maintainer's Developer ID and notarization credentials (docs/deployment/README.md)."
