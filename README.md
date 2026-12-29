# Desktop Buddy

A chibi mascot that lives on your Mac screen, written in Swift with AppKit. All the artwork is drawn in code.

![Demo of the mascot](demo.gif)

## Features

- Waves, cheers, dozes, blinks and follows your cursor with its eyes
- Sits on a bench or stands wherever you drag it, with optional walking and throw-and-fall
- Study timer, reminders, exam countdown, break and water nudges
- Warns you if YouTube is open during a study session
- Reacts to builds, volume, mute, Caps Lock and battery
- Dances to Spotify and Apple Music
- Ask AI by typing, or hold Control + Option to talk
- Explains failed C++ builds
- Night pyjamas, festive hat and coat colours

## Run

Needs macOS with the Xcode command line tools.

```bash
sh build.sh
```

This builds `Desktop Buddy.app`, installs it in `~/Applications` and opens it.

## Code

| File | What it does |
|---|---|
| `main.swift` | Starts the app and draws the icon |
| `MascotView.swift` | State and the main animation loop |
| `Animation.swift` | Blinks, habits and springy movement |
| `Art.swift` | Draws the character and speech bubble |
| `Reactions.swift` | Builds, battery, volume, gravity and reminders |
| `Menu.swift` | Mouse and right-click menu |
| `AI.swift` | Questions, voice and error help |
| `System.swift` | Reads information from macOS |
| `Drawing.swift` | Small drawing helpers |

Right-click the mascot for its menu.

## Build reactions

Add this to `~/.zshrc`, then compile C++ with `gbuild` instead of `g++`:

```bash
gbuild() {
  if g++ -std=c++17 "$@" 2> ~/Mascot/error.txt; then
    cat ~/Mascot/error.txt >&2; echo ok > ~/Mascot/build.txt
  else
    cat ~/Mascot/error.txt >&2; echo fail > ~/Mascot/build.txt; return 1
  fi
}
```

## AI features

Save a Gemini API key in `~/.mascot_key`. Questions, voice recordings and compiler errors are sent to Google.

## Permissions

macOS may ask to let the app control your browser (for the YouTube check) and Spotify or Music (for dancing), and to use the microphone (for voice).
