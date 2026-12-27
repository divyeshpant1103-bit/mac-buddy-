# Desktop Buddy

A chibi mascot that lives on your Mac screen, written in Swift with AppKit. All the artwork is drawn in code.

## Features

- Waves, cheers, dozes, blinks and follows your cursor with its eyes
- Sits on a bench or stands wherever you drag it, with optional walking and throw-and-fall
- Study timer, reminders, exam countdown, break and water nudges
- Warns you if YouTube is open during a study session
- Reacts to builds, volume, mute, Caps Lock and battery
- Dances to Spotify and Apple Music
- Night pyjamas, festive hat and coat colours

## Run

Needs macOS with the Xcode command line tools.

```bash
swiftc Mascot.swift -o mascot
./mascot
```

Right-click the mascot for its menu.

## Build reactions

Add this to `~/.zshrc`, then compile C++ with `gbuild` instead of `g++`:

```bash
gbuild() {
  if g++ -std=c++17 "$@"; then echo ok > ~/Mascot/build.txt
  else echo fail > ~/Mascot/build.txt; return 1; fi
}
```

## Permissions

macOS may ask to let the app control your browser (for the YouTube check) and Spotify or Music (for dancing).
