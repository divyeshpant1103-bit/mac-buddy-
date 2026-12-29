import AppKit

// MARK: - Constellation wallpaper (drifts gently while visible)

class WallView: NSView {
    var flight: Timer?
    override var isFlipped: Bool { true }

    lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        // Behind the desktop icons, and clicks pass through
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.contentView = self
        return p
    }()

    func update() {
        guard !UserDefaults.standard.bool(forKey: "wallOff"), let screen = NSScreen.main else {
            panel.orderOut(nil)
            return
        }
        panel.setFrame(screen.frame, display: false)
        panel.orderFront(nil)
        needsDisplay = true
        if flight != nil { return }
        var frame = 0
        // Drift at 10 frames a second; 30 only while the shooting star flies
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            frame += 1
            guard let view = self, view.panel.isVisible, view.panel.occlusionState.contains(.visible),
                  !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
            if frame % 3 == 0 || Date().timeIntervalSince(skyView.shotAt) < 1.3 { view.needsDisplay = true }
        }
        RunLoop.main.add(timer, forMode: .common)
        flight = timer
    }

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, h = bounds.height
        NSGradient(starting: rgb(0x0A0B1E), ending: rgb(0x1A1540))?.draw(in: bounds, angle: 90)
        for n in 0..<260 {
            rgb(0xFFFFFF).withAlphaComponent(0.25 + CGFloat(n % 5) * 0.12).setFill()
            let r: CGFloat = n % 9 == 0 ? 1.6 : 0.9
            oval(CGFloat((n * 7919) % 1009) / 1009 * w, CGFloat((n * 6271) % 997) / 997 * h, r, r).fill()
        }

        // The 25 most recently played artists
        let stars = Array(skyView.data.stars.sorted {
            ($0.lastSeen ?? $0.firstSeen) > ($1.lastSeen ?? $1.firstSeen)
        }.prefix(25))
        let xs = stars.map { $0.x }, ys = stars.map { $0.y }
        let minX = xs.min() ?? 0, minY = ys.min() ?? 0
        let spanX = max(1, (xs.max() ?? 1) - minX), spanY = max(1, (ys.max() ?? 1) - minY)
        var spots: [String: NSPoint] = [:]
        let time = Date().timeIntervalSinceReferenceDate
        for (i, s) in stars.enumerated() {
            let drift = time * 0.35 + Double(i) * 1.7
            spots[s.name] = P(w * (0.12 + 0.72 * CGFloat((s.x - minX) / spanX)) + CGFloat(sin(drift)) * 14,
                              h * (0.14 + 0.58 * CGFloat((s.y - minY) / spanY)) + CGFloat(cos(drift * 0.8)) * 11)
        }
        let colors = skyView.clusterColors

        // Soft clouds
        for s in stars {
            guard let c = spots[s.name] else { continue }
            let color = rgb(colors[s.name] ?? 0x6A6FA8)
            NSGradient(starting: color.withAlphaComponent(0.09), ending: color.withAlphaComponent(0))?
                .draw(fromCenter: c, radius: 0, toCenter: c, radius: 160, options: [])
        }

        // Curved links; green for the latest jump
        for link in skyView.data.links {
            let jump = (link.a == skyView.previous && link.b == skyView.current)
                || (link.b == skyView.previous && link.a == skyView.current)
            guard jump || link.count >= 2, let a = spots[link.a], let b = spots[link.b] else { continue }
            let line = path { p in
                p.move(to: a)
                p.quad(b, P((a.x + b.x) / 2 + (b.y - a.y) * 0.12, (a.y + b.y) / 2 - (b.x - a.x) * 0.12))
            }
            line.lineWidth = jump ? 3.5 : 1.5
            (jump ? rgb(0x1DB954) : rgb(0x969BEB).withAlphaComponent(0.45)).setStroke()
            line.stroke()
        }

        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: rgb(0xE8E8FF)]
        for s in stars {
            guard let c = spots[s.name] else { continue }
            let playing = s.name == skyView.current
            let r = playing ? 48 : CGFloat(min(34, 14 + 4 * sqrt(Double(s.plays))))
            let old = Date().timeIntervalSince(s.lastSeen ?? s.firstSeen) > 14 * 86400
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.setAlpha(old && !playing ? 0.45 : 1)
            if playing {
                for ring in [CGFloat(14), 28] { oval(c.x, c.y, r + ring, r + ring).ink(0x1DB954, 1.5) }
            }
            coverStar(s.art, c, r, playing ? 0x1DB954 : colors[s.name] ?? 0x9A9DC0)
            let size = (s.name as NSString).size(withAttributes: style)
            (s.name as NSString).draw(at: P(c.x - size.width / 2, c.y + r + (playing ? 32 : 6)),
                                      withAttributes: style)
            NSGraphicsContext.restoreGraphicsState()
        }

        if let a = skyView.previous, let b = skyView.current, let from = spots[a], let to = spots[b] {
            shootingStar(from, to, Date().timeIntervalSince(skyView.shotAt) / 1.2)
        }

        let parts = skyView.lastTrack.components(separatedBy: "\n")
        if parts.count == 4 {
            let text = "♪  \(parts[0]) — \(parts[1])" as NSString
            let width = text.size(withAttributes: style).width
            box(w / 2 - width / 2 - 20, h * 0.83, width + 40, 36, 18).paint(0x12132B)
            text.draw(at: P(w / 2 - width / 2, h * 0.83 + 10), withAttributes: style)
        }
    }
}

let wallView = WallView(frame: .zero)

extension MascotView {
    @objc func toggleWallpaper() {
        let off = UserDefaults.standard.bool(forKey: "wallOff")
        UserDefaults.standard.set(!off, forKey: "wallOff")
        wallView.update()
        miniSky.place()
    }
}
