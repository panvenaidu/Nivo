<p align="center">
  <img src="docs/icon.png" width="96" alt="Nivo Color Grid icon">
</p>
<h1 align="center">Nivo</h1>
<p align="center">A full-screen app launcher for macOS, built with SwiftUI and AppKit.</p>
<p align="center">
  <a href="https://github.com/panvenaidu/Nivo/releases/latest/download/Nivo.dmg"><img src="docs/download.svg" width="240" height="52" alt="Download Nivo for Mac (.dmg)"></a>
</p>
<p align="center">Nivo 1.1.3 · macOS 26 or later · Apple silicon and Intel · <a href="https://github.com/panvenaidu/Nivo/releases/latest">Release notes</a></p>
<p align="center"><a href="#install">Install</a> · <a href="#controls">Controls</a> · <a href="#four-finger-pinch">Four-finger pinch</a> · <a href="#development">Development</a></p>

## Why I built Nivo

I loved opening Launchpad on my Mac. I’d pinch my thumb and three fingers together, swipe through the pages, and click the app I wanted.

When Apple replaced Launchpad with [Apps in Spotlight](https://support.apple.com/guide/mac-help/mh35840/26/mac/26) in macOS Tahoe 26, I missed that familiar full-screen grid. So I built **Nivo** to bring it back on my own Mac.

I know I wasn’t the only one who loved Launchpad. If you miss it too, I hope Nivo helps.

![Nivo showing the app grid with search and page controls](docs/preview.png)

## What’s new in 1.1.3

- **Quicker pinches.** Pinch to open, spread to close, then pinch again without lifting your fingers or waiting for the animation to finish.
- **Smoother swipes.** Pages follow your fingers until you lift. Swipe back toward where you started to cancel a page change.
- **Automatic folder names.** Drag one app onto another and Nivo suggests a name such as **Games** or **Productivity**. Press Return to keep it or type your own. Existing folder names stay intact.

## Install

1. [Download Nivo.dmg](https://github.com/panvenaidu/Nivo/releases/latest/download/Nivo.dmg) and double-click it in Finder.
2. If you’re updating, quit Nivo from its menu bar icon. Drag **Nivo** onto **Applications** and choose **Replace** if prompted.
3. Eject the Nivo disk image, then open **Nivo** from **Applications**.

**First launch** — Nivo uses Hardened Runtime and a local signature. Apple hasn't verified the developer or notarized this download. If macOS can't verify Nivo, check that you downloaded it from the [official release](https://github.com/panvenaidu/Nivo/releases/latest). Only if you trust that copy, go to **System Settings → Privacy & Security**, find Nivo under **Security**, and click **Open Anyway**. Stop if macOS reports malware or damage. [Apple explains these warnings](https://support.apple.com/en-us/102445).

See [Security](SECURITY.md) to check a download or report a concern privately.

Press **Option–Space** to try it, or [turn on the four-finger pinch](#four-finger-pinch). Nivo works offline without an account.

## Controls

Press **Option–Space** or click the menu bar grid to show or hide Nivo. To use the trackpad gesture, [enable four-finger pinch](#four-finger-pinch) in Settings.

Right-click the menu bar grid for Settings, About or Quit. To start automatically, turn on **Settings → General → Open at login**. Leave the app in a stable location before enabling this option.

| Action | How |
|---|---|
| Open an app | Click it, or start typing a name and press Return. Tab or the arrows change the selection. |
| Switch pages | Swipe left or right. Reverse before lifting to stay on the current page. You can also scroll, click a dot or press Option and an arrow key. |
| Make a folder | Drag one icon onto the center of another. Press Return to keep the suggested name, or type your own and press Return. |
| Edit a folder | Click its name to rename. Drop more icons into it. Swipe for more than nine apps. Drag out to remove. |
| Reorder icons | Drop beside an icon at the white insertion line. Drop on a page dot to move across pages. |
| Add a page | Right-click an icon and choose Move to Page → New Page. Empty pages disappear. |
| Arrange pages | Press Command–P and drag a preview, or use the small arrows underneath. |
| Undo / redo | Command–Z / Shift–Command–Z, up to 50 layout edits per run. Clear the search first. |
| Reveal or hide | Right-click an app. Bring hidden apps back from Settings → Library. Hiding never uninstalls anything. |
| Change the look | Press Command–comma. Appearance offers three grid sizes, icon treatments, backgrounds, dimming and Dock visibility. Changing the grid size repacks pages in order. |
| Refresh | Command–R. Nivo also checks at open and watches the two Applications directories for changes. |
| Return to desktop | Escape steps back, then closes. Click empty space or press Command–W to dismiss. Command–Q quits. |

The blue dot marks a newly discovered app. A white dot marks a running app. Search accepts initials, character sequences, and small typos. Successful launches from Nivo help rank results.

Nivo suggests names on your Mac using app categories and identifiers. Grouping Chess and Games suggests **Games**. Video, news and photography apps together suggest **Media**. If only one of two apps has a known category, Nivo suggests that category. Groups with no clear match start as **Folder**. Suggestions can update as you add or remove apps. Nivo keeps custom names and leaves folders from versions before 1.1.3 alone.

## Four-finger pinch

Enable **Settings → General → Four-finger pinch**. Pinch your thumb and three fingers together to open Nivo, then spread them to close it. You can reverse direction without lifting your fingers. If macOS also responds, turn off the competing Apps gesture under **System Settings → Trackpad**.

This experimental option is off by default. It uses the private MultitouchSupport interface, which may change with a macOS update. Gesture recognition runs locally and discards the touch frames. The keyboard shortcut and hot corners work independently.

Nivo releases the trackpad at sleep and reconnects after wake. It retries if the trackpad takes longer to become available. Turning pinch off cancels any retries.

## Local data and options

The app writes its layout, hidden list, settings, new-app markers and launch counts to `~/Library/Application Support/Nivo/Library.json`. No search text or badge contents are saved. Quit before backing up or replacing the file. The catalog reads the standard system, shared and personal Applications directories, selected system utilities and Finder. It identifies apps by bundle identifier, falling back to their path. Multiple copies with the same identifier share a single entry.

Nivo restricts the library folder and file to your macOS account. It also applies these permissions when you upgrade. If Nivo can't read the library safely, it leaves the original file alone. If the JSON can't be decoded, Nivo saves a private recovery copy before starting a fresh layout.

- Clock and Calendar have live artwork. Other icons come from macOS. Glass and Tinted are Nivo treatments. An unavailable or dynamic wallpaper falls back to Aurora. The Dock follows the Mac's auto-hide preference.
- Dock badges are off by default. They use Accessibility to read status labels that Dock items expose. They can miss apps that supply their own artwork instead of a status label. Only enable them if you want to grant that access.
- If another program uses Option–Space, right-click the grid in the menu bar and change the shortcut. Open at login is optional. Nivo makes no changes to your system shortcuts or Dock preferences.

## Development

[Nivo](Sources/Nivo) contains the launcher, settings and macOS integrations. [NivoKit](Sources/NivoKit) contains layout, search and gesture logic. The [Color Grid icon](Icon/AppIcon.icon) uses two SVG layers compiled by Icon Composer's asset tools.

### Build from source

Building from source requires macOS 26 or later, Xcode and Swift 6.2 or later. Nivo has no third-party Swift package dependencies.

```sh
git clone https://github.com/panvenaidu/Nivo.git
cd Nivo
./build.sh --install --open
```

The script installs a locally signed build in `~/Applications/Nivo.app`. Quit any running copy first. If you already installed the DMG, keep only one copy to avoid duplicate login items.

### Test and package

```sh
swift test                   # unit tests for storage, layout, search and gestures
./build.sh                   # produces .build/Nivo.app
tools/verify.sh              # check the production build and run isolated UI tests
```

The UI checks need an unlocked Mac desktop. Only the verification build contains the UI test harness. It uses an isolated layout, a separate bundle identifier to protect the login item, and a temporary launch target. The verification script saves window snapshots in `shots/`. These may contain names of installed apps and are excluded from Git.

Run `NIVO_TEST_REOPEN=1 tools/selftest.sh` to exercise quick open and close sequences. Run `NIVO_SWIPE_BENCHMARK=1 tools/selftest.sh` to time 16 scripted swipes on a Mac with at least three compact pages and Reduce Motion off. The benchmark reports display callback intervals and main thread work. Use the Animation Hitches instrument to check rendered motion separately.

### Package a universal DMG

Use Python 3.10 or later to install the packaging tools in a virtual environment. The [requirements file](tools/dmg/requirements.txt) pins each version and its hashes.

```sh
python3 -m venv .build/packaging
source .build/packaging/bin/activate
python3 -m pip install --only-binary=:all: --require-hashes -r tools/dmg/requirements.txt
tools/package-dmg.sh
```

The script signs the app and disk image locally, checks the mounted app, and prints the SHA-256 digest of `.build/dmg/Nivo.dmg`. Maintainers with an Apple Developer ID Application certificate can set `SIGN_IDENTITY` to that identity and `NOTARY_PROFILE` to an existing `notarytool` Keychain profile. This submits the signed image for notarization and staples the ticket.

## Implementation notes

The feature reference was the [public Starbow demo](https://starbow.app/) and [FAQ](https://starbow.app/FAQ). This independent app contains original code, branding and icon layers. It does not load or require the reference app. Platform icon images come from the user's installed apps.

The optional gesture adapter uses private framework conventions described in [MultitouchSupport declarations](https://github.com/lauschue/Remotastic/blob/main/MultitouchSupport.h) and [Glisse's layout notes](https://github.com/crimsondhakx/glisse). The adapter is isolated in Trackpad.swift. Gesture classification lives in NivoKit/Pinch.swift. PinchRecovery.swift handles reconnection. The tests cover synthetic gesture samples, delayed device availability, overlapping wake events, dropped connections and cancellation. Physical trackpad behavior, accessibility badge coverage and login startup should be checked on the intended Mac if enabled.
