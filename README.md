# Dynamic Caps

Make your Mac's Caps Lock light mean anything you want.

Dynamic Caps sits in the menu bar. You make rules: **when** something happens, the light **does** something. It only touches the light, so it never turns Caps Lock on.

**When:** Claude is coding or open, an app is in front or open, the mic or camera is in use, the battery is low, the Mac is plugged in, working hard or offline, a time of day, or a signal from any script.

**Light:** solid, pulse, blink, Morse code, or a rhythm you tap yourself. Speed and brightness are adjustable.

If several rules are active, the one highest in the list wins. Drag to reorder.

## Build and run

Needs macOS 15 or later and Xcode.

```bash
./scripts/build-app.sh
open "dist/Dynamic Caps.app"
```

To keep it, drag `dist/Dynamic Caps.app` into Applications. If the menu bar icon is hidden, open the app again to show its panel.

Run the tests with `swift test`.

## Signals

Anything that can run a command or open a link can drive the light. Make a "Signal from a script" rule, then use its name:

```bash
scripts/dcaps on busy          # light on
scripts/dcaps on busy 30       # for 30 seconds
scripts/dcaps off busy
scripts/dcaps flash 3
scripts/dcaps run busy make    # on while it runs, then 2 blinks if it worked, 6 if not
```

The same thing as links, for Shortcuts and other apps: `dynamiccaps://on/busy?for=30`, `dynamiccaps://off/busy`, `dynamiccaps://flash?times=3`.

A signal left on switches itself off after 24 hours. `dcaps` is also inside the app, at `Contents/Resources/dcaps`.

## Claude

"Claude is coding" is on from your prompt until the answer is finished, for Claude Code in a terminal, an editor or the desktop app. Ordinary Claude chats don't count. "Claude is open" covers the desktop app and the `claude` command.

It works by reading the end of recent session files in `~/.claude/projects`, only on your Mac. Nothing from them is kept, and your Claude settings are not touched. If Claude is closed in the middle of a task, the light can stay on for up to 10 minutes. It also stays on while Claude waits for you to approve something.

## Permissions

None. The app asks macOS whether the mic or camera is running, and never opens either. It makes no network requests; "offline" comes from macOS. "Open at login" is off until you turn it on.

## Good to know

- Apple has no public way to control this light without the Input Monitoring permission, so the app uses undocumented system calls. A macOS update could break them; the app then says so.
- The light can only be on or off. Fades are made of flashes too quick to see.
- While Caps Lock is on, the light shows that as normal. You can change this in settings.
- Rules are saved in `~/Library/Application Support/Dynamic Caps/config.json`.

Idea inspired by [Caps Pulse](https://github.com/ilyamiskov/caps-pulse). No code is shared with it.
