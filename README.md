<p align="center">
  <img src="docs/icon.png" width="96" alt="Nivo Color Grid icon">
</p>
<h1 align="center">Nivo</h1>
<p align="center">A full-screen app launcher for macOS, built with SwiftUI and AppKit.</p>
<p align="center"><a href="#install">Install</a> · <a href="#controls">Controls</a> · <a href="#four-finger-pinch">Four-finger pinch</a> · <a href="#development">Development</a></p>

## Why I built Nivo

I loved opening Launchpad on my Mac. I’d pinch my thumb and three fingers together, swipe through the pages, and click the app I wanted.

When Apple replaced Launchpad with [Apps in Spotlight](https://support.apple.com/guide/mac-help/mh35840/26/mac/26) in macOS Tahoe 26, I missed that familiar full-screen grid. So I built **Nivo** to bring it back on my own Mac.

I know I wasn’t the only one who loved Launchpad. If you miss it too, I hope Nivo helps.

![Nivo showing the app grid with search and page controls](docs/preview.png)

## Install

Use a Mac running **macOS 26 or later** with Xcode and Swift 6.2 or later. Nivo was tested on Apple silicon. To build and open your own copy, run these commands in Terminal.

```sh
git clone https://github.com/panvenaidu/Nivo.git
cd Nivo
./build.sh --install --open
```

The script installs a locally signed app in `~/Applications/Nivo.app`. Quit an existing copy before updating it. Nivo has no third-party package dependencies and runs without an account or network service.

## Controls

Press **Option–Space** or click the menu bar grid to show or hide Nivo. To use the trackpad gesture, [enable four-finger pinch](#four-finger-pinch) in Settings.

Right-click the menu bar grid for Settings, About or Quit. To start automatically, turn on **Settings → General → Open at login**. Leave the app in a stable location before enabling this option.

| Action | How |
|---|---|
| Open an app | Click it, or start typing a name and press Return. Tab or the arrows change the selection. |
| Switch pages | Swipe horizontally, scroll, click a dot or press Option and an arrow key. |
| Make a folder | Drag one icon over the center of another. Type a name and press Return. |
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

## Four-finger pinch

Enable **Settings → General → Four-finger pinch**. Pinch your thumb and three fingers together to open Nivo, then spread them to close it. If macOS also responds, turn off the competing Apps gesture under **System Settings → Trackpad**.

This experimental option is off by default. It uses the private MultitouchSupport interface, which may change with a macOS update. Gesture recognition runs locally and discards the touch frames. The keyboard shortcut and hot corners work independently.

Nivo releases the trackpad at sleep and reconnects after wake. It retries if the trackpad takes longer to become available. Turning pinch off cancels any retries.

## Local data and options

The app writes its layout, hidden list, settings, new-app markers and launch counts to `~/Library/Application Support/Nivo/Library.json`. No search text or badge contents are saved. Quit before backing up or replacing the file. The catalog reads the standard system, shared and personal Applications directories, selected system utilities and Finder. It identifies apps by bundle identifier, falling back to their path. Multiple copies with the same identifier share a single entry.

- Clock and Calendar have live artwork. Other icons come from macOS. Glass and Tinted are Nivo treatments. An unavailable or dynamic wallpaper falls back to Aurora. The Dock follows the Mac's auto-hide preference.
- Dock badges are off by default. They use Accessibility to read status labels that Dock items expose. They can miss apps that supply their own artwork instead of a status label. Only enable them if you want to grant that access.
- If another program uses Option–Space, right-click the grid in the menu bar and change the shortcut. Open at login is optional. Nivo makes no changes to your system shortcuts or Dock preferences.

## Development

[Nivo](Sources/Nivo) contains the launcher, settings and macOS integrations. [NivoKit](Sources/NivoKit) contains layout, search and gesture logic. The [Color Grid icon](Icon/AppIcon.icon) uses two SVG layers compiled by Icon Composer's asset tools.

```sh
swift test                   # unit tests for layout, search and gestures
./build.sh                   # produces .build/Nivo.app
tools/verify.sh              # run separately while Nivo is closed
```

The UI checks need an unlocked Mac desktop. They use an isolated layout, a separate test bundle identifier to protect the login item, and a temporary local launch target. The verification script saves window snapshots in `shots/`. These may contain names of installed apps and are excluded from Git.

## Implementation notes

The feature reference was the [public Starbow demo](https://starbow.app/) and [FAQ](https://starbow.app/FAQ). This independent app contains original code, branding and icon layers. It does not load or require the reference app. Platform icon images come from the user's installed apps.

The optional gesture adapter uses private framework conventions described in [MultitouchSupport declarations](https://github.com/lauschue/Remotastic/blob/main/MultitouchSupport.h) and [Glisse's layout notes](https://github.com/crimsondhakx/glisse). The adapter is isolated in Trackpad.swift. Gesture classification lives in NivoKit/Pinch.swift. PinchRecovery.swift handles reconnection. The tests cover synthetic gesture samples, delayed device availability, overlapping wake events, dropped connections and cancellation. Physical trackpad behavior, accessibility badge coverage and login startup should be checked on the intended Mac if enabled.
