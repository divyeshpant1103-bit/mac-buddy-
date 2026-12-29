import AppKit
import AudioToolbox
import AVFoundation
import CoreAudio
import IOKit.ps

extension MascotView {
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
        speaker.stopSpeaking(at: .immediate)
        if event.clickCount >= 2 {
            say("Yay!", .cheer, seconds: 2)
        } else if let end = studyEnds {
            say("\(Int(end.timeIntervalSinceNow / 60) + 1) min left. Focus!", seconds: 3)
        } else {
            var hellos = ["Hi Divyesh!", "Hey there!", "What are we building?", "You've got this!", "Namaste!"]
            if energy > 1 { hellos.append("Fresh morning, fresh code!") }
            if energy < 1 { hellos.append("Still up? Me too…") }
            lastHello = hellos.filter { $0 != lastHello }.randomElement() ?? "Hi!"
            say(lastHello, seconds: 2)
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
        add("Ask AI…", #selector(askAI))
        add("Explain build errors", #selector(toggleExplain), on: explainErrors)
        add("Ask Siri", #selector(askSiri))
        menu.addItem(.separator())
        add("Sit on bench", #selector(toggleSit), on: sitting)
        add("Gravity (throw and fall)", #selector(toggleGravity), on: gravity)
        add("Pyjamas at night", #selector(togglePyjamas), on: pyjamas)
        add("Watch YouTube with me", #selector(toggleWatch), on: watchWithMe)
        add("Walk around", #selector(toggleWalk), on: walking)
        add("Dance now", #selector(toggleParty), on: party)
        add("Dance to Spotify / Music", #selector(toggleMusic), on: musicOn)
        add("My music sky", #selector(openSky))
        add("Today's recap", #selector(showRecap))
        add("Rediscover an artist", #selector(rediscover))
        add("Sky on desktop", #selector(toggleMiniSky), on: !UserDefaults.standard.bool(forKey: "miniOff"))
        add("Desktop sky size: \(miniSky.sizeName)", #selector(resizeMiniSky))
        add("Constellation wallpaper", #selector(toggleWallpaper), on: !UserDefaults.standard.bool(forKey: "wallOff"))
        add("Reset music sky…", #selector(resetSky))
        menu.addItem(.separator())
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
    @objc func toggleExplain() { explainErrors.toggle() }
    @objc func toggleWatch() {
        watchWithMe.toggle()
        watching = .none
    }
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
