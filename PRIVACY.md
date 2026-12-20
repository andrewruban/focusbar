# FocusBar privacy policy

Last updated: 2026-12-20. This policy covers FocusBar, the macOS menu-bar focus timer built from this
repository, in every build its Maintainer distributes: the disk image on the repository's releases
page, and the Mac App Store if it is listed there.

## In short

- FocusBar makes no network connection.
- FocusBar collects no data: no analytics, no crash reports, no usage statistics.
- FocusBar writes no log, to the console or to macOS's log.
- Everything FocusBar records stays on your Mac, in FocusBar's own sandboxed container.
- FocusBar receives no key typed in another app; it registers only its own two shortcuts.
- FocusBar is built only from code in its public repository, with no third-party package.

Nothing is sent to the Maintainer or to anyone else, so there is nothing to share, sell or delete on
a server.

## What FocusBar keeps, and where

On your Mac, inside FocusBar's sandboxed container (`~/Library/Containers/com.focusbar.app`):

- your completed focus sessions, the notes you write after them, and your recent tasks;
- the session in progress, so a restart can pick it up;
- your settings: the rhythm's durations, notification and sound preferences, whether overtime counts
  as focus, the Dock icon and menu-bar title, whether the global shortcuts are on, and whether you
  have seen the welcome.

**Reset local data…** in FocusBar's settings window removes all of it, and turns **Open at login**
off. It leaves what macOS remembers for any app on its own, such as where you dragged the menu-bar
item. Moving FocusBar to the Trash leaves the container behind, as macOS does for every sandboxed
app; delete that folder to remove it as well.

## What leaves FocusBar

Only what you ask for, and only on your Mac:

- **Copy as Markdown** in the Today view puts that day's worklog on the pasteboard, where any app
  you paste into can read it.
- The notification at the end of a session is shown by macOS's Notification Center, if you allowed
  FocusBar to send notifications.
- **Open at login** asks macOS to open FocusBar when you log in; macOS keeps that setting.

FocusBar asks for no permission beyond notifications: not Accessibility, not Input Monitoring, not
Full Disk Access.

## How each claim is checked

These claims are not promises made once: each is checked by the repository's gate, which runs on
every pull request and before every release, and a change that breaks one fails the gate.

| Claim | Check |
|---|---|
| No network connection | `ShippedCodePrivacyTests` fails if the code that ships — the app and the packages it is built from, not their tests — names an API that opens a network connection. `scripts/release/check-release.sh` fails a build whose entitlements differ from the one FocusBar declares, the App Sandbox, so no network permission can reach a release. |
| No data collected | `ShippedCodePrivacyTests` fails on an analytics or crash-reporting API. |
| No log | `ShippedCodePrivacyTests` fails on a call that writes to the console or to macOS's log, at any level. |
| Stays on your Mac | `scripts/release/check-release.sh` fails a build that is not sandboxed or has any entitlement besides the App Sandbox. |
| No keys from other apps | `KeyPrivacyTests` fails if the app installs a key-event monitor or an event tap, which would see keys typed in other apps. |
| No third-party package | `ShippedCodePrivacyTests` fails if `project.yml` or a package manifest fetches a package from outside the repository. |

The checks read the source; the release check reads the signed app. Neither can see an API it does
not list, which is why the sandbox, with no network permission, stays on as the backstop.

## If this changes

A FocusBar that needed the network would have to change this policy, the App Store listing's privacy
answer and the checks above in the same change, and this page would say what is sent, to whom and
why, before any build that does it is released.

## Questions

Open an issue in the public repository: <https://github.com/andrewruban/focusbar/issues>.
