import Testing
import Foundation
import ImageIO

/// T1 — release-packaging AC-12: FocusBar carries its own icon, at every size macOS asks for, from
/// one master drawing kept with the source.
///
/// What this suite covers, and what it leaves to others:
/// - The test host is the built FocusBar.app (`TEST_HOST`), so `Bundle.main` is the app as built:
///   it must name `AppIcon` as its icon, which the asset compiler only writes when the target's
///   `ASSETCATALOG_COMPILER_APPICON_NAME` names a set that exists.
/// - The catalog in the source must list the ten images of a macOS icon set, each a PNG of exactly
///   its pixel size.
/// - That each image is a rendering of the master is `make-app-icon.swift --check`, run by the
///   release suite (`make test-release`) — it needs to run the master, which this host does not.
/// - That the built app's `Assets.car` holds all ten renditions is the release check's
///   (`check-release.sh`): Xcode 26 and later write only four of them into `AppIcon.icns`.
///
/// It also pins the two App Store keys this slice adds to `Info.plist` (spec AC-09's category; the
/// export-compliance answer the listing gives), read from the built app rather than the source so a
/// build setting that dropped them would show.
@Suite("App icon and App Store keys (release-packaging AC-12, AC-09)")
struct AppIconTests {

    static let iconSet: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // App/FocusBarTests
        .deletingLastPathComponent()   // App
        .appendingPathComponent("FocusBar/Assets.xcassets/AppIcon.appiconset")

    /// The ten images of a macOS app icon set: file name and pixel size.
    static let expected: [(name: String, pixels: Int)] = [16, 32, 128, 256, 512].flatMap { points in
        [("icon_\(points)x\(points).png", points), ("icon_\(points)x\(points)@2x.png", points * 2)]
    }

    @Test("the built app names AppIcon as its icon")
    func builtAppNamesItsIcon() {
        let info = Bundle.main.infoDictionary ?? [:]
        #expect(Bundle.main.bundleIdentifier == "com.focusbar.app",
                "the test host must be FocusBar.app for this read to mean anything")
        #expect(info["CFBundleIconName"] as? String == "AppIcon")
        #expect(info["CFBundleIconFile"] as? String == "AppIcon")
        #expect(Bundle.main.url(forResource: "Assets", withExtension: "car") != nil,
                "the compiled asset catalog must be in the app's resources")
    }

    @Test("the catalog lists exactly the ten sizes, each a PNG of its pixel size")
    func catalogHoldsTheTenSizes() throws {
        let contents = try Data(contentsOf: Self.iconSet.appendingPathComponent("Contents.json"))
        let object = try #require(try JSONSerialization.jsonObject(with: contents) as? [String: Any])
        let images = try #require(object["images"] as? [[String: Any]])
        let listed = Set(images.compactMap { $0["filename"] as? String })
        #expect(listed == Set(Self.expected.map(\.name)))
        #expect(images.allSatisfy { $0["idiom"] as? String == "mac" })

        for image in Self.expected {
            let url = Self.iconSet.appendingPathComponent(image.name)
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil), "\(image.name) is missing")
            #expect(CGImageSourceGetType(source) as String? == "public.png", "\(image.name) is not a PNG")
            let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil), "\(image.name) does not decode")
            #expect(decoded.width == image.pixels && decoded.height == image.pixels,
                    "\(image.name) is \(decoded.width)×\(decoded.height), expected \(image.pixels)×\(image.pixels)")
        }
    }

    @Test("Info.plist gives the App Store's category and export-compliance answers")
    func appStoreKeys() {
        let info = Bundle.main.infoDictionary ?? [:]
        #expect(info["LSApplicationCategoryType"] as? String == "public.app-category.productivity")
        #expect(info["ITSAppUsesNonExemptEncryption"] as? Bool == false)
    }
}
