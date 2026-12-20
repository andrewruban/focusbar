# Assertions for the release suite. Each prints what it expected and returns non-zero on a miss,
# which ends the case (cases run under `set -e`).

fail() { echo "ASSERTION FAILED: $*" >&2; return 1; }

assert_eq() { # expected actual [message]
    [ "$1" = "$2" ] || fail "${3:-values differ}: expected [$1], got [$2]"
}

assert_contains() { # haystack needle [message]
    case "$1" in
        *"$2"*) return 0 ;;
    esac
    fail "${3:-text does not contain the expected part}: wanted [$2] in [$1]"
}

assert_not_contains() { # haystack needle [message]
    case "$1" in
        *"$2"*) fail "${3:-text contains a forbidden part}: [$2] found in [$1]" ;;
    esac
    return 0
}

# Runs a command expecting it to fail; its combined output is left in $OUTPUT.
assert_fails() { # command...
    if OUTPUT=$("$@" 2>&1); then
        fail "expected failure, but it succeeded: $* — output: $OUTPUT"
    fi
    return 0
}

# Runs a command expecting it to succeed; its combined output is left in $OUTPUT.
assert_succeeds() { # command...
    if ! OUTPUT=$("$@" 2>&1); then
        fail "expected success, but it failed: $* — output: $OUTPUT"
    fi
    return 0
}
