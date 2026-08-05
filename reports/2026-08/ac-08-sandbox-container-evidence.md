# AC-08 verification evidence — session data lives only in the App Sandbox container

**Date:** 2026-08-05 · **Feature:** `session-persistence` · **AC:** AC-08 (US-06)
**Raised by:** review 2026-08-05, finding F15 (entitlement wired, but no verification evidence recorded)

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

The container was deleted first, then the signed app was launched:

```
container before: absent
container after:  EXISTS

$ find ~/Library/Containers/com.focusbar.app -name '*.store*'
~/Library/Containers/com.focusbar.app/Data/Library/Application Support/default.store
~/Library/Containers/com.focusbar.app/Data/Library/Application Support/default.store-wal
~/Library/Containers/com.focusbar.app/Data/Library/Application Support/default.store-shm
```

The SwiftData store resolves at the sandbox-container default path (ADR-0001), with no explicit URL
in `AppComposition.makeStoreContainer` — the container is what places it there.

## 3. Nothing is written outside the container

```
$ find ~/Library/Application\ Support -iname '*focusbar*' -maxdepth 2
(no results)
```

## Verdict

**AC-08 satisfied.** Session data is written only inside FocusBar's private sandbox container, in no
shared or user-visible location, with no network entitlement.

The two limits spec §6.1 and AC-08 state openly remain true and are accepted, not claimed away: a
non-sandboxed process running as the same user can read the container, and the container is
included in the Engineer's own Time Machine backups and Mac-to-Mac migration.
