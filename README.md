# MacNic

An all-in-one macOS menu bar utility. Every feature can be turned on or off separately (Overview page, or the switch in each page's toolbar). A feature that's off doesn't run at all.

| Feature | What it does | Similar to |
|---|---|---|
| System Monitor | CPU, GPU, memory, network, disk and battery stats in the menu bar, with a panel per stat showing which processes use the most (and Quit / Force Quit buttons) | Stats |
| Screenshots | Capture an area, window or the full screen. Every capture goes to the clipboard; an editor (arrow, box, highlight, pen, text, pixelate) can open after each one. Also copies text from the screen and picks colors | Shottr, TextSniper |
| Clipboard | Searchable clipboard history (text, images, files) with a global shortcut and pinning | Maccy / Paste |
| Mouse & Trackpad | Reverse scrolling for the mouse only, fixed scroll distance, turn off pointer acceleration, trackpad pointer and scrolling speed | LinearMouse |
| Displays | Resolution and refresh rate, brightness (built-in screen, DDC for external monitors, software dimming as a fallback), dark mode switch | BetterDisplay |
| Hidden Icons (off by default) | Hide menu bar icons behind an arrow, with auto-hide, show on hover and an optional shortcut | Bartender |
| Now Playing (off by default) | Shows the current song from Spotify or Apple Music around the notch, with playback controls on hover | NotchNook |
| Workspaces (off by default) | Opens a set of apps and puts their windows in place, with a saved layout for each monitor setup | Moom, Stay |
| Quick Tools (off by default) | Keep awake for a set time, mute every microphone, hide desktop icons | Amphetamine, One Switch |

MacNic lives in the menu bar. The clipboard has its own icon there, which can be turned off in Settings. Its Dock icon appears only while one of its windows is open. When macOS starts it at login, it goes straight to the menu bar without opening a window.

## Resource usage

Measured on 2026-12-13 on a MacBook Pro (M1 Pro, 10 cores, macOS 26.7), Debug build, with System Monitor, Screenshots, Clipboard and Displays enabled and the default menu bar layout (separate CPU, memory and battery items, updating every 2 s).

| State | CPU (average) | Memory (physical footprint) |
|---|---|---|
| **Window closed** (normal everyday use) | **~0.9%** | **44 MB** |
| Window open on the System Monitor page | ~6–15% | 54–77 MB |
| Right after launch (first ~30 s) | short spikes up to ~19% | ~35–55 MB |

How these were measured:

- CPU: `top -l 2 -s 10 -pid <pid> -stats cpu` (10-second average). `ps` shows brief per-refresh spikes of up to ~10%; they last a fraction of a second.
- Memory: `footprint <pid>` → `phys_footprint` (the same figure as Activity Monitor's "Memory" column).
- Profiling (`sample <pid> 10`): with the window closed the main thread is idle about 99% of the time. Redrawing the menu bar costs under 1%.

For comparison, Stats typically uses 50 MB or more.

### What costs what

- **Menu bar stats:** each item is drawn as a small image. An item is redrawn only when the value it displays changes, so items such as battery and disk rarely redraw. Graph styles redraw on every update.
- **Update interval** (System Monitor → Appearance → Update every): 1 s uses the most, 5 s the least.
- **Main window open:** the live charts, preview and tiles redraw on every update. This is the main extra cost, and it stops when the window is closed.
- **Process lists** (CPU and Memory panels): sampled every 2 s, and only while a panel is open.
- **Clipboard:** checks the clipboard's change counter every 0.5 s, which is very cheap. It reads the contents only when they change.
- **Mouse:** the scroll event tap handles scroll events only. A 3-second check reapplies settings when a mouse or trackpad is connected.
- **Displays:** reacts only to display changes. DDC brightness writes go through a background queue that keeps only the latest slider value.
- **Screenshots and shortcuts:** use no CPU until a shortcut is pressed.

### Re-measuring

```sh
# Start without the window (menu bar only)
pkill -x MacNic; open ~/Applications/MacNic.app --args --background

# After ~30 s of warm-up
PID=$(pgrep -x MacNic)
top -l 2 -s 10 -pid $PID -stats cpu,mem,power | tail -1
footprint $PID | grep phys_footprint
```

## Building and installing

Requirements: Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`), and an Apple Development certificate (a free Apple ID works).

```sh
./scripts/install.sh
```

This regenerates the Xcode project from `project.yml`, builds it, installs it to `~/Applications/MacNic.app` and relaunches the app. After adding or removing source files, run `xcodegen generate` (the script does this for you).

Signing uses the Apple Development certificate (team `D3B7G7RUCJ`, set in `project.yml`). A stable signature means macOS keeps the permissions below across rebuilds.

## Permissions

| Permission | Needed for |
|---|---|
| Screen & System Audio Recording | Screenshots |
| Accessibility | Mouse scroll settings, pasting from clipboard history, placing windows in Workspaces |

If a permission looks granted but MacNic says it isn't (usually after a signing change), reset it and grant it again:

```sh
tccutil reset Accessibility com.macpilot.app
tccutil reset ScreenCapture com.macpilot.app
```

## Resetting settings

Every reset asks for confirmation first; Cancel is the default button.

- **One feature:** the **Reset … to Defaults…** button at the bottom of each feature page.
  - System Monitor: menu bar layout, styles, labels, update interval
  - Screenshots: shortcuts (⇧⌘2 / ⇧⌘1), editor, save and sound options
  - Clipboard: shortcut, history size, auto-paste (history is kept)
  - Mouse & Trackpad: scrolling and pointer, back to normal macOS behavior
  - Displays: default resolution for each display, software dimming removed
- **Everything:** Settings → Reset → **Reset All Settings…**. Resets all of the above, puts every feature switch back to its default and turns off launch at login. Clipboard history is kept.

## Uninstalling

Settings → Uninstall → **Uninstall…**. A confirmation dialog lists what will happen; Cancel is the default button. Uninstalling:

1. Turns off every feature (puts mouse acceleration and display dimming back)
2. Removes the login item
3. Resets MacNic's Screen Recording and Accessibility permissions
4. Deletes its settings and clipboard history (`~/Library/Preferences/com.macpilot.app.plist`, `~/Library/Application Support/MacNic`, caches). Tick **Keep my settings and clipboard history** to skip this step
5. Moves `MacNic.app` to the Trash, confirms that it's done, and quits

## Default shortcuts

All of these can be changed (Screenshots page, Clipboard page).

| Action | Default |
|---|---|
| Capture area | ⇧⌘2 |
| Capture full screen | ⇧⌘1 |
| Capture window | none |
| Clipboard history | ⌥⌘V |

macOS's own screenshot shortcuts (⇧⌘3, ⇧⌘4, ⇧⌘5) must be turned off in System Settings → Keyboard → Keyboard Shortcuts → Screenshots before MacNic can use them.

## Project layout

```
Sources/
  App/        App entry point, menu bar items (StatusBarController), Dock and window handling, sidebar
  Core/       Feature switches, AppModel, global shortcuts (HotKey, Shortcuts)
  Features/   One folder per feature (SystemMonitor, ScreenshotStudio, Clipboard, MouseTrackpad, DisplayManager, Overview, Settings)
  Shared/     Design system, shortcut recorder, shared views
scripts/
  install.sh  Build, install to ~/Applications and relaunch
```

## Battery and charge limit

The Battery page shows charge, status, time left, charger wattage, power draw, health (maximum capacity, cycle count, temperature) and a Low Power Mode switch. Changing Low Power Mode asks for an administrator password each time.

**Charge limit:** on macOS 26 the charge limit is a built-in macOS setting (System Settings → Battery → Charging), stored by Apple's `PowerUIAgent` as a `manualChargeLimit` policy in `/Library/Preferences/com.apple.powerd.charging.plist`. MacNic reads it and shows it ("Holding at 80%"), and its button opens System Settings to change it. Apple doesn't let other apps change this setting.

MacNic intentionally has **no root helper** for charging. The controller keys that third-party tools such as AlDente write (`CHTE`, `CH0B`, `CH0C`) don't exist on this Mac's firmware (tested 2026-12-13, M1 Pro, macOS 26.7.3), and the built-in macOS limit handles sleep and updates correctly.

## Known limitations

- External monitor brightness over DDC didn't respond on the tested Dell U2518D, so MacNic fell back to software dimming. Check that DDC/CI is on in the monitor's own menu. A dock or hub between the Mac and the monitor can also block DDC.
- HiDPI modes for non-Retina displays, smooth scrolling and a custom capture overlay aren't built yet.
- Per-process network usage isn't shown yet.
