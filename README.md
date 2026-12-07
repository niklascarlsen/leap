# Leap

Click anything on your Mac with the keyboard. Press a shortcut, labels appear on
everything you can click, and typing a label clicks it. Works in apps, browsers, the
menu bar, notifications and Mission Control.

It does what I have needed so far, so it may be missing something you need. Bugs and ideas
are welcome as [issues](https://github.com/niklascarlsen/leap/issues).

Needs macOS 27 or later.

## Install

```sh
brew install --cask niklascarlsen/tap/leap
```

Or download the zip from the [latest release](https://github.com/niklascarlsen/leap/releases/latest),
unzip it and move Leap to Applications.

When Leap starts the first time, macOS asks you to give it Accessibility access (System
Settings > Privacy & Security > Accessibility). Turn it on and Leap works right away. It
needs that access to see and click what is on screen. Nothing leaves your Mac.

## Use

Pressing a shortcut again closes it. The menu bar icon has the same commands.

### Leap

`⇧⌘Space`: labels appear on everything you can click in the app in front, in the
menu bar and on notifications. Type a label to click it.

- Shift on the last letter right-clicks, or closes a notification.
- Backspace takes back a letter, Escape closes the labels.

![Labels on everything clickable in a Finder window](docs/images/leap.png)

### Scroll

`⇧⌘J`: scroll the window in front without the mouse.

- `j` / `k` scroll down / up and `h` / `l` left / right while you hold them. Add Shift
  to go faster.
- `d` / `u` jump half a page down / up, `gg` / `G` to the top / bottom.
- In a window with several scrolling parts, `1`-`9` or Tab picks one.
- Escape stops.

![Scroll mode with three numbered areas, the third one selected](docs/images/scroll.png)

### Mission Control

Opening Mission Control shows labels on its windows, desktops and the Dock. Shift on the
last letter of a desktop's label closes that desktop.

![Mission Control with labels on its windows, desktops, the add button and the Dock](docs/images/mission-control.png)

## Settings

Open Settings from the menu bar icon. There you change both shortcuts, the keys labels
are made of, the size and colors of the labels, how they animate (or not at all), the
color of the scroll border, whether Leap opens at login, and whether labels appear in
Mission Control.

Any shortcut works: click one in Settings and press the keys. That includes a Hyper key
(⌃⌥⇧⌘ from Karabiner-Elements, Raycast or similar) or a single F13-F19 key.

## Build from source

Needs Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
swift test
scripts/build-app.sh --install
```

This builds Leap and installs it to `~/Applications`. It stops if Leap is also
installed in `/Applications`, since two copies would compete for the shortcuts; remove
that one first (`brew uninstall --cask leap` keeps your settings). The script signs
Leap with the project's Developer ID identity. Without it in your keychain it signs ad
hoc, and macOS asks for Accessibility access again after every build. A build from source
does not update itself.

## License

MIT
