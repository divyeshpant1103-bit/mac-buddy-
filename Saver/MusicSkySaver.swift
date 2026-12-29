import ScreenSaver

struct Star: Decodable { var name: String; var x: Double; var y: Double; var plays: Int }
struct Link: Decodable { var a: String; var b: String; var count: Int }
struct Sky: Decodable { var stars: [Star]; var links: [Link] }

@objc(MusicSkyView)
class MusicSkyView: ScreenSaverView {
    var sky = Sky(stars: [], links: [])
    var covers: [Int: NSImage] = [:]
    var buddy: NSImage?
    var commits: [String: Int] = [:]
    override var isFlipped: Bool { true }

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0 / 20.0
        load()
        // The macOS host often leaves savers running, so quit when told to stop
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(quit),
            name: Notification.Name("com.apple.screensaver.willstop"), object: nil)
    }
    required init?(coder: NSCoder) { super.init(coder: coder); load() }
    @objc func quit() { exit(0) }

    func load() {
        let bundle = Bundle(for: MusicSkyView.self)
        if let url = bundle.url(forResource: "sky", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode(Sky.self, from: data) { sky = saved }
        for i in sky.stars.indices {
            if let url = bundle.url(forResource: "cover\(i)", withExtension: "jpg") {
                covers[i] = NSImage(contentsOf: url)
            }
        }
        buddy = bundle.image(forResource: "buddy")
        if let url = bundle.url(forResource: "heat", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([String: Int].self, from: data) { commits = saved }
    }

    override func animateOneFrame() { needsDisplay = true }

    override func draw(_ rect: NSRect) {
        let w = bounds.width, h = bounds.height, unit = h / 900
        let t = Date().timeIntervalSinceReferenceDate
        NSColor(red: 0.05, green: 0.05, blue: 0.12, alpha: 1).setFill()
        bounds.fill()

        func dot(_ c: NSPoint, _ r: CGFloat) -> NSBezierPath {
            NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }
        for n in 0..<160 {
            NSColor(white: 1, alpha: CGFloat(0.25 + 0.2 * sin(t + Double(n)))).setFill()
            dot(NSPoint(x: CGFloat((n * 7919) % 1000) / 1000 * w,
                        y: CGFloat((n * 6271) % 997) / 997 * h), 1.3 * unit).fill()
        }

        // Fit every saved star into the top of the screen
        let xs = sky.stars.map { $0.x }, ys = sky.stars.map { $0.y }
        let minX = xs.min() ?? 0, minY = ys.min() ?? 0
        let spanX = max(1, (xs.max() ?? 1) - minX), spanY = max(1, (ys.max() ?? 1) - minY)
        var spots: [String: NSPoint] = [:]
        for (i, s) in sky.stars.enumerated() {
            let drift = t * 0.12 + Double(i)
            spots[s.name] = NSPoint(
                x: w * (0.08 + 0.84 * CGFloat((s.x - minX) / spanX)) + CGFloat(sin(drift)) * 18 * unit,
                y: h * (0.06 + 0.36 * CGFloat((s.y - minY) / spanY)) + CGFloat(cos(drift * 0.8)) * 14 * unit)
        }

        for link in sky.links where link.count >= 2 {
            guard let a = spots[link.a], let b = spots[link.b] else { continue }
            let line = NSBezierPath()
            line.move(to: a)
            line.line(to: b)
            line.lineWidth = CGFloat(min(5, link.count)) * unit
            NSColor(red: 0.49, green: 0.5, blue: 0.82, alpha: 0.35).setStroke()
            line.stroke()
        }

        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13 * unit),
            .foregroundColor: NSColor(white: 0.9, alpha: 0.75)]
        for (i, s) in sky.stars.enumerated() {
            guard let c = spots[s.name] else { continue }
            let r = CGFloat(min(46, 16 + 5 * sqrt(Double(s.plays)))) * unit
            NSColor(red: 0.6, green: 0.62, blue: 1, alpha: 0.14).setFill()
            dot(c, r + 10 * unit).fill()
            NSColor(red: 0.6, green: 0.62, blue: 0.75, alpha: 1).setFill()
            dot(c, r).fill()
            if let image = covers[i] {
                NSGraphicsContext.saveGraphicsState()
                dot(c, r).addClip()
                image.draw(in: NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2),
                           from: .zero, operation: .sourceOver, fraction: 1,
                           respectFlipped: true, hints: nil)
                NSGraphicsContext.restoreGraphicsState()
            }
            let size = (s.name as NSString).size(withAttributes: style)
            (s.name as NSString).draw(at: NSPoint(x: c.x - size.width / 2, y: c.y + r + 4 * unit),
                                      withAttributes: style)
        }

        // Git heatmap: one column per week, today in the last column
        let calendar = Calendar.current
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        let today = calendar.startOfDay(for: Date())
        let weekday = calendar.component(.weekday, from: today) - 1
        let cell = 14 * unit, left = w / 2 - 53 * cell / 2, top = h * 0.505
        let breathe = CGFloat(0.85 + 0.15 * sin(t * 0.8))
        var total = 0
        for i in 0..<(52 * 7 + weekday + 1) {
            guard let day = calendar.date(byAdding: .day, value: i - (52 * 7 + weekday), to: today) else { continue }
            let n = commits[format.string(from: day)] ?? 0
            total += n
            let level: CGFloat = n == 0 ? 0 : (n < 3 ? 0.4 : (n < 6 ? 0.7 : 1))
            (n == 0 ? NSColor(white: 1, alpha: 0.07)
                    : NSColor(red: 0.22, green: 0.83, blue: 0.4, alpha: level * breathe)).setFill()
            NSBezierPath(roundedRect: NSRect(x: left + CGFloat(i / 7) * cell, y: top + CGFloat(i % 7) * cell,
                                             width: cell - 3 * unit, height: cell - 3 * unit),
                         xRadius: 2 * unit, yRadius: 2 * unit).fill()
        }
        ("\(total) GitHub contributions in the past year" as NSString)
            .draw(at: NSPoint(x: left, y: top - 20 * unit), withAttributes: style)

        // Buddy at the bottom (260 x 300 picture)
        buddy?.draw(in: NSRect(x: w / 2 - 156 * unit, y: h - 350 * unit,
                               width: 312 * unit, height: 360 * unit),
                    from: .zero, operation: .sourceOver, fraction: 1,
                    respectFlipped: true, hints: nil)
    }
}
