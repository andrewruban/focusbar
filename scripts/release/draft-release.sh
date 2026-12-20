#!/bin/bash
# Creates the draft release for a version tag (release-packaging AC-02; sad.md §6).
#
#   scripts/release/draft-release.sh v1.0.0 <folder with the image, its checksum and toolchain.txt>
#
# Run by the release workflow only after release.sh succeeded, so nothing is uploaded unless every
# check passed. The draft is never published here: the Maintainer reads it and publishes it.
#
# If an earlier run already made a draft for the tag, that draft is deleted and made again — a
# re-run replaces it. The tag itself is kept (no --cleanup-tag). If the tag's release is already
# published, nothing is changed and the run stops: a published release is never replaced.
#
# Uses the GitHub CLI (`gh`), part of the hosted runner's image (sad.md §2), with the job's own
# repository token. `GH` can point at a stand-in; the release suite does.

set -euo pipefail
. "$(dirname "$0")/lib.sh"

[ $# -eq 2 ] || { echo "usage: draft-release.sh vMAJOR.MINOR.PATCH <folder>" >&2; exit 2; }
tag=$1
folder=$2
GH=${GH:-gh}

rel_check_tag "$tag" || rel_fail "creating the draft" "not a version tag"
version=${tag#v}
image="$folder/FocusBar-$version.dmg"
for file in "$image" "$image.sha256" "$folder/toolchain.txt"; do
    [ -f "$file" ] || rel_fail "creating the draft" "missing $(basename "$file") in $folder"
done

echo "▶ creating the draft"
state=$("$GH" release view "$tag" --json isDraft --jq .isDraft 2>/dev/null || echo none)
case "$state" in
    false)
        rel_fail "creating the draft" "the release for $tag is already published; nothing changed"
        ;;
    true)
        echo "  replacing the draft an earlier run made for $tag"
        "$GH" release delete "$tag" --yes >/dev/null || rel_fail "creating the draft" "could not delete the earlier draft"
        ;;
esac

notes="$folder/release-notes.md"
cat > "$notes" <<NOTES
FocusBar $version.

Download \`FocusBar-$version.dmg\`, open it, drag FocusBar onto the Applications folder, and open it
from Applications. The install guide is \`docs/user-guide/install.md\` in this repository; what
changed is in \`CHANGELOG.md\`.

\`FocusBar-$version.dmg.sha256\` holds the image's SHA-256 checksum; \`toolchain.txt\` names the
commit, the build number and the tools that built it.
NOTES

"$GH" release create "$tag" --draft --verify-tag --title "FocusBar $version" --notes-file "$notes" \
    "$image" "$image.sha256" "$folder/toolchain.txt" \
    || rel_fail "creating the draft" "the release page host refused the draft"
echo "draft release for $tag created; the Maintainer reads it and publishes it"
