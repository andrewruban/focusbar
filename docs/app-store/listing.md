# App Store listing draft — FocusBar

The text the Maintainer enters in App Store Connect for FocusBar (release-packaging spec AC-09). Every
field App Store Connect asks for in the listing is below, ready to paste; the description names only
features that have shipped, each traced to its spec under Feature traces. `ReleaseDocumentsTests`
checks this file on every gate run: every field present and within App Store Connect's length limit,
no placeholder text, every feature traced to a spec in a feature folder with a part report, and every
address a file on the public repository's main line.

Open questions before submitting — whether App Store Connect accepts this name and the bundle ID
`com.focusbar.app`, and whether v1.0.0 goes to the App Store at all — are the Maintainer's
(`docs/features/release-packaging/spec.md` §8).

## Name

FocusBar

## Subtitle

Focus timer in your menu bar

## Description

```text
FocusBar is a focus timer that lives in your Mac's menu bar. Say what you are working on, start a focus, and watch the time count down at the top of your screen. When it ends, FocusBar tells you; if you keep going, it keeps counting.

• A timer in the menu bar — the time left shows in the menu bar, and one click opens FocusBar to start, pause or end a session. Past zero it counts on as overtime, marked with a plus sign.
• Rhythms to choose from — Deep Work (50-minute focus), Classic (25) and Sprint (15), each with its short and long breaks, or your own numbers.
• A calm end to each focus — a notification, an optional sound, and a one-line note about what you got done. Recent task names come back as suggestions.
• Today's worklog — your focus time, sessions, overtime and notes for the day, copied as Markdown for a stand-up, a pull request or a journal.
• Sessions that survive a restart — quit FocusBar or restart your Mac, and the session in progress picks up where it was.
• Two global shortcuts — Control-Option-Command-P starts, pauses and resumes a session from any app; Control-Option-Command-F twice finishes it.
• At home on your Mac — open at login, an optional Dock icon, a choice of what the menu bar shows, and one button to reset everything FocusBar has stored.
• A short welcome — on first launch, where FocusBar lives and the few choices most people make on day one.

FocusBar makes no network connection and collects no data. Everything it records stays on your Mac.
```

## Keywords

focus,timer,pomodoro,work,break,worklog,menu bar,deep work,concentration,shortcut,session

## Category

Primary: Productivity. Secondary: none.

## Privacy

App Privacy answer: **Data Not Collected** — FocusBar collects no data from this app. The privacy
policy, and the checks behind each of its claims, are at the privacy policy address below.

## Age rating

Every content question answered **None**, and **No** to unrestricted web access, gambling and
contests, user-generated content, messaging, and advertising: rated **4+**.

## Addresses

- Privacy policy: https://github.com/andrewruban/focusbar/blob/main/PRIVACY.md
- Support: https://github.com/andrewruban/focusbar/blob/main/SUPPORT.md

## Screenshots

At 2880 × 1800 pixels (a 16:10 size the Mac App Store accepts), from a Retina Mac, on a clean macOS
user account with the default wallpaper, after a few days of real sessions so Today is not empty:

1. The menu bar with a focus counting down, and the popover open on the Timer side.
2. The popover on the Today side, with the day's sessions and Copy as Markdown.
3. The note prompt after a focus ends.
4. The settings window: rhythm presets.
5. The settings window: the App section, with open at login, the Dock icon and the shortcuts.
6. The welcome on first launch.

## Feature traces

| Feature | Spec | Part report |
|---|---|---|
| A timer in the menu bar | `docs/features/menu-bar-mvp/spec.md` | `reports/part1/` |
| Rhythms to choose from | `docs/features/settings-presets/spec.md` | `reports/part3/` |
| A calm end to each focus | `docs/features/session-flow/spec.md` | `reports/part8/` |
| Today's worklog | `docs/features/today-worklog/spec.md` | `reports/part10/` |
| Sessions that survive a restart | `docs/features/session-persistence/spec.md` | `reports/part2/` |
| Two global shortcuts | `docs/features/global-hotkeys/spec.md` | `reports/part16/` |
| At home on your Mac | `docs/features/app-chrome-settings/spec.md` | `reports/part15/` |
| A short welcome | `docs/features/first-run-onboarding/spec.md` | `reports/part17/` |
