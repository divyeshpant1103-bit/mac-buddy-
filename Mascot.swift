import AppKit
import AudioToolbox
import CoreAudio
import IOKit.ps

// MARK: - Drawing helpers

func rgb(_ hex: Int) -> NSColor {
    NSColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

func P(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }

extension NSBezierPath {
    func quad(_ to: NSPoint, _ c: NSPoint) {
        let s = currentPoint
        curve(to: to,
              controlPoint1: P(s.x + (c.x - s.x) * 2 / 3, s.y + (c.y - s.y) * 2 / 3),
              controlPoint2: P(to.x + (c.x - to.x) * 2 / 3, to.y + (c.y - to.y) * 2 / 3))
    }
    func paint(_ color: Int) { rgb(color).setFill(); fill() }
    func ink(_ color: Int, _ width: CGFloat) {
        rgb(color).setStroke()
        lineWidth = width
        lineCapStyle = .round
        lineJoinStyle = .round
        stroke()
    }
}

func oval(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
}

func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}

func path(_ build: (NSBezierPath) -> Void) -> NSBezierPath {
    let p = NSBezierPath()
    build(p)
    return p
}

// MARK: - System information

func idleSeconds() -> Double {
    let events: [CGEventType] = [.mouseMoved, .keyDown, .leftMouseDown, .scrollWheel]
    return events.map {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0)
    }.min() ?? 0
}

// True only when Spotify or Apple Music says it is playing
func songPlaying() -> Bool {
    let running = NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier }
    for app in ["com.spotify.client", "com.apple.Music"] where running.contains(app) {
        let code = "tell application id \"\(app)\" to get player state as string"
        var error: NSDictionary?
        if NSAppleScript(source: code)?.executeAndReturnError(&error).stringValue == "playing" {
            return true
        }
    }
    return false
}

// Current output device, its volume (0 to 100) and mute state
func soundState() -> (device: AudioDeviceID, volume: Int, muted: Bool) {
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)

    var volume: Float32 = 0
    size = UInt32(MemoryLayout<Float32>.size)
    address.mScope = kAudioDevicePropertyScopeOutput
    address.mSelector = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume)

    var mute: UInt32 = 0
    size = UInt32(MemoryLayout<UInt32>.size)
    address.mSelector = kAudioDevicePropertyMute
    AudioObjectGetPropertyData(device, &address, 0, nil, &size, &mute)
    return (device, Int((volume * 100).rounded()), mute != 0)
}

func battery() -> (level: Int, plugged: Bool)? {
    let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
    for source in list {
        if let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
           let level = d[kIOPSCurrentCapacityKey] as? Int,
           let state = d[kIOPSPowerSourceStateKey] as? String {
            return (level, state == kIOPSACPowerValue)
        }
    }
    return nil
}

let folder = NSHomeDirectory() + "/Mascot"
let buildFile = folder + "/build.txt"
let loginFile = NSHomeDirectory() + "/Library/LaunchAgents/local.mascot.plist"

func modified(_ file: String) -> Date? {
    (try? FileManager.default.attributesOfItem(atPath: file))?[.modificationDate] as? Date
}

