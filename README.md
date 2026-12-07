# Halo

A notch app for macOS. Halo lives in your MacBook's notch: it shows small live updates while closed and expands into a panel of tools when you hover over it.

Built with SwiftUI and AppKit. No dependencies, no Xcode project — just Swift Package Manager.

## Features

### In the closed notch
| What | When |
|---|---|
| **Claude Code status** | Spinner + project name while Claude is working, yellow **Needs you** (with a glow and a ping) when it's waiting for permission, green **✓ Done** when it finishes |
| **Volume / brightness** | Icon and level bar when you change either |
| **Charging** | Green bolt and battery % when you plug in |
| **Timer** | Countdown while a timer runs, **Time's up** with a chime when it ends |

### In the open notch (hover to open)
- **Home**: clock, date, your next 3 calendar events, and a timer with one-tap presets (1m–1h), pause, +1 min.
- **Claude**: every Claude Code session with what it's doing ("Editing Views.swift"), elapsed time, or how long the last run took. Click one to bring its terminal to the front.
- **Tools**: a dev toolbox. Paste anything and it's detected and converted: format/minify JSON (keeps key order), Base64, URL encode/decode, JWT decode (with expiry), Unix timestamp ↔ date, SHA-256, UUID.
- **Clipboard**: your last 30 copies (text and images). Click to copy again, pin to keep. Skips password-manager copies; only pinned text is saved to disk.
- **Shelf**: drag files onto the notch to park them; drag them back out, click to open, or AirDrop them.
- **Mirror**: quick webcam preview.

The **…** menu in the open notch has Launch at Login and Quit. Halo has no Dock or menu bar icon.

## Build and install

Requires macOS 14+ and the Swift toolchain (Xcode Command Line Tools are enough).

```sh
./build.sh
```

This builds a release binary, wraps it in `Halo.app` (ad-hoc signed), installs it to `/Applications` and launches it. Run it again after any change.

To regenerate the icon: `swift scripts/make_icon.swift && iconutil -c icns AppIcon.iconset && rm -rf AppIcon.iconset`.

## Claude Code integration

Halo ships a tiny helper, `Halo.app/Contents/MacOS/halo-hook`, that Claude Code hooks call. It reads the hook's JSON from stdin, posts a distributed notification (`local.halo.claude`) that Halo listens for, and exits (~10 ms). It never blocks Claude.

Add these to `~/.claude/settings.json` (merge with any existing `hooks`):

```json
{
  "hooks": {
    "SessionStart":      [{ "hooks": [{ "type": "command", "command": "/Applications/Halo.app/Contents/MacOS/halo-hook", "async": true }] }],
    "SessionEnd":        [{ "hooks": [{ "type": "command", "command": "/Applications/Halo.app/Contents/MacOS/halo-hook", "async": true }] }],
    "UserPromptSubmit":  [{ "hooks": [{ "type": "command", "command": "/Applications/Halo.app/Contents/MacOS/halo-hook", "async": true }] }],
    "PreToolUse":        [{ "hooks": [{ "type": "command", "command": "/Applications/Halo.app/Contents/MacOS/halo-hook", "async": true }] }],
    "PostToolUse":       [{ "hooks": [{ "type": "command", "command": "/Applications/Halo.app/Contents/MacOS/halo-hook", "async": true }] }],
    "PermissionRequest": [{ "hooks": [{ "type": "command", "command": "/Applications/Halo.app/Contents/MacOS/halo-hook", "async": true }] }],
    "Notification":      [{ "hooks": [{ "type": "command", "command": "/Applications/Halo.app/Contents/MacOS/halo-hook", "async": true }] }],
    "Stop":              [{ "hooks": [{ "type": "command", "command": "/Applications/Halo.app/Contents/MacOS/halo-hook", "async": true }] }],
    "StopFailure":       [{ "hooks": [{ "type": "command", "command": "/Applications/Halo.app/Contents/MacOS/halo-hook", "async": true }] }]
  }
}
```

Claude Code sends no event when you interrupt with Esc, so a session left "working" is marked idle after 10 minutes without activity.

## Permissions

macOS asks the first time each is needed:
- **Calendar**: for upcoming events on Home.
- **Camera**: only when you open Mirror.

Because the app is ad-hoc signed, macOS may ask again after a rebuild.

## How it works

- A borderless, non-activating `NSPanel` sits above the menu bar, pinned to the notch (sized from `NSScreen.safeAreaInsets` and the auxiliary top areas; on screens without a notch it draws a fake one).
- Global and local mouse monitors decide when it opens and toggle `ignoresMouseEvents`, so clicks pass through to the menu bar everywhere outside the notch.
- The panel only becomes key on the Tools tab (so you can type); clicking outside or Esc closes it and hands the keyboard back.
- Volume uses CoreAudio property listeners; brightness polls the built-in display via the private DisplayServices framework and only reacts to quick changes, so auto-brightness doesn't trigger it.
- Battery uses IOKit power-source notifications, with a 1.5 s poll as a fallback.

## Project layout

```
Sources/Halo/
  App.swift        app entry, panel, hover/click/keyboard handling
  Model.swift      notch state, live-activity priority, sizes
  Views.swift      all SwiftUI views
  Claude.swift     Claude Code session tracking
  Toolbox.swift    dev toolbox conversions
  Features.swift   clipboard history, timer, camera mirror
  Monitors.swift   battery, volume, brightness, calendar, shelf
Sources/HaloHook/
  main.swift       hook helper Claude Code runs
build.sh           build, sign, install, launch
scripts/make_icon.swift
```
