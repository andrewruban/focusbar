# The icon master (release-packaging AC-12): the committed images are renderings of the drawing in
# scripts/release/make-app-icon.swift, within the tolerance sad.md §4 states.

ICON_SET="$REPO_ROOT/App/FocusBar/Assets.xcassets/AppIcon.appiconset"
MASTER="$REPO_ROOT/scripts/release/make-app-icon.swift"

test_the_committed_icon_images_match_the_master() {
    assert_succeeds swift "$MASTER" --check "$ICON_SET"
    assert_contains "$OUTPUT" "all ten sizes match the master"
}

test_an_image_that_no_longer_matches_fails_naming_its_size() {
    ditto "$ICON_SET" "$CASE_TMP/AppIcon.appiconset"
    sips --rotate 90 "$CASE_TMP/AppIcon.appiconset/icon_128x128.png" >/dev/null
    assert_fails swift "$MASTER" --check "$CASE_TMP/AppIcon.appiconset"
    assert_contains "$OUTPUT" "icon_128x128.png: differs from the master"
}

test_an_image_of_the_wrong_size_fails() {
    ditto "$ICON_SET" "$CASE_TMP/AppIcon.appiconset"
    sips -z 30 30 "$CASE_TMP/AppIcon.appiconset/icon_16x16@2x.png" >/dev/null
    assert_fails swift "$MASTER" --check "$CASE_TMP/AppIcon.appiconset"
    assert_contains "$OUTPUT" "icon_16x16@2x.png: is 30×30 px, expected 32×32"
}

test_a_missing_image_fails() {
    ditto "$ICON_SET" "$CASE_TMP/AppIcon.appiconset"
    rm "$CASE_TMP/AppIcon.appiconset/icon_512x512@2x.png"
    assert_fails swift "$MASTER" --check "$CASE_TMP/AppIcon.appiconset"
    assert_contains "$OUTPUT" "icon_512x512@2x.png: missing or unreadable"
}
