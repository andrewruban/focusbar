#!/bin/sh
# AC-12 mechanization (review round 5, NEW-8; round 6, RD6-6) — a plain text-scan guard, run
# OUTSIDE the App Sandbox as a build-time script, not an in-process xcodebuild test (round 5
# tried and reverted that: the sandboxed test host hangs on a TCC prompt reading arbitrary
# source files).
#
# Extracted from the Makefile into its own script (review round 13) once the logic outgrew a
# maintainable `$$`-escaped one-liner — this is the guard's FOURTH redesign after eight straight
# rounds (R8-2, R9-2, R10-2, R11-1, R12-1/R12-2, R13-1..R13-4) each found one more bypass:
#
#   round 8-10: spelling enumeration ("ModelContainer(", ".init(", a typed-let, "-> ModelContainer")
#     kept missing the next construction shape (a computed property, round 11's own bypass).
#   round 11: redesigned to a TOKEN-SCOPE scan — flag any mention of the bare `ModelContainer`
#     token outside `FocusBarApp.swift`'s one legitimate zone (`ResolvedStore` struct through the
#     end of `makeStoreContainer`) — robust against unknown construction spellings, since it does
#     not care HOW something constructs one, only THAT the type name appears where it shouldn't.
#   round 12: two more axes closed — occurrences, not matching LINES (`grep -Eo | wc -l`, not
#     `grep -Ec`), and every `.swift` file under `App/FocusBar`, not one hardcoded filename.
#   round 13: FOUR more axes found in one round:
#     - the scan never covered `Packages/FocusData`, which CLAUDE.md itself names as the ONLY
#       other legitimate place SwiftData appears — `SessionStore`/`SettingsStore` there both hold
#       an injected `ModelContainer` (a TYPE REFERENCE, never a construction), so simply adding
#       the package to the App/FocusBar zero-tolerance scan would flag their own legitimate code.
#     - a `.swift` filename containing a space silently dropped out of the old `for f in $(find …)`
#       loop (unquoted word-splitting).
#     - the in-zone check was a total-occurrence EQUALITY (`inside == 5`), which a compensating
#       edit could net back to the same total while swapping a legitimate mention for a real
#       second construction.
#     - `grep -v '^\s*//'` stripped only WHOLE-LINE comments, so a trailing comment, a block
#       comment, or a string literal mentioning the word broke the guard on legitimate code.
#
# This version:
#   - strips whole-line and trailing `//` comments, and single-line `/* ... */` block comments,
#     before every count (closes the false-fail axis) — still cannot see a `//` or `/* */` inside
#     a STRING LITERAL that happens to contain one, nor a genuinely multi-line `/* ... */` block;
#     that residual is accepted, see the bottom of this file.
#   - scans `App/FocusBar` AND `Packages/FocusData/Sources`, collecting filenames NUL-delimited
#     into a temp file and reading them back with `read -r -d ''` in a loop fed by input
#     REDIRECTION (not a pipe) — a pipe into `while read` runs the loop in a subshell under
#     bash/dash, silently discarding every variable the loop sets once it exits; redirection from
#     a real file does not. This also means a filename containing a space, a newline, or any other
#     byte survives intact (closes the space-in-filename axis).
#   - in `App/FocusBar`, keeps round 11's zero-tolerance-outside-the-zone token scan, with the
#     in-zone check now bounding CONSTRUCTIONS specifically (`ModelContainer(` / `.init(` — the
#     zone's own three real call sites), not a total-mention equality (closes the netting axis):
#     shedding an unrelated type annotation elsewhere in the zone no longer buys room for a new
#     construction, because constructions and bare type annotations are counted separately.
#   - in `Packages/FocusData/Sources`, allows exactly `SessionStore.swift` and `SettingsStore.swift`
#     to each carry their two known, injected-dependency mentions (a stored-property type and an
#     init-parameter type) — verified to be bare type references, not constructions, by requiring
#     the file's TOTAL mention count stay frozen at 2 AND none of those two lines contain `(`
#     immediately after the token, `->` before it, or `=` after it (ruling out a mutation that
#     turns an injected property into a self-constructing one on the same line, which would not
#     change the file's total occurrence count). Every OTHER file under
#     `Packages/FocusData/Sources` gets zero tolerance, same as `App/FocusBar`'s outside-zone rule.
#
# Residual, honestly: still a text scan, not a parser. A `ModelContainer` built through a
# type-erased return (`-> Any`, `-> some P`) or reflection, where the literal token never appears
# anywhere at all, remains invisible; the STRING literal `"ModelContainer"` (e.g. inside a debug
# label, unrelated to the type) still false-fails the guard, mutation-confirmed round 13 — genuinely
# distinguishing string content from code requires a real lexer, which is a bigger investment this
# round's fix does not make (no such literal exists in the codebase today). A genuinely multi-line
# `/* ... */` block comment (opening and closing braces on different lines) is also unhandled — this
# codebase's own convention is `///` doc comments and single-line `//`/`/* */`, so this is a
# theoretical gap, not an active one. Tracked in sad.md §11.

set -eu

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

