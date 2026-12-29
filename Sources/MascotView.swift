import AppKit
import AudioToolbox
import AVFoundation
import CoreAudio
import IOKit.ps

// MARK: - The mascot

class MascotView: NSView {
    var mood = Mood.idle
    var moodEnds = Date.distantPast
    var message = ""
    var messageEnds = Date.distantPast
    var hopStart = Date.distantPast

    var dragged = false
    var grabPoint = NSPoint.zero
    var leftHand = P(274, 314)
    var rightHand = P(406, 314)
    var look = NSPoint.zero
    var leftSpeed = NSPoint.zero
    var rightSpeed = NSPoint.zero
    var habit = Habit.none
    var habitEnds = Date.distantPast
    var nextHabit = Date().addingTimeInterval(8)
    var blinkStarts = Date().addingTimeInterval(3)
    var squash: CGFloat = 0
    var wasHopping = false
    var lastHello = ""

    // Lively in the morning, slower late at night
    var energy: Double {
        let hour = Calendar.current.component(.hour, from: Date())
        if hour >= 6 && hour < 12 { return 1.2 }
        if hour >= 22 || hour < 6 { return 0.6 }
        return 1.0
    }

    var isBlinking: Bool {
        let t = Date().timeIntervalSince(blinkStarts)
        return t >= 0 && t < 0.15
    }


    var walking = UserDefaults.standard.object(forKey: "walking") as? Bool ?? false {
        didSet { UserDefaults.standard.set(walking, forKey: "walking") }
    }
    var answerWindow: NSWindow?
    var waitingForAI = false
    var explainErrors = UserDefaults.standard.object(forKey: "explainErrors") as? Bool ?? true {
        didSet { UserDefaults.standard.set(explainErrors, forKey: "explainErrors") }
    }
    var recorder: AVAudioRecorder?
    var holdStart: Date?
    var needRelease = false
    let speaker = AVSpeechSynthesizer()
    let recording = FileManager.default.temporaryDirectory.appendingPathComponent("buddy.wav")

