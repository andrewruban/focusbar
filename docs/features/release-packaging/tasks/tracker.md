# Tracker — release-packaging

> Status of every task in the epic. `implement` updates `done` as it commits each task.
> States: `todo` · `in_progress` · `blocked` · `review` · `done`.

| # | Task | Layer | Owner | Estimate | Blocked by | Status |
|---|---|---|---|---|---|---|
| T1 | Add the icon master script, the AppIcon catalog and the App Store plist keys | ui | Andrii R | M | — | done |
| T2 | Add lib.sh (version, tag check, build number, named steps) and the release suite runner | app | Andrii R | M | — | done |
| T3 | Add build-app.sh and make-dmg.sh for test and release modes | app | Andrii R | M | T2 | done |
| T4 | Add check-release.sh and its broken-copy cases | app | Andrii R | L | T1, T3 | todo |
| T5 | Add test-build.sh and make test-build | app | Andrii R | S | T4 | todo |
| T6 | Add release.sh: credentials, sign, notarize and staple the app, then the image, checksum and toolchain | app | Andrii R | L | T4 | todo |
| T7 | Add draft-release.sh and ci-keychain.sh | app | Andrii R | M | T2 | todo |
| T8 | Add setup-toolchain.sh, the release workflow and ReleaseWorkflowTests | wiring | Andrii R | M | T6, T7 | todo |
| T9 | Add ShippedCodePrivacyTests and the privacy policy | tests | Andrii R | S | — | todo |
| T10 | Rewrite the runbook, add the install guide and ReleaseDocumentsTests for both | docs | Andrii R | M | T5, T6, T7, T8 | todo |
| T11 | Add the App Store listing draft, the support page, and the listing checks | docs | Andrii R | M | T9, T10 | todo |

**Total:** 11 tasks, ~10 person-days.
