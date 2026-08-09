# AC-08 verification evidence — session data lives only in the App Sandbox container

**Date:** 2026-08-05 (re-run after review round 2) · **Feature:** `session-persistence` · **AC:** AC-08 (US-06)
**Raised by:** review 2026-08-05, finding F15 (entitlement wired, but no verification evidence recorded)
**Re-run for:** review 2026-08-05 round 2, findings F27 + F28 — §3's check could not detect the
failure mode it claimed to exclude, and a real leak was present at the time it reported clean.

> **Why this document was re-issued.** The first version's §3 searched for `*focusbar*`. SwiftData's
> default store file is named `default.store`, so that pattern could never match it — and a real
> FocusBar store *was* sitting at `~/Library/Application Support/default.store` when the check
> reported "(no results)". The leak came from the app host: `App/FocusBarTests` is a hosted bundle,
> so `xcodebuild test` launched the unsandboxed app, whose delegate built the production container
> at SwiftData's default location. The shipped app is signed and sandboxed and never resolved there,
> so this was a test-harness artifact rather than a defect in shipped behaviour — but it was still
> session data written where AC-08 says none goes. Fixed by skipping persistence setup under the
> test harness; §3 below is now a **content**-based check that would have caught it.

## Why this needs a signed build

`project.yml` sets `CODE_SIGNING_ALLOWED: "NO"` for ordinary development builds, and **App Sandbox
only takes effect on a signed binary** — so the plain `make build` output cannot demonstrate AC-08
at all. This check therefore uses an ad-hoc signed build, which is what `tasks/T1`'s DoD and
`sad.md` §10 call for.

## Command

```
xcodebuild build -project FocusBar.xcodeproj -scheme FocusBar \
  -destination 'platform=macOS' -configuration Debug \
  CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_IDENTITY=-
```

## 1. The sandbox entitlement is embedded and active

```
$ codesign -d --entitlements - --xml FocusBar.app
	<key>com.apple.security.app-sandbox</key>
	<true/>
	<key>com.apple.security.get-task-allow</key>

$ codesign -dv FocusBar.app
Identifier=com.focusbar.app
CodeDirectory v=20400 size=425 flags=0x2(adhoc) hashes=3+7 location=embedded
Signature=adhoc
```

No `com.apple.security.network.*` and no `files.user-selected` / `files.downloads` entitlements are
present — consistent with spec §6.1 (N4, no network) and with "never written to a shared or
user-visible location".

## 2. The store resolves inside the container

The store file was absent before launch and created by the signed app's own first run:

```
store mtime before launch:
(no such file)

$ open FocusBar.app        # signed, ad-hoc, sandboxed

store mtime after launch:
Aug  5 17:43:25 2026 ~/Library/Containers/com.focusbar.app/Data/Library/Application Support/default.store

$ find ~/Library/Containers/com.focusbar.app -name '*.store*'
~/Library/Containers/com.focusbar.app/Data/Library/Application Support/default.store
~/Library/Containers/com.focusbar.app/Data/Library/Application Support/default.store-wal
~/Library/Containers/com.focusbar.app/Data/Library/Application Support/default.store-shm
```

The store did not exist before the launch and does after, so this run — not a leftover — is what
created it, inside the container. The SwiftData store resolves at the sandbox-container default
path (ADR-0001), with no explicit URL in `AppComposition.makeStoreContainer` for production; the
container is what places it there. (`makeStoreContainer` gained an optional `url:` parameter for
tests only — production still passes `nil` and keeps the default, so this property is unchanged.)

## 3. Nothing is written outside the container — checked by CONTENT

The store is identified by the entity tables it holds (`ZSTOREDFOCUSSESSION` /
`ZSTOREDLIVESNAPSHOT`), never by its filename — that is the whole point of the re-run:

```
$ while IFS= read -r f; do
    grep -q -a -e 'ZSTOREDFOCUSSESSION' -e 'ZSTOREDLIVESNAPSHOT' "$f" \
      && echo "LEAK: $f" || echo "not ours: $f"
  done < <(find ~/Library/Application\ Support -maxdepth 2 -name '*.store*')

no .store file at all under ~/Library/Application Support (maxdepth 2)
```

The glob is `*.store*`, not `*.store`: a freshly created SwiftData store keeps its schema in the
`-wal` companion until a checkpoint, so a leak created by the run being checked would leave the main
file effectively empty and the narrower pattern would report clean (round 3, F40).

For comparison, the superseded check on the same clean system:

```
$ find ~/Library/Application\ Support -iname '*focusbar*' -maxdepth 2
(no results)
```

Both report clean here — but only the first would have said anything different when the leak was
present, which is why it replaces the second. The same content check is now automated as a
regression guard in `App/FocusBarTests/CompositionDegradedStoreTests.swift`
("the test run leaves no FocusBar store outside a sandbox container"), so it runs on every `make
test` rather than only when someone remembers to look.

## Verdict

**AC-08 satisfied.** Session data is written only inside FocusBar's private sandbox container, in no
shared or user-visible location, with no network entitlement.

The two limits spec §6.1 and AC-08 state openly remain true and are accepted, not claimed away: a
non-sandboxed process running as the same user can read the container, and the container is
included in the Engineer's own Time Machine backups and Mac-to-Mac migration.
