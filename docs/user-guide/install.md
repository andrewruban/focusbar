# Installing FocusBar

FocusBar comes as a disk image, `FocusBar-<version>.dmg`, on the releases page of its public
repository: <https://github.com/andrewruban/focusbar/releases>. It needs macOS 14 or later, on an
Apple silicon or Intel Mac. It is signed with the Maintainer's Developer ID and notarized by Apple,
so macOS opens it like any app from an identified developer.

> **Not yet seen on a clean install.** What follows is what the release is built and checked to do.
> What macOS shows on a Mac that has never run FocusBar — the first-open dialog, the question about
> existing data, and what happens after you refuse it — is checked on a clean macOS user account
> before the first release, and this page is corrected if any of it differs.

## Installing from the disk image

1. Download `FocusBar-<version>.dmg` from the releases page. If you want to check the download, the
   same page has `FocusBar-<version>.dmg.sha256`; in Terminal, in the folder holding both,
   `shasum -a 256 -c FocusBar-<version>.dmg.sha256` prints `OK`.
2. Open the disk image. A window shows FocusBar, an Applications folder beside it, and a short
   read-me.
3. Drag FocusBar onto the Applications folder.
4. Eject the disk image (drag it to the Trash, or press ⌘E with it selected in Finder).
5. Open FocusBar from Applications, Launchpad or Spotlight.

To update, do the same with the newer disk image and replace the copy in Applications when Finder
asks. FocusBar never updates itself and never checks for updates: it makes no network connection
(see the [privacy policy](../../PRIVACY.md)).

## The first open

macOS says that FocusBar was downloaded from the internet and asks whether to open it. Choose
**Open**. It asks this once per copy.

FocusBar then shows its welcome: where it lives in the menu bar, a rhythm to start with, and a few
choices — see [The welcome on first launch](first-launch.md). After that, FocusBar is the item in the
menu bar; it has no window of its own until you open one.

If macOS instead says that it cannot check FocusBar for malicious software, or that FocusBar is
damaged, the copy is not a signed release — a test build, which is never published, or a download
that was changed on the way. Delete it and download the disk image from the releases page again.

## Open at login needs FocusBar in Applications

Turn on **Open at login** — in the welcome or in FocusBar's settings — only after FocusBar is in
Applications and opened from there.

FocusBar does not stop you from turning it on elsewhere. Opened from the disk image, macOS would open
FocusBar at login from a disk image that is no longer there; opened from the Downloads folder, macOS
may run it from a temporary copy it makes for apps downloaded from the internet. Either way FocusBar
would not open at your next login.

If you turned it on from the disk image or from Downloads:

1. Quit FocusBar: **Quit FocusBar** at the bottom of its menu-bar popover.
2. Drag FocusBar into Applications, and open it from there.
3. In FocusBar's settings, turn **Open at login** off and on again, so that macOS records the copy in
   Applications.
4. If **System Settings › General › Login Items & Extensions** still lists an older FocusBar entry,
   remove it there.

## macOS asks about existing data

If you used FocusBar before this release — a test build, a build you made yourself, or an earlier
release — your history and settings are in FocusBar's container on your Mac. A release keeps
FocusBar's bundle identifier, `com.focusbar.app`, so it uses the same container and finds them.

Because the release is signed by a different developer identity than the build that wrote the data,
macOS may ask, once, whether to let FocusBar access that data. It is FocusBar's own data. Choose
**Allow**.

If you refuse, FocusBar cannot open its stored data. It runs anyway, says so — "Your history
couldn't be opened and hasn't been discarded." — and saves nothing in that session; your stored
history and settings are left exactly as they were. Quit FocusBar and open it again to be asked
again. Whether macOS asks again after a refusal, or keeps the refusal until you change it in System
Settings, is one of the things checked on a clean account before the first release.

A build made in Xcode with signing turned off never ran in the sandbox, so its data is somewhere
else; a release does not find it.
