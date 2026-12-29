# Cue

A small, local teleprompter for the Mac. It sits just under the camera notch, scrolls at a set speed or follows your voice, and stays out of screen shares.

Needs macOS 14 or later.

## Build and install

1. Unzip, open Terminal, and run:

   ```
   cd ~/Downloads/Cue
   bash build.sh
   ```

2. If Terminal says Swift isn't installed, run `xcode-select --install`, wait for it to finish, then run `bash build.sh` again.

The script builds `Cue.app`, puts it in `~/Applications`, and opens it. Cue lives in the menu bar (a ≡ icon), not the Dock.

**On first run**, macOS asks for access to your Documents folder, where scripts are kept. The first time you use voice mode, it also asks for the microphone and speech recognition. The app is signed for this Mac only, so macOS asks again after each rebuild.

## Scripts

Scripts are Markdown or text files in **Documents › Cue Scripts**. Edit them in any editor. Cue reloads a script as soon as you save it and keeps your place.

| Write | You get |
|---|---|
| `[PAUSE]` or `[PAUSE 3]` | Yellow cue. Holds the scroll for 2 s (or 3 s) in constant-speed mode |
| `[SLIDE]`, `[CLICK]` | Teal cue |
| `[ANYTHING ELSE]` | Orange cue |
| `**word**` or `*word*` | Emphasis (bold, warm colour) |
| `# Heading` | Small section label, not spoken |
| `// note` | Hidden |
| Blank line | New paragraph |

**Scripts › New Script from Clipboard** is the fastest way in: copy your text anywhere and pick it from the menu.

## Shortcuts (work in any app)

| Keys | Action |
|---|---|
| ⌃⌥↩ | Play / pause |
| ⌃⌥P | Show / hide prompter |
| ⌃⌥↑ / ⌃⌥↓ | Faster / slower (10 wpm steps) |
| ⌃⌥← / ⌃⌥→ | Back / forward a line |
| ⌃⌥R | Back to the top |
| ⌃⌥V | Switch between constant speed and voice |

You can also click the prompter to play or pause, and scroll over it to nudge your place. In floating mode, drag it to move it.

Play/pause uses ⌃⌥↩, not ⌃⌥Space, because macOS uses ⌃⌥Space to switch input sources (such as Japanese input).

## Voice mode

Cue listens through the microphone, matches what you say against the script, and moves forward only when you do. When you stop talking, it stops. It copes with small ad-libs and skipped words. If it loses you, scroll or use ⌃⌥← / ⌃⌥→ to put it back.

Recognition runs on your Mac where the language supports it. The status bar shows "Listening (on this Mac)" when it does. Set the language in Settings. Voice mode is designed for languages with spaces between words, so Japanese scripts work best in constant-speed mode.

## Check before an important call

Settings › **Hide from screen sharing** keeps the prompter out of captures, but some newer capture methods on recent macOS versions may ignore it. Test it once with Zoom, Meet, or Teams (share your full screen and ask someone what they see), and with QuickTime screen recording.

## Changing things

- Defaults for text size, width, height, eye line, and speed are in **Settings…** in the menu.
- Shortcuts are listed in `registerHotKeys()` in `Sources/AppDelegate.swift`.
- After editing code, run `bash build.sh` again.