    var apiKey: String {
        ((try? String(contentsOfFile: NSHomeDirectory() + "/.mascot_key", encoding: .utf8)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var watching = Watching.none
    var watchWithMe = UserDefaults.standard.object(forKey: "watch") as? Bool ?? true {
        didSet { UserDefaults.standard.set(watchWithMe, forKey: "watch") }
    }
    var seated: Bool { sitting || watching == .video }
    var sitting = UserDefaults.standard.bool(forKey: "sitting")
    var typing = false
    var lastSound = soundState()
    var capsOn = NSEvent.modifierFlags.contains(.capsLock)
    var pyjamas = UserDefaults.standard.object(forKey: "pyjamas") as? Bool ?? true {
        didSet { UserDefaults.standard.set(pyjamas, forKey: "pyjamas") }
    }
    var gravity = UserDefaults.standard.object(forKey: "gravity") as? Bool ?? false {
        didSet { UserDefaults.standard.set(gravity, forKey: "gravity") }
    }
    var falling = false
    var velocity = NSPoint.zero
    var lastDrag = NSPoint.zero
    var lastDragTime: TimeInterval = 0

    var isNight: Bool {
        let hour = Calendar.current.component(.hour, from: Date())
        return pyjamas && (hour >= 21 || hour < 6)
    }
    var topColor: Int { isNight ? 0x3B4A8C : coat }
    var direction: CGFloat = -1
    var musicOn = UserDefaults.standard.object(forKey: "musicOn") as? Bool ?? true {
        didSet { UserDefaults.standard.set(musicOn, forKey: "musicOn") }
    }
    var music = false
    var party = false
    var festive = UserDefaults.standard.object(forKey: "festive") as? Bool ?? false {
        didSet { UserDefaults.standard.set(festive, forKey: "festive") }
    }
    var coat = UserDefaults.standard.object(forKey: "coat") as? Int ?? 0x55575B {
        didSet { UserDefaults.standard.set(coat, forKey: "coat") }
    }

    var activeSinceBreak = 0.0
    var activeSinceWater = 0.0
    var studyEnds: Date?
    var reminders: [(due: Date, text: String)] = []
    var lastBuild = modified(buildFile)
    var wasPlugged = battery()?.plugged ?? true
    var warnedLow = false
    var frameCount = 0

    override var isFlipped: Bool { true }

    func say(_ text: String, _ newMood: Mood = .wave, seconds: Double = 5) {
        message = text
        messageEnds = Date().addingTimeInterval(seconds)
        mood = newMood
        moodEnds = Date().addingTimeInterval(min(seconds, 3))
        if newMood == .cheer { hopStart = Date() }
    }

    func greet() {
        let hour = Calendar.current.component(.hour, from: Date())
        var text = "Good evening!"
        if hour >= 5 && hour < 12 { text = "Good morning!" }
        else if hour >= 12 && hour < 17 { text = "Good afternoon!" }
        else if hour >= 22 || hour < 5 { text = "It's late. Sleep soon?" }
        if let days = daysToExam(), days >= 0 {
            text += "\n\(days) days to your exam"
        }
        say(text, seconds: 6)
    }

    func daysToExam() -> Int? {
        guard let exam = UserDefaults.standard.object(forKey: "exam") as? Date else { return nil }
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()),
                                       to: calendar.startOfDay(for: exam)).day
    }

    // Runs 30 times a second
    @objc func tick() {
        frameCount += 1
        let idle = idleSeconds()

        checkTalkKey()
        if recorder != nil {
            mood = .listen
            moodEnds = Date().addingTimeInterval(0.5)
        }
        if Date() > moodEnds { mood = idle > 60 && !music && watching == .none ? .sleep : .idle }
        if frameCount % 30 == 0 { everySecond(idle) }

        // Eyes follow the cursor
        if let frame = window?.frame {
            let mouse = NSEvent.mouseLocation
            look.x = max(-8, min(8, (mouse.x - frame.midX) / 40))
            look.y = max(-6, min(6, (frame.minY + 108 - mouse.y) / 40))
        }

        let lastKey = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        typing = mood == .idle && (lastKey < 2 || waitingForAI)

        if frameCount % 5 == 0 { checkControls() }
        fall()
        live()

        // Walk along the screen
        if walking && !seated && !typing && !falling && mood == .idle, let w = window, let area = w.screen?.visibleFrame {
            var origin = w.frame.origin
            origin.x += direction * 1.2
            if origin.x < area.minX - 70 { direction = 1 }
            if origin.x > area.maxX - 190 { direction = -1 }
            w.setFrameOrigin(origin)
        }

        var leftGoal = P(274, 314)
        var rightGoal = P(406, 314)
        let t = Date().timeIntervalSinceReferenceDate
        switch mood {
        case .wave:
            rightGoal = P(440 + CGFloat(sin(t * 12)) * 14, 196)
        case .cheer:
            leftGoal = P(238, 192)
            rightGoal = P(442, 192)
        case .listen:
            leftGoal = P(244, 172)
            rightGoal = P(436, 172)
        case .worried:
            leftGoal = P(306, 258)
            rightGoal = P(374, 258)
        default:
            switch habit {
            case .glasses:
                rightGoal = P(408, 164)
            case .scratch:
                rightGoal = P(418 + CGFloat(sin(t * 16)) * 7, 84)
            case .stretch:
                leftGoal = P(232, 146)
                rightGoal = P(448, 146)
            case .yawn:
                rightGoal = P(366, 222)
            case .none:
                break
            }
            if music && !typing {
                let swing = CGFloat(sin(t * 7))
                leftGoal = P(250, 255 - swing * 55)
                rightGoal = P(430, 255 + swing * 55)
            }
            if typing {
                leftGoal = P(290, 322 + CGFloat(sin(t * 25)) * 6)
                rightGoal = P(390, 322 - CGFloat(sin(t * 25)) * 6)
            }
        }
        // Popcorn: one hand holds it, the other goes to the mouth and back
        if watching == .video && mood == .idle && !typing {
            leftGoal = P(310, 316)
            rightGoal = t.truncatingRemainder(dividingBy: 2.4) < 0.9 ? P(362, 214) : P(368, 300)
        }
        spring(&leftHand, &leftSpeed, to: leftGoal)
        spring(&rightHand, &rightSpeed, to: rightGoal)
        needsDisplay = true
    }
}
