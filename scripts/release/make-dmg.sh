#!/bin/bash
# Puts FocusBar in a disk image (release-packaging AC-01, AC-10; sad.md §4 "The disk image").
#
#   scripts/release/make-dmg.sh <FocusBar.app> <out.dmg> [--sign "<Developer ID identity>"]
#
# The image is a compressed read-only HFS+ volume named FocusBar holding exactly three things: the
# app, a link to /Applications, and a plain-text read-me whose name is the instruction to drag
# FocusBar onto Applications. Nothing in it runs. There is no background picture and no Finder
# layout script: those need Finder automation, which a headless CI runner cannot do.
#
# With --sign the image itself is signed with a secure timestamp, as notarizing it requires
# (spec AC-02). The app is copied with `ditto`, which keeps its signature and stapled ticket.

set -euo pipefail
. "$(dirname "$0")/lib.sh"

if [ $# -ne 2 ] && [ $# -ne 4 ]; then
    echo "usage: make-dmg.sh <FocusBar.app> <out.dmg> [--sign <identity>]" >&2
    exit 2
fi
app=$1
image=$2
identity=""
if [ $# -eq 4 ]; then
    [ "$3" = "--sign" ] || { echo "usage: make-dmg.sh <FocusBar.app> <out.dmg> [--sign <identity>]" >&2; exit 2; }
    identity=$4
fi
[ -d "$app" ] || rel_fail "making the disk image" "no app at $app"

READ_ME_NAME="Drag FocusBar onto Applications.txt"

stage=$(mktemp -d "${TMPDIR:-/tmp}/focusbar-dmg.XXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/FocusBar.app"
ln -s /Applications "$stage/Applications"
cp "$REL_ROOT/scripts/release/dmg-read-me.txt" "$stage/$READ_ME_NAME"

rm -f "$image"
mkdir -p "$(dirname "$image")"
hdiutil create -quiet -volname FocusBar -srcfolder "$stage" -fs HFS+ \
    -format UDZO -imagekey zlib-level=9 "$image" \
    || rel_fail "making the disk image" "hdiutil create failed"

if [ -n "$identity" ]; then
    codesign --sign "$identity" --timestamp "$image" \
        || rel_fail "signing the disk image" "codesign failed"
fi
echo "image: $image"
