# Cue

A small, local teleprompter for the Mac. It sits just under the camera notch, scrolls at a set speed or follows your voice, and stays out of screen shares.

Needs macOS 14 Sonoma or later, on Apple silicon or Intel.

## Install

1. Download **Cue-x.x.dmg** from the [Releases page](../../releases/latest).
2. Open it and drag **Cue** to **Applications**.
3. Open Cue. macOS will say it can't check Cue for malicious software, because Cue isn't registered with Apple. Click **Done**.
4. Open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to the note about Cue. Confirm with your password.

You only do this once. Cue then opens normally and lives in the menu bar, not the Dock.

Prefer Terminal? After step 2, run this instead of steps 3 and 4:

```
xattr -dr com.apple.quarantine /Applications/Cue.app && open /Applications/Cue.app
```

Cue is open source. Everything it does is in this repo, and it never sends your scripts or voice anywhere.

**On first run**, macOS asks for access to your Documents folder, where scripts are kept. The first time you use voice mode, it also asks for the microphone and speech recognition.

## Build from source

You need Swift, which comes with Apple's free Command Line Tools (`xcode-select --install`). Then:

```
bash build.sh
```

This builds Cue for your Mac, installs it in `~/Applications`, and opens it.

## Making a release

1. Update `CFBundleShortVersionString` (for example `1.1`) and `CFBundleVersion` (for example `2`) in `Resources/Info.plist`.
2. Run `bash release.sh`. It builds Cue for Apple silicon and Intel Macs and makes `build/Cue-<version>.dmg`.
3. On GitHub, go to **Releases › Draft a new release**, create a tag such as `v1.1`, attach the .dmg, and publish.

## App icon

Put a 1024 × 1024 PNG at `Resources/AppIcon.png`. The build turns it into the app icon. Follow Apple's macOS icon grid: an 824 × 824 rounded square centred on the canvas, with transparent space around it.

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
