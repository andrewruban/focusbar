---
status: Living
updated_at: "2026-12-20"
---

# Domain Context — release-packaging

Feature-scoped terms. The Engineer role is canonical in `docs/features/timer-core/CONTEXT.md`; open
at login in `docs/features/app-chrome-settings/CONTEXT.md`; the welcome in
`docs/features/first-run-onboarding/CONTEXT.md`.

## Glossary

- Maintainer — the person who publishes FocusBar: holds the Apple Developer account and its signing credentials, pushes version tags, and submits to the App Store. Today the owner. NOT the Engineer: the Engineer installs and uses a release and never needs an account, a credential or a terminal. NOT the author of the code changes: merging, tagging and publishing are the Maintainer's.
- Release credentials — what only the Maintainer holds and what a signed release needs: the Developer ID signing identity, its team, and the means to submit for notarization. Kept in the Maintainer's Keychain on their Mac and as encrypted secrets of the repository. NOT in the repository, a build log or a release asset, ever.
- Version tag — a git tag of the form `vMAJOR.MINOR.PATCH` that the Maintainer pushes, on a commit already merged into the main line, to publish that version. Its number must equal the version the app itself reports. NOT a branch, and NOT the build number.
- Signed release — a build of FocusBar signed with the Maintainer's Developer ID, with the hardened runtime, notarized by Apple and stapled, packaged in a disk image that is itself signed and notarized. The only build meant for Engineers. NOT a test build.
- Test build — a build made without release credentials, signed only ad hoc, so it runs on the Mac that built it and can be checked, but macOS will not open it elsewhere without the Engineer overriding Gatekeeper. Its file name says it is a test build. NOT for distribution, and never attached to a release.
- Disk image — the file an Engineer downloads for a direct install: opening it shows FocusBar next to a shortcut to the Applications folder and the instruction to drag it there. NOT an installer: nothing runs when it opens.
- Release check — the checks run on a built app or disk image before it can leave the build step: its signature (the Maintainer's Developer ID with the hardened runtime for a signed release, ad hoc for a test build), the App Sandbox in effect, the declared entitlements and no others, the bundle identifier, the icon, and its version and build number. A signed release passes it twice: before it is sent to Apple, and after its notarization ticket is stapled, when the ticket and macOS's own assessment are checked too. NOT the gate (`make vet && make test`), which tests the source and runs before it.
- Draft release — the unpublished release page the release workflow creates for a version tag, with the disk image and its checksum attached; the Maintainer reads it and publishes it. NOT a published release: nothing reaches an Engineer until the Maintainer publishes.
