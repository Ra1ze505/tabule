# Developing Tabule

Use macOS with Swift 6 and the macOS SDK from Xcode or Command Line Tools. The first build downloads Sparkle. [Package.swift](../Package.swift) pins its version and SHA-256 checksum.

```sh
git clone https://github.com/Ra1ze505/tabule.git
cd tabule
./scripts/test.sh
./scripts/build.sh
open dist/Tabule.app
```

The build produces a universal app and `dist/Tabule.zip` for Apple silicon and Intel. To create and verify `dist/Tabule.dmg`, run `./scripts/build-dmg.sh` with Python 3.11 or later. Local builds omit the public update feed by default. See [Releasing Tabule](RELEASING.md) for signing, packaging and publishing.

## How the switcher works

- [TabuleCore](../Sources/TabuleCore) handles keyboard input, focus history and layout. Each window has its own ID, so windows with identical titles stay separate. Shortcuts use physical key codes across keyboard layouts.
- [KeyboardTap](../Sources/Tabule/KeyboardTap.swift) uses the macOS key repeat settings. Holding Tab or Shift stops at the last or first window. Pressing the key again wraps around.
- [Spaces](../Sources/Tabule/Spaces.swift) dynamically loads undocumented macOS functions to discover windows on other desktops. If those functions change or disappear, Tabule falls back to windows it can find through public APIs.
- [Previews](../Sources/Tabule/Previews.swift) caches up to 64 images in memory. When a preview is unavailable, the switcher shows the last image or the app icon. Window titles and previews stay on the Mac.

## Test on a Mac

`./scripts/test.sh` runs the Swift tests for keyboard input, key repeat, window ordering and layout, plus the Python tests for release metadata.

`./scripts/smoke.sh --fullscreen` opens temporary windows and checks preview colors, focus, full-screen Spaces, minimizing, restoring, hiding, closing and quitting. Omit `--fullscreen` to skip switching desktops. Testing the app’s own previews requires macOS 14.4 or later. The terminal needs Accessibility permission to control the test app.

`.build/debug/Tabule --probe` prints window counts and timings without titles. An app launched from Finder may have different permissions from a command run in Terminal.

To test a running copy of Tabule with permissions granted, use the commands below. Leave the keyboard idle for a few seconds. The test opens temporary windows and sends system-wide ⌘ Tab, Shift, → and Esc keystrokes.

```sh
swiftc scripts/Fixture.swift -o .build/TabuleFixture
swift scripts/LiveTest.swift
```

## Refresh the README screenshots

The debug renderer draws the switcher and setup window offscreen using sample data. It does not capture the desktop or read open windows.

```sh
swift build
swift scripts/Icon.swift .build/Tabule.iconset
.build/debug/Tabule --render
cp .build/Tabule-preview.png docs/preview.png
cp .build/Tabule-setup.png docs/setup.png
```

## Credits

Tabule is an independent project inspired by [AltTab](https://alt-tab.app/) and released under the [MIT license](../LICENSE). The app includes the licenses for Sparkle and its dependencies in `Contents/Resources/Sparkle-LICENSE.txt`.
