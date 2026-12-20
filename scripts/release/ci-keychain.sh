#!/bin/bash
# The release job's credentials on a hosted runner, and their removal (release-packaging AC-05;
# sad.md §7, §8 "Credentials"). CI only — on the Maintainer's Mac the login keychain holds them.
#
#   scripts/release/ci-keychain.sh setup      # before release.sh
#   scripts/release/ci-keychain.sh teardown   # always, pass or fail
#
# setup needs, from the release environment's secrets:
#   DEVELOPER_ID_P12_BASE64, DEVELOPER_ID_P12_PASSWORD   the Developer ID certificate and key
#   NOTARY_API_KEY_P8_BASE64                             the App Store Connect key (Developer role)
#   KEYCHAIN_PASSWORD                                    any value; protects the temporary keychain
# It makes a keychain in the runner's temporary folder, imports the identity so only codesign and
# security may use it, puts the keychain first on the user search list, and writes the
# notarization key to a file readable only by the job, whose path it hands on as
# NOTARY_API_KEY_PATH (to $GITHUB_ENV when set). The decoded certificate never outlives setup.
#
# teardown deletes the keychain and the key file and restores the search list. It succeeds when
# there is nothing to remove, so the workflow can run it in an `always()` step.
#
# No secret is printed: values go to `security` as arguments and to files, never to the log.
# `SECURITY` can point at a stand-in; the release suite does, so it never touches a real keychain.

set -euo pipefail
. "$(dirname "$0")/lib.sh"

SECURITY=${SECURITY:-security}
# The hosted runner's per-job temporary folder. Setup refuses without it (below), so a run on the
# Maintainer's Mac cannot reorder their keychain search list.
dir=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
keychain="$dir/focusbar-release.keychain-db"
saved_list="$dir/focusbar-release.search-list"
key_file="$dir/focusbar-notary-key.p8"

# The user search list saved by setup, one keychain per line, into the array `saved`.
read_saved_list() {
    saved=()
    while IFS= read -r line; do
        [ -n "$line" ] && saved+=("$line")
    done < "$saved_list"
}

case "${1:-}" in
    setup)
        [ -n "${RUNNER_TEMP:-}" ] || rel_fail "signing" \
            "ci-keychain.sh is for the release workflow's runner (RUNNER_TEMP is not set); on the Maintainer's Mac the login keychain holds the identity"
        for variable in DEVELOPER_ID_P12_BASE64 DEVELOPER_ID_P12_PASSWORD KEYCHAIN_PASSWORD; do
            [ -n "${!variable:-}" ] || rel_fail "signing" "$variable is not set in the release environment"
        done
        [ -n "${NOTARY_API_KEY_P8_BASE64:-}" ] \
            || rel_fail "notarizing the app" "NOTARY_API_KEY_P8_BASE64 is not set in the release environment"
        umask 077
        echo "▶ preparing the temporary keychain"
        "$SECURITY" list-keychains -d user | sed -e 's/^ *"//' -e 's/" *$//' > "$saved_list"
        "$SECURITY" create-keychain -p "$KEYCHAIN_PASSWORD" "$keychain"
        "$SECURITY" set-keychain-settings -lut 21600 "$keychain"
        "$SECURITY" unlock-keychain -p "$KEYCHAIN_PASSWORD" "$keychain"
        certificate=$(mktemp "$dir/focusbar-identity.XXXXXX")
        printf '%s' "$DEVELOPER_ID_P12_BASE64" | base64 --decode > "$certificate"
        status=0
        "$SECURITY" import "$certificate" -k "$keychain" -f pkcs12 -P "$DEVELOPER_ID_P12_PASSWORD" \
            -T /usr/bin/codesign -T /usr/bin/security >/dev/null || status=$?
        rm -f "$certificate"
        [ "$status" -eq 0 ] || rel_fail "signing" "the Developer ID certificate could not be imported"
        "$SECURITY" set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" \
            "$keychain" >/dev/null
        read_saved_list
        "$SECURITY" list-keychains -d user -s "$keychain" ${saved[@]+"${saved[@]}"}
        printf '%s' "$NOTARY_API_KEY_P8_BASE64" | base64 --decode > "$key_file"
        echo "NOTARY_API_KEY_PATH=$key_file"
        if [ -n "${GITHUB_ENV:-}" ]; then
            echo "NOTARY_API_KEY_PATH=$key_file" >> "$GITHUB_ENV"
        fi
        echo "temporary keychain ready"
        ;;
    teardown)
        echo "▶ removing the temporary keychain"
        if [ -f "$saved_list" ]; then
            read_saved_list
            "$SECURITY" list-keychains -d user -s ${saved[@]+"${saved[@]}"} || true
            rm -f "$saved_list"
        fi
        # Fails harmlessly when setup never made it.
        "$SECURITY" delete-keychain "$keychain" 2>/dev/null || true
        rm -f "$key_file"
        echo "temporary keychain removed"
        ;;
    *)
        echo "usage: ci-keychain.sh setup | teardown" >&2
        exit 2
        ;;
esac