enum Mood { case idle, wave, cheer, worried, sleep, listen }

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

    var walking = false
    var sitting = UserDefaults.standard.bool(forKey: "sitting")
    var typing = false
    var lastSound = soundState()
    var capsOn = NSEvent.modifierFlags.contains(.capsLock)
    var pyjamas = true
    var gravity = false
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
    var musicOn = true
    var music = false
    var party = false
    var festive = false
    var coat = 0x55575B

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

        if Date() > moodEnds { mood = idle > 60 && !music ? .sleep : .idle }
        if frameCount % 30 == 0 { everySecond(idle) }

        // Eyes follow the cursor
        if let frame = window?.frame {
            let mouse = NSEvent.mouseLocation
            look.x = max(-8, min(8, (mouse.x - frame.midX) / 40))
            look.y = max(-6, min(6, (frame.minY + 108 - mouse.y) / 40))
        }

        let lastKey = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        typing = mood == .idle && lastKey < 2

        if frameCount % 5 == 0 { checkControls() }
        fall()

        // Walk along the screen
        if walking && !sitting && !typing && !falling && mood == .idle, let w = window, let area = w.screen?.visibleFrame {
            var origin = w.frame.origin
            origin.x += direction * 1.2
            if origin.x < area.minX - 50 { direction = 1 }
            if origin.x > area.maxX - 170 { direction = -1 }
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
        leftHand.x += (leftGoal.x - leftHand.x) * 0.3
        leftHand.y += (leftGoal.y - leftHand.y) * 0.3
        rightHand.x += (rightGoal.x - rightHand.x) * 0.3
        rightHand.y += (rightGoal.y - rightHand.y) * 0.3
        needsDisplay = true
    }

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
        if origin.x < area.minX - 50 { origin.x = area.minX - 50; velocity.x = abs(velocity.x) * 0.6 }
        if origin.x > area.maxX - 170 { origin.x = area.maxX - 170; velocity.x = -abs(velocity.x) * 0.6 }
        if origin.y <= area.minY {
            origin.y = area.minY
            if velocity.y < -25 { say("Whoa! Easy!", .worried, seconds: 3) }
            if velocity.y < -8 {
                velocity.y = -velocity.y * 0.4
                velocity.x *= 0.7
            } else {
                falling = false
            }
        }
        w.setFrameOrigin(origin)
    }

    // Looks at the current tab, only while the study timer runs
    func checkYouTube() {
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let code: String
        switch app {
        case "com.apple.Safari":
            code = "tell application id \"com.apple.Safari\" to get URL of front document"
        case "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac":
            code = "tell application id \"\(app)\" to get URL of active tab of front window"
        default:
            return
        }
        var error: NSDictionary?
        let url = NSAppleScript(source: code)?.executeAndReturnError(&error).stringValue ?? ""
        if url.contains("youtube.com") {
            say("YouTube? Back to studying!", .worried)
            NSSound(named: "Funk")?.play()
        }
    }

    func everySecond(_ idle: Double) {
        let now = Date()
        if frameCount % 60 == 0 { music = party || (musicOn && songPlaying()) }
        if music && mood == .sleep { mood = .idle }
        if studyEnds != nil && frameCount % 300 == 0 { checkYouTube() }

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
            else { say("Build failed. Check the first error.", .worried) }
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

    // MARK: Drawing

    func drawBubble() {
        if Date() > messageEnds || message.isEmpty { return }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: rgb(0x1F1A18),
            .paragraphStyle: style
        ]
        let text = message as NSString
        let size = text.boundingRect(with: NSSize(width: 190, height: 56),
                                     options: .usesLineFragmentOrigin,
                                     attributes: attributes).size
        let height = min(ceil(size.height), 56)
        let bubble = box(6, 64 - height - 12, 208, height + 12, 10)
        bubble.paint(0xFFFFFF)
        bubble.ink(0xB4B2A9, 1)
        text.draw(with: NSRect(x: 15, y: 64 - height - 6, width: 190, height: height),
                  options: .usesLineFragmentOrigin, attributes: attributes)
    }

    func drawArm(from shoulder: NSPoint, to hand: NSPoint, side: CGFloat) {
        let elbow = P((shoulder.x + hand.x) / 2 + side * 16, (shoulder.y + hand.y) / 2 + 6)
        path { p in p.move(to: shoulder); p.quad(hand, elbow) }.ink(topColor, 24)
        oval(hand.x, hand.y, 13, 13).paint(0xD99B72)
    }

    override func draw(_ dirtyRect: NSRect) {
        drawBubble()

        let now = Date().timeIntervalSinceReferenceDate
        var lift: CGFloat = 0
        let hop = Date().timeIntervalSince(hopStart) / 0.5
        if hop >= 0 && hop < 1 { lift = CGFloat(sin(hop * Double.pi)) * 18 }
        else if music && !falling { lift = CGFloat(abs(sin(now * 7))) * 18 }

        if sitting { lift = 0 }

        let transform = NSAffineTransform()
        transform.translateX(by: 56, yBy: 92 - lift)
        transform.scale(by: 0.45)
        transform.translateX(by: -220, yBy: -24)
        transform.concat()

        // Bench, drawn behind the body
        if sitting {
            box(258, 270, 10, 90, 4).paint(0x6B4226)
            box(412, 270, 10, 90, 4).paint(0x6B4226)
            box(244, 282, 192, 18, 6).paint(0xA86F3E)
            box(236, 350, 208, 18, 6).paint(0xA86F3E)
            box(250, 366, 12, 22, 3).paint(0x6B4226)
            box(418, 366, 12, 22, 3).paint(0x6B4226)
        }

        // Legs and sneakers
        let step: CGFloat = (walking && mood == .idle) ? CGFloat(sin(now * 9)) * 7 : 0
        let standing: [(CGFloat, CGFloat)] = sitting ? [] : [(306, min(step, 0)), (344, min(-step, 0))]
        for (x, dy) in standing {
            box(x, 312, 30, 62 + dy, 8).paint(isNight ? 0x8FA6D9 : 0xA9ABAE)
            let shoe = oval(x == 306 ? 314 : 366, 374 + dy, 27, 12)
            shoe.paint(0xFFFFFF)
            shoe.ink(0xB4B2A9, 2)
        }

        // Lower the upper body onto the seat
        if sitting {
            let down = NSAffineTransform()
            down.translateX(by: 0, yBy: 18)
            down.concat()
        }

        // Coat and turtleneck
        path { p in
            p.move(to: P(298, 236)); p.quad(P(382, 236), P(340, 224))
            p.line(to: P(396, 336)); p.line(to: P(348, 340)); p.line(to: P(340, 312))
            p.line(to: P(332, 340)); p.line(to: P(284, 336)); p.close()
        }.paint(topColor)
        path { p in
            p.move(to: P(318, 232)); p.line(to: P(362, 232))
            p.line(to: P(348, 316)); p.line(to: P(332, 316)); p.close()
        }.paint(0xF4F4F2)
        oval(340, 296, 4, 4).paint(0x2C2C2A)
        if isNight {
            for dot in [P(308, 262), P(372, 266), P(302, 300), P(378, 308), P(314, 326), P(366, 330)] {
                oval(dot.x, dot.y, 4, 4).paint(0xF2D36B)
            }
        }

        // Head and beard
        oval(340, 150, 92, 92).paint(0xD99B72)
        path { p in
            p.move(to: P(254, 158))
            p.curve(to: P(340, 248), controlPoint1: P(260, 219), controlPoint2: P(288, 249))
            p.curve(to: P(426, 158), controlPoint1: P(392, 249), controlPoint2: P(420, 219))
            p.quad(P(380, 194), P(406, 196)); p.quad(P(300, 194), P(340, 176))
            p.quad(P(254, 158), P(274, 196))
        }.paint(0x1F1A18)

        // Mouth
        if mood == .worried {
            path { p in p.move(to: P(318, 214)); p.quad(P(362, 214), P(340, 194)) }.ink(0xFFFFFF, 5)
        } else {
            let smile = path { p in p.move(to: P(310, 198)); p.quad(P(370, 198), P(340, 232)); p.close() }
            smile.paint(0xFFFFFF)
            smile.ink(0x7A2E2E, 3)
        }

        // Hair
        path { p in
            p.move(to: P(249, 150))
            p.quad(P(330, 46), P(232, 52)); p.quad(P(396, 52), P(360, 26))
            p.quad(P(431, 150), P(450, 70)); p.quad(P(392, 100), P(418, 108))
            p.quad(P(300, 100), P(356, 120)); p.quad(P(272, 124), P(296, 118))
            p.quad(P(249, 150), P(258, 134))
        }.paint(0x1F1A18)

        // Headphones
        path { p in
            p.move(to: P(250, 140))
            p.curve(to: P(340, 40), controlPoint1: P(251, 75), controlPoint2: P(281, 41))
            p.curve(to: P(430, 140), controlPoint1: P(399, 41), controlPoint2: P(429, 75))
        }.ink(0x3A3A3D, 10)
        box(232, 132, 30, 58, 14).paint(0x3A3A3D)
        box(418, 132, 30, 58, 14).paint(0x3A3A3D)

        // Festive hat
        if festive {
            path { p in
                p.move(to: P(270, 78)); p.quad(P(420, 30), P(330, -40))
                p.quad(P(408, 80), P(390, 50)); p.close()
            }.paint(0xD64541)
            box(266, 68, 148, 22, 11).paint(0xFFFFFF)
            oval(422, 32, 15, 15).paint(0xFFFFFF)
        }

        // Glasses
        oval(304, 156, 27, 27).ink(0x2C2C2A, 4)
        oval(376, 156, 27, 27).ink(0x2C2C2A, 4)
        path { p in p.move(to: P(331, 152)); p.quad(P(349, 152), P(340, 146)) }.ink(0x2C2C2A, 4)

        // Eyes: blink every 4 seconds, closed when asleep
        let closed = mood == .sleep || frameCount % 120 < 5
        for x in [304, 376] as [CGFloat] {
            if closed || (mood == .wave && x > 340) {
                path { p in p.move(to: P(x - 12, 160)); p.quad(P(x + 12, 160), P(x, 148)) }.ink(0x1F1A18, 5)
            } else {
                oval(x + look.x, 157 + look.y, 8, 11).paint(0x1F1A18)
                oval(x + look.x + 3, 153 + look.y, 3, 3).paint(0xFFFFFF)
            }
        }

        // Eyebrows
        let inner: CGFloat = mood == .worried ? -10 : 0
        path { p in
            p.move(to: P(288, 122)); p.quad(P(320, 120 + inner), P(304, 113))
            p.move(to: P(360, 120 + inner)); p.quad(P(392, 122), P(376, 113))
        }.ink(0x1F1A18, 6)

        if typing {
            box(296, 290, 88, 40, 6).paint(0xC9CBD0)
            box(284, 328, 112, 10, 4).paint(0x9A9DA3)
            oval(340, 310, 6, 6).paint(0xFFFFFF)
        }

        drawArm(from: P(298, 248), to: leftHand, side: -1)
        drawArm(from: P(382, 248), to: rightHand, side: 1)

        // Bent legs, in front of the coat
        if sitting {
            for x in [CGFloat(302), CGFloat(344)] {
                box(x, 330, 34, 30, 12).paint(isNight ? 0x8FA6D9 : 0xA9ABAE)
                let shoe = oval(x == 302 ? 314 : 366, 357, 27, 12)
                shoe.paint(0xFFFFFF)
                shoe.ink(0xB4B2A9, 2)
            }
        }

        let extra = mood == .sleep ? "z Z" : (music ? "♪" : "")
        (extra as NSString).draw(at: P(430, 50), withAttributes: [
            .font: NSFont.boldSystemFont(ofSize: 38),
            .foregroundColor: rgb(0x378ADD)
        ])
    }

    // MARK: Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        dragged = false
        falling = false
        velocity = .zero
        grabPoint = event.locationInWindow
        lastDrag = NSEvent.mouseLocation
        lastDragTime = event.timestamp
    }

    override func mouseDragged(with event: NSEvent) {
        dragged = true
        let mouse = NSEvent.mouseLocation
        window?.setFrameOrigin(P(mouse.x - grabPoint.x, mouse.y - grabPoint.y))

        // Remember how fast it is moving, for throwing
        let dt = max(event.timestamp - lastDragTime, 0.008)
        velocity = P(max(-40, min(40, (mouse.x - lastDrag.x) / CGFloat(dt) / 30)),
                     max(-40, min(40, (mouse.y - lastDrag.y) / CGFloat(dt) / 30)))
        lastDrag = mouse
        lastDragTime = event.timestamp
    }

    override func mouseUp(with event: NSEvent) {
        if dragged {
            if event.timestamp - lastDragTime > 0.1 { velocity = .zero }
            falling = gravity
            if let origin = window?.frame.origin {
                UserDefaults.standard.set(NSStringFromPoint(origin), forKey: "spot")
            }
            return
        }
        if event.clickCount >= 2 {
            say("Yay!", .cheer, seconds: 2)
        } else if let end = studyEnds {
            say("\(Int(end.timeIntervalSinceNow / 60) + 1) min left. Focus!", seconds: 3)
        } else {
            say("Hi Divyesh!", seconds: 2)
        }
    }

    // MARK: Right-click menu

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, on: Bool = false) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.state = on ? .on : .off
        }
        add(studyEnds == nil ? "Start 25 min study timer" : "Stop study timer", #selector(toggleStudy))
        add("Remind me…", #selector(addReminder))
        add("Set exam date…", #selector(setExam))
        add("Ask Siri", #selector(askSiri))
        menu.addItem(.separator())
        add("Sit on bench", #selector(toggleSit), on: sitting)
        add("Gravity (throw and fall)", #selector(toggleGravity), on: gravity)
        add("Pyjamas at night", #selector(togglePyjamas), on: pyjamas)
        add("Walk around", #selector(toggleWalk), on: walking)
        add("Dance now", #selector(toggleParty), on: party)
        add("Dance to Spotify / Music", #selector(toggleMusic), on: musicOn)
        add("Festive hat", #selector(toggleHat), on: festive)
        add("Change coat colour", #selector(nextCoat))
        add("Start at login", #selector(toggleLogin), on: FileManager.default.fileExists(atPath: loginFile))
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp
        return menu
    }

    @objc func toggleStudy() {
        if studyEnds == nil {
            studyEnds = Date().addingTimeInterval(25 * 60)
            say("25 minutes. Let's go!")
        } else {
            studyEnds = nil
            say("Timer stopped.")
        }
    }

    // A small dialog with up to two text boxes
    func ask(_ title: String, _ hints: [String]) -> [String]? {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let height = CGFloat(hints.count) * 30
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: height))
        var fields: [NSTextField] = []
        for (i, hint) in hints.enumerated() {
            let field = NSTextField(frame: NSRect(x: 0, y: height - CGFloat(i + 1) * 30 + 3, width: 240, height: 24))
            field.placeholderString = hint
            holder.addSubview(field)
            fields.append(field)
        }
        alert.accessoryView = holder
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = fields.first
        return alert.runModal() == .alertFirstButtonReturn ? fields.map { $0.stringValue } : nil
    }

    @objc func addReminder() {
        guard let answers = ask("Remind me", ["What should I remind you?", "After how many minutes?"]) else { return }
        guard !answers[0].isEmpty, let minutes = Double(answers[1]), minutes > 0 else {
            say("I need a task and a number.", .worried)
            return
        }
        reminders.append((Date().addingTimeInterval(minutes * 60), answers[0]))
        say("Okay, I'll remind you.")
    }

    @objc func setExam() {
        guard let answers = ask("Exam date", ["YYYY-MM-DD"]) else { return }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        guard let date = format.date(from: answers[0]) else {
            say("Use YYYY-MM-DD, please.", .worried)
            return
        }
        UserDefaults.standard.set(date, forKey: "exam")
        say("\(daysToExam() ?? 0) days to go. You've got this!")
    }

    @objc func askSiri() {
        say("Calling Siri…")
        _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/open"), arguments: ["-a", "Siri"])
    }

    @objc func toggleSit() {
        sitting.toggle()
        UserDefaults.standard.set(sitting, forKey: "sitting")
    }
    @objc func toggleGravity() { gravity.toggle(); falling = gravity }
    @objc func togglePyjamas() { pyjamas.toggle() }
    @objc func toggleWalk() { walking.toggle() }
    @objc func toggleMusic() { musicOn.toggle(); music = party }
    @objc func toggleParty() { party.toggle(); music = party }
    @objc func toggleHat() { festive.toggle() }

    @objc func nextCoat() {
        let coats = [0x55575B, 0x1D6E9E, 0x2F6B45, 0x8A2F3B]
        coat = coats[((coats.firstIndex(of: coat) ?? 0) + 1) % coats.count]
    }

    @objc func toggleLogin() {
        let files = FileManager.default
        if files.fileExists(atPath: loginFile) {
            try? files.removeItem(atPath: loginFile)
            say("I won't start at login.")
            return
        }
        let settings: [String: Any] = [
            "Label": "local.mascot",
            "ProgramArguments": [Bundle.main.executablePath ?? folder + "/mascot"],
            "RunAtLoad": true
        ]
        do {
            try files.createDirectory(atPath: NSHomeDirectory() + "/Library/LaunchAgents",
                                      withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0)
            try data.write(to: URL(fileURLWithPath: loginFile))
            say("See you at next login!", .cheer)
        } catch {
            say("Couldn't set up login start.", .worried)
        }
    }
}

// MARK: - Start the app

try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

// Only one mascot at a time
let lock = open(folder + "/.lock", O_CREAT | O_RDWR, 0o644)
if lock >= 0 && flock(lock, LOCK_EX | LOCK_NB) != 0 { exit(0) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let screen = NSScreen.main!.visibleFrame
let frame = NSRect(x: screen.maxX - 220, y: screen.minY, width: 220, height: 260)

let panel = NSPanel(contentRect: frame,
                    styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered,
                    defer: false)
panel.isOpaque = false
panel.backgroundColor = .clear
panel.hasShadow = false
panel.level = .floating
panel.hidesOnDeactivate = false
panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

let mascot = MascotView(frame: NSRect(origin: .zero, size: frame.size))
panel.contentView = mascot

// Go back to where it was last placed, if that is still on a screen
if let saved = UserDefaults.standard.string(forKey: "spot") {
    let spot = NSPointFromString(saved)
    let centre = NSPoint(x: spot.x + 110, y: spot.y + 90)
    if NSScreen.screens.contains(where: { $0.frame.contains(centre) }) {
        panel.setFrameOrigin(spot)
    }
}
panel.orderFrontRegardless()
mascot.greet()

let timer = Timer(timeInterval: 1.0 / 30.0, target: mascot,
                  selector: #selector(MascotView.tick), userInfo: nil, repeats: true)
RunLoop.main.add(timer, forMode: .common)

app.run()