zonefile="App/FocusBar/FocusBarApp.swift"
if [ ! -f "$zonefile" ]; then
    echo "error: $zonefile not found — AC-12 guard cannot run"
    exit 1
fi

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

# Strips full-line AND trailing `//` comments from stdin.
strip_comments() {
    sed -e 's|^[[:space:]]*//.*$||' -e 's|//.*$||' -e 's|/\*.*\*/||g' -e 's|^[[:space:]]*/\*.*$||'
}

# Locates the ResolvedStore..makeStoreContainer zone by brace-depth counting from
# `static func makeStoreContainer`'s own line to where its depth returns to 0.
zone="$(awk '
    /struct ResolvedStore \{/ { start = NR }
    /static func makeStoreContainer/ { infunc = 1 }
    infunc {
        depth += gsub(/\{/, "{") - gsub(/\}/, "}")
        if (depth == 0) { end = NR; infunc = 0 }
    }
    END { print start, end }
' "$zonefile")"
zone_start="$(echo "$zone" | cut -d' ' -f1)"
zone_end="$(echo "$zone" | cut -d' ' -f2)"
if [ -z "$zone_start" ] || [ -z "$zone_end" ]; then
    echo "error: could not locate the ResolvedStore/makeStoreContainer zone in $zonefile — AC-12 guard cannot run"
    exit 1
fi

fail=0

# --- App/FocusBar: zero-tolerance token scan outside the one legitimate zone ---------------

find App/FocusBar -name '*.swift' -print0 > "$tmpdir/focusbar-files"
while IFS= read -r -d '' f; do
    if [ "$f" = "$zonefile" ]; then
        outside="$(sed -n "1,$((zone_start - 1))p;$((zone_end + 1)),\$p" "$f" | strip_comments | grep -Eo '\bModelContainer\b' | wc -l | tr -d ' ')"
        constructions="$(sed -n "${zone_start},${zone_end}p" "$f" | strip_comments | grep -Eo '\bModelContainer\(|\bModelContainer\.init\(' | wc -l | tr -d ' ')"
        if [ "$constructions" -ne 3 ]; then
            echo "error: expected exactly 3 ModelContainer construction call sites inside makeStoreContainer's zone (lines $zone_start-$zone_end) in $f, found $constructions — if this is a legitimate refactor of the zone's own three attempts (not a new construction), update the expected count in this script after confirming no second store was actually added"
            fail=1
        fi
    else
        outside="$(strip_comments < "$f" | grep -Eo '\bModelContainer\b' | wc -l | tr -d ' ')"
    fi
    if [ "$outside" -gt 0 ]; then
        echo "error: $f mentions ModelContainer $outside time(s) outside makeStoreContainer's zone — a second container for settings would violate AC-12"
        fail=1
    fi
done < "$tmpdir/focusbar-files"

# --- Packages/FocusData/Sources: SessionStore.swift and SettingsStore.swift each carry exactly
#     2 injected-dependency type-reference mentions; every other file gets zero tolerance ------

allowed_focusdata_files="Packages/FocusData/Sources/FocusData/SessionStore.swift Packages/FocusData/Sources/FocusData/SettingsStore.swift"

find Packages/FocusData/Sources -name '*.swift' -print0 > "$tmpdir/focusdata-files"
while IFS= read -r -d '' f; do
    is_allowed=0
    for allowed in $allowed_focusdata_files; do
        [ "$f" = "$allowed" ] && is_allowed=1
    done

    matches="$(strip_comments < "$f" | grep -E '\bModelContainer\b' || true)"
    if [ -z "$matches" ]; then
        count=0
    else
        count="$(printf '%s\n' "$matches" | grep -Ec '\bModelContainer\b' || true)"
    fi

    if [ "$is_allowed" -eq 1 ]; then
        if [ "$count" -ne 2 ]; then
            echo "error: expected exactly 2 ModelContainer type-reference mentions (the stored property and the init parameter) in $f, found $count — if this is a legitimate refactor, update the expected count in this script after confirming no construction was added"
            fail=1
        fi
        # None of the allowed mentions may look like a construction: a call `(`, a return arrow
        # `->`, or an assignment `=` on the same line would mean the "injected dependency" shape
        # has been replaced with self-construction, without necessarily changing the count above.
        if [ -n "$matches" ]; then
            constructionish="$(printf '%s\n' "$matches" | grep -Ec '\bModelContainer\s*\(|\bModelContainer\.init\(|->\s*ModelContainer|\bModelContainer\??\s*=' || true)"
        else
            constructionish=0
        fi
        if [ "$constructionish" -gt 0 ]; then
            echo "error: $f has a ModelContainer mention that looks like a construction (a call, a return type, or an assignment), not a plain injected-dependency type reference — a second container for settings would violate AC-12"
            fail=1
        fi
    else
        if [ "$count" -gt 0 ]; then
            echo "error: $f mentions ModelContainer $count time(s) — only SessionStore.swift and SettingsStore.swift may reference this type, as an injected dependency — a second container for settings would violate AC-12"
            fail=1
        fi
    fi
done < "$tmpdir/focusdata-files"

exit $fail
