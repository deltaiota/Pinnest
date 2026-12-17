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

## What It Can Do

- **Stay out of the way.** Pause over a pin to reveal its toolbar. Only one toolbar appears at a time, even when images overlap.
- **Adjust scale and opacity.** Hover over either icon to see its value. Drag vertically to adjust it, or click to type a percentage directly in the toolbar. Return applies it and Esc cancels.
- **See active options.** Open More (•••) to toggle Frame, Piercing, or Stubborn. Enabled options appear beside the dots.
- **Place and resize precisely.** Scroll to zoom toward the pointer, enter an exact scale, or drag an edge or the inside of a corner. Hold <kbd>⌥</kbd> to resize from the center.
- **Adjust the image.** Drag the outer rim of a corner to turn the pin in 90° steps as you drag. You can also click the rotate button (hold <kbd>⇧</kbd> to reverse). Use <kbd>⌘</kbd>+scroll to adjust opacity from 10% to 100%. Reset restores native size, rotation, and opacity.
- **Crop without losing the original.** Choose Crop, then drag an edge to trim the selection or drag inside to reposition the image. Adjust zoom with the slider and turn the dial through as many revolutions as needed, or type a percentage and angle. Press Return to apply or Esc to cancel. Reopen Crop to recover areas outside the selection while the pin is open.
  - Hold <kbd>⇧</kbd> while resizing to keep the current aspect ratio, <kbd>⌥</kbd> to resize from the center, or both. Hold <kbd>⇧</kbd> to move along one axis or snap the rotation handle and dial to 15° increments.
- **Preview transparent images.** Toggle the frame for a solid backing and a rounded border. The frame rotates with the image and stays out of copies and exported files.
- **Work through a pin.** Piercing mode sends mouse input to the app underneath. Pause anywhere on the image to reveal the toolbar, or hover near its visible top edge for faster access.
- **Choose its Desktop scope.** Pins normally appear in the same position on every virtual Desktop and over full-screen apps. Stubborn mode keeps a pin on its current Desktop instead.
- **Hide without losing your place.** Collapse a pin into a movable indicator. Hover to preview it and click to restore its previous geometry and settings.
- **Mirror a pin.** Click the mirror button to flip horizontally, or hold <kbd>⇧</kbd> and click to flip vertically. Reset keeps the flip, and reopening Crop still gives you the full image.
- **Move images back out.** Copy the transformed image to the clipboard or drag it to another app as a PNG file.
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

## Build from Source

Open `Pinnest.xcodeproj` in Xcode 27 or later, or use:

```sh
xcodebuild build -project Pinnest.xcodeproj -scheme Pinnest \
  -destination 'platform=macOS,arch=arm64' \
  -skipPackagePluginValidation

xcodebuild test -project Pinnest.xcodeproj -scheme Pinnest \
  -destination 'platform=macOS,arch=arm64' \
  -only-testing:PinnestTests \
  -skipPackagePluginValidation -quiet
```

## Project Layout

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
