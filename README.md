<blockquote>
  <details>
    <summary>
      <code>あ ←→ A</code>
    </summary>
    <!--Head-->
    &emsp;&ensp;<sub><b>Pinnest</b> supports the following languages.</sub>
    <br />
    <!--Body-->
    <br />
    &emsp;&ensp;English
    <br />
    &emsp;&ensp;<a href="/Docs/简体中文.md">简体中文</a>
  </details>
</blockquote>

### <div><!--Empty Lines--><br /><br /></div>

# <p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="/Pinnest/Icon/Pinnest-iOS-Dark-1024x1024@1x.png?raw=true" /><img width="172" src="/Pinnest/Icon/Pinnest-iOS-Default-1024x1024@1x.png?raw=true" /></picture><br />Pinnest</p><br />

###### <p align="center">Keep image references in sight without leaving your workspace.</p>

### <div><!--Empty Lines--><br /><br /></div>

Pinnest is a native macOS menu bar app that keeps images floating above other windows. Use it for a design reference, a screenshot, or anything else you need to see while you work.

Create pins from the clipboard, image files, Finder's **Open With** menu, the macOS Share menu, or by dropping images onto the menu bar icon. Each pin has its own position, size, rotation, opacity, and Desktop behavior.

## What it can do

- **Stay out of the way.** Pinnest has no Dock window. A pin's controls appear when you hover over it and hide when you move away.
- **Place and resize precisely.** New pins open on the active display. Large images are scaled to its usable area; smaller images open at native size. Scroll over a pin to zoom toward the pointer, or enter an exact scale.
- **Adjust the image.** Rotate in either direction, set opacity from 10% to 100%, or reset size, rotation, and opacity. Use <kbd>⌘</kbd>+scroll to adjust opacity.
- **Work through a pin.** Piercing mode sends mouse input to the app underneath while leaving the pin's toolbar usable.
- **Choose its Desktop scope.** Pins normally appear in the same position on every virtual Desktop and over full-screen apps. Stubborn mode keeps a pin on its current Desktop instead.
- **Hide without losing your place.** Collapse a pin into a movable indicator. Hover to preview it and click to restore its previous geometry and settings.
- **Move images back out.** Copy a rotated pin to the clipboard, or drag it to another app as a PNG file.
- **Manage pins in groups.** Close pins on this Desktop, on other Desktops, or everywhere. Hold <kbd>⌥</kbd> in the menu to leave hidden pins open, or close all hidden pins separately.
- **Use it in English or Simplified Chinese.** Pinnest also includes Launch at Login and Sparkle update checks.

## Requirements

- macOS 15.7 or later
- Apple Silicon or Intel Mac supported by the deployment target

## Install

1. Download the latest ZIP from [GitHub Releases](https://github.com/deltaiota/Pinnest/releases/latest).
2. Extract `Pinnest.app` and move it to `/Applications`.
3. For the first launch, Control-click the app and choose **Open**. If macOS still blocks it, allow Pinnest in **System Settings → Privacy & Security**, then open it again.

> [!NOTE]
>
> Releases are signed with a free Apple Development certificate and authenticated for updates with Sparkle EdDSA, but they are not notarized. macOS may therefore require the manual first-launch approval above.

## Build from source

Open `Pinnest.xcodeproj` in Xcode, or use:

```sh
xcodebuild build -project Pinnest.xcodeproj -scheme Pinnest \
  -destination 'platform=macOS,arch=arm64' \
  -skipPackagePluginValidation

xcodebuild test -project Pinnest.xcodeproj -scheme Pinnest \
  -destination 'platform=macOS,arch=arm64' \
  -only-testing:PinnestTests \
  -skipPackagePluginValidation -quiet
```

## Project layout

Pinnest uses SwiftUI for menu and view content and AppKit for its non-activating floating panels, mouse-event handling, drag sessions, window shadows, and Spaces integration.

- `Pinnest/Pins/`: pin state, geometry, panels, toolbars, and hidden-pin behavior
- `Pinnest/Services/`: clipboard access, pointer monitoring, and promised image files
- `Pinnest/Support/`: geometry calculations and full-resolution image rotation
- `Pinnest/Views/`: SwiftUI views and AppKit interaction bridges
- `PinWithPinnest/`: the macOS Share extension
- `Configuration/`: app metadata, sandbox settings, and Sparkle configuration
- `PinnestTests/`: geometry, clipboard, window, toolbar, updater, and localization tests
- `.github/workflows/`: signed release packaging and Sparkle appcast generation
- `ReleaseNotes/`: notes embedded in GitHub Releases and the Sparkle appcast
