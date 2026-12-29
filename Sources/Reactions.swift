import AppKit
import AudioToolbox
import AVFoundation
import CoreAudio
import IOKit.ps

extension MascotView {
    // Reacts to volume, mute, output device and Caps Lock
    func checkControls() {
        let sound = soundState()
        if sound.device != lastSound.device {
            say("Sound output changed!", .listen, seconds: 3)
        } else if sound.muted != lastSound.muted {
            say(sound.muted ? "Muted. Shhh…" : "Sound's back!", sound.muted ? .idle : .listen, seconds: 2)
        } else if sound.volume != lastSound.volume {
            let bars = String(repeating: "▮", count: sound.volume / 10)
                     + String(repeating: "▯", count: 10 - sound.volume / 10)
            let loud = sound.volume > 80
            say((loud ? "Loud! " : "Volume ") + "\(sound.volume)%\n\(bars)",
                loud ? .worried : .listen, seconds: 2)
        }
        lastSound = sound

        let caps = NSEvent.modifierFlags.contains(.capsLock)
        if caps != capsOn {
            capsOn = caps
            say(caps ? "CAPS LOCK ON" : "Caps lock off", .idle, seconds: 2)
        }
    }

    // Gravity after being dropped or thrown
    func fall() {
        guard falling, let w = window, let area = w.screen?.visibleFrame else { return }
        var origin = w.frame.origin
        velocity.y -= 1.5
        origin.x += velocity.x
        origin.y += velocity.y
        // Bounce off the sides (the window is wider than the character)
        if origin.x < area.minX - 70 { origin.x = area.minX - 70; velocity.x = abs(velocity.x) * 0.6 }
        if origin.x > area.maxX - 190 { origin.x = area.maxX - 190; velocity.x = -abs(velocity.x) * 0.6 }
        if origin.y <= area.minY {
            origin.y = area.minY
            if velocity.y < -25 { say("Whoa! Easy!", .worried, seconds: 3) }
            squash = min(0.2, abs(velocity.y) / 120)
            if velocity.y < -8 {
                velocity.y = -velocity.y * 0.4
                velocity.x *= 0.7
            } else {
                falling = false
            }
        }
        w.setFrameOrigin(origin)
    }

    // Address and title of the tab in front, if a browser is in front
    func frontTab() -> (url: String, title: String)? {
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let tab: String
        let name: String
        switch app {
        case "com.apple.Safari":
            tab = "front document"
            name = "name"
        case "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac":
            tab = "active tab of front window"
            name = "title"
        default:
            return nil
        }
        let code = "tell application id \"\(app)\" to return (URL of \(tab)) & linefeed & (\(name) of \(tab))"
        var error: NSDictionary?
        guard let result = NSAppleScript(source: code)?.executeAndReturnError(&error).stringValue else { return nil }
        let lines = result.components(separatedBy: "\n")
        return (lines[0], lines.dropFirst().joined(separator: " "))
    }

    // Watches YouTube with you, or tells you off during study time
    func checkYouTube() {
        let tab = frontTab()
        let url = tab?.url ?? ""

        if studyEnds != nil {
            watching = .none
            if url.contains("youtube.com") && frameCount % 300 == 0 {
                say("YouTube? Back to studying!", .worried)
                NSSound(named: "Funk")?.play()
            }
            return
        }

        var now = Watching.none
        if watchWithMe && (url.contains("youtube.com/watch") || url.contains("music.youtube.com")) {
            let title = (tab?.title ?? "").lowercased()
            let songWords = ["song", "lyric", "music", "official video", "audio", "lofi", "lo-fi"]
            let isSong = url.contains("music.youtube.com") || songWords.contains { title.contains($0) }
            now = isSong ? .song : .video
        }
        if now != watching {
            watching = now
            if now == .video { say("Ooh, popcorn time!", .idle, seconds: 3) }
            if now == .song { say("I love this one!", .idle, seconds: 3) }
        }
    }

    func everySecond(_ idle: Double) {
        let now = Date()
        if frameCount % 60 == 0 { music = party || (musicOn && (watching == .song || songPlaying())) }
        if music && mood == .sleep { mood = .idle }
        if frameCount % 90 == 0 && (watchWithMe || studyEnds != nil) { checkYouTube() }
        if frameCount % 90 == 0 { skyView.poll(self) }
        if frameCount % 300 == 0 && now > messageEnds && idle < 60 && studyEnds == nil { skyNudges() }

        // Break and water reminders count only active time
        if idle < 60 {
            activeSinceBreak += 1
            activeSinceWater += 1
        }
        if idle > 300 { activeSinceBreak = 0 }

        // Build result written by the gbuild command
        if let date = modified(buildFile), date != lastBuild {
            lastBuild = date
            let result = (try? String(contentsOfFile: buildFile, encoding: .utf8)) ?? ""
            if result.hasPrefix("ok") { say("Build passed!", .cheer) }
            else {
                say("Build failed. Check the first error.", .worried)
                if explainErrors && !apiKey.isEmpty { explainError() }
            }
        }

        // Battery (every 10 seconds)
        if frameCount % 300 == 0, let b = battery() {
            if b.plugged && !wasPlugged { say("Ahh, charging!", .cheer) }
            if !b.plugged && b.level <= 20 && !warnedLow {
                say("Battery at \(b.level)%. Plug me in!", .worried, seconds: 8)
                warnedLow = true
            }
            if b.plugged { warnedLow = false }
            wasPlugged = b.plugged
        }

        // Timers and reminders
        if let end = studyEnds, now >= end {
            studyEnds = nil
            say("Study session done!\nTake 5 minutes.", .cheer, seconds: 10)
            NSSound(named: "Glass")?.play()
        } else if let i = reminders.firstIndex(where: { now >= $0.due }) {
            let text = reminders.remove(at: i).text
            say("Reminder: \(text)", .wave, seconds: 15)
            NSSound(named: "Glass")?.play()
        } else if now > messageEnds && idle < 60 && studyEnds == nil {
            if activeSinceBreak >= 45 * 60 {
                activeSinceBreak = 0
                say("45 minutes done.\nStretch a bit!", seconds: 10)
            } else if activeSinceWater >= 60 * 60 {
                activeSinceWater = 0
                say("Drink some water!", seconds: 8)
            }
        }
    }
}
