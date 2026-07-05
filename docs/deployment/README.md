# Deployment — FocusBar (macOS)

FocusBar is a local-first, sandboxed macOS app. "Deployment" means **build → code-sign → notarize → package (DMG) → distribute (Mac App Store or direct DMG + appcast)**. There is no server, container, or environment file.

## Prerequisites

- Apple Developer Program membership.
- **Developer ID Application** certificate (direct DMG) and/or **Apple Distribution** certificate (App Store).
- App-specific password or an App Store Connect API key for `notarytool`.
- Xcode + command line tools; `xcodegen` (project generation, ADR-0004).

Secrets (certs, API keys, app-specific passwords) live in the **login Keychain** locally and in **GitHub Actions encrypted secrets** in CI — never in the repo, never in an `.env` file.

## Build & package (direct DMG)

```bash
# 1. Generate the Xcode project
xcodegen generate

# 2. Archive
xcodebuild -scheme FocusBar -configuration Release \
  -archivePath build/FocusBar.xcarchive archive

# 3. Export a Developer ID-signed .app
xcodebuild -exportArchive -archivePath build/FocusBar.xcarchive \
  -exportOptionsPlist ExportOptions.plist -exportPath build/export

# 4. Notarize (staple after success)
xcrun notarytool submit build/export/FocusBar.app.zip \
  --keychain-profile "AC_NOTARY" --wait
xcrun stapler staple build/export/FocusBar.app

# 5. Build the DMG
scripts/release/build-dmg.sh build/export/FocusBar.app
```

## App Store submission

1. Set the **Apple Distribution** signing identity + App Store provisioning profile.
2. `xcodebuild -exportArchive` with an App Store `ExportOptions.plist`.
3. Upload via `xcrun altool`/`notarytool` or Transporter.
4. Complete App Store Connect metadata: privacy labels (no data collected / no network — v1 plan §9), support + privacy-policy URLs, description, category.

## Rollback

- Direct DMG: re-publish the previous notarized DMG + appcast entry; bump the appcast to point back.
- App Store: submit an expedited fix or use "remove from sale" / phased-release pause; there is no in-place downgrade.

## Evidence for monthly reports

Save to `reports/YYYY-MM/deployment-logs/`:
- `notarytool` submission + `stapler` output,
- GitHub Actions release-pipeline log,
- DMG build log,
- App Store Connect submission confirmation.
