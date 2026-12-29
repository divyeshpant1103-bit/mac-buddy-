import AppKit

// MARK: - Music sky (graph of what you play on Spotify)

// Album covers, downloaded once while the app runs
var covers: [String: NSImage] = [:]
var coverRequests: Set<String> = []

func cover(_ link: String?) -> NSImage? {
    guard let saved = link else { return nil }
    // Spotify can hand out http links; macOS blocks those, so ask over https
    let link = saved.replacingOccurrences(of: "http://", with: "https://")
    guard let url = URL(string: link), url.scheme == "https" else { return nil }
    if let image = covers[link] { return image }
    if coverRequests.insert(link).inserted {
        URLSession.shared.dataTask(with: url) { data, _, error in
            DispatchQueue.main.async {
                if let data = data, let image = NSImage(data: data) {
                    covers[link] = image
                    skyView.needsDisplay = true
                    miniSky.needsDisplay = true
                    wallView.needsDisplay = true
                } else {
                    print("Cover failed:", link, error?.localizedDescription ?? "not an image")
                    // try again in a minute
                    DispatchQueue.main.asyncAfter(deadline: .now() + 60) { coverRequests.remove(link) }
                }
            }
        }.resume()
    }
    return nil
}

// A bright head with a fading tail; progress goes from 0 to 1
func shootingStar(_ from: NSPoint, _ to: NSPoint, _ progress: Double) {
    guard progress >= 0 && progress < 1 else { return }
    for n in 0..<14 {
        let t = CGFloat(progress - Double(n) * 0.025)
        if t < 0 { break }
        let fade = 1 - CGFloat(n) / 14
        rgb(0xFFFFFF).withAlphaComponent(fade).setFill()
        oval(from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t, 5 * fade, 5 * fade).fill()
    }
}

// A round cover with a coloured ring and soft glow; plain circle until it loads
func coverStar(_ link: String?, _ c: NSPoint, _ r: CGFloat, _ color: Int) {
    rgb(color).withAlphaComponent(0.12).setFill()
    oval(c.x, c.y, r + 9, r + 9).fill()
    rgb(color).withAlphaComponent(0.25).setFill()
    oval(c.x, c.y, r + 5, r + 5).fill()
    oval(c.x, c.y, r, r).paint(color)
    if let image = cover(link) {
        NSGraphicsContext.saveGraphicsState()
        oval(c.x, c.y, r, r).addClip()
        image.draw(in: NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2),
                   from: .zero, operation: .sourceOver, fraction: 1,
                   respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
    }
    oval(c.x, c.y, r, r).ink(color, 2)
}

// Your history lives in Application Support, so it can't end up in Git
let skyFolder: String = {
    let new = NSHomeDirectory() + "/Library/Application Support/DesktopBuddy"
    try? FileManager.default.createDirectory(atPath: new, withIntermediateDirectories: true)
    // Bring over a sky saved by the earlier version
    try? FileManager.default.moveItem(atPath: folder + "/sky.json", toPath: new + "/sky.json")
    return new
}()
let skyFile = skyFolder + "/sky.json"

struct Star: Codable {
    var name: String
    var x: Double
    var y: Double
    var plays: Int
    var firstSeen: Date
    var albums: [String: [String: Int]]   // the tree: album -> song -> plays
    var lastSeen: Date?
    var art: String?          // latest album cover link
}

struct Link: Codable {
    var a: String
    var b: String
    var count: Int
}

struct Day: Codable {
    var date = Date()
    var songs = 0
    var plays: [String: Int] = [:]
}

struct SkyData: Codable {
    var day: Day?
    var stars: [Star] = []
    var links: [Link] = []
}

class SkyView: NSView {
    var data = SkyData()
    var lastTrack = ""
    var current: String?      // artist playing now
    var previous: String?     // artist before that
    var selected: String?     // first clicked artist
    var target: String?       // second clicked artist
    var newStar: String?
    var shotAt = Date.distantPast   // when the last artist change happened
    var newUntil = Date.distantPast
    var wasPlaying = false
    var toldBlocked = false
    var window_: NSWindow?
    var timer: Timer?

    override var isFlipped: Bool { true }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        setBoundsSize(NSSize(width: 680, height: 460))
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        if let saved = FileManager.default.contents(atPath: skyFile),
           let old = try? JSONDecoder().decode(SkyData.self, from: saved) {
            data = old
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func save() {
        if let out = try? JSONEncoder().encode(data) {
            try? out.write(to: URL(fileURLWithPath: skyFile), options: .atomic)
        }
    }

    // Reads the song from the Spotify app on this Mac
    func poll(_ buddy: MascotView) {
        let id = "com.spotify.client"
        guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == id }) else {
            wasPlaying = false
            return
        }
        let code = """
        tell application id "com.spotify.client"
            if player state is not playing then return ""
            set t to current track
            return (name of t) & linefeed & (artist of t) & linefeed & (album of t) & linefeed & (artwork url of t)
        end tell
        """
        var error: NSDictionary?
        let text = NSAppleScript(source: code)?.executeAndReturnError(&error).stringValue ?? ""
        if error?[NSAppleScript.errorNumber] as? Int == -1743 && !toldBlocked {
            toldBlocked = true
            buddy.say("Allow Spotify in\nPrivacy > Automation", .worried, seconds: 15)
        }
        let parts = text.components(separatedBy: "\n")
        guard parts.count == 4, !parts[1].isEmpty else {
            wasPlaying = false
            return
        }
        wasPlaying = true

        if text == lastTrack { return }
        lastTrack = text
        add(song: parts[0], artist: parts[1], album: parts[2], buddy: buddy)
        if parts[3].isEmpty { print("Spotify gave no cover link for this song") }
        if let i = data.stars.firstIndex(where: { $0.name == parts[1] }), !parts[3].isEmpty {
            data.stars[i].art = parts[3]
            print("Cover link for \(parts[1]): \(parts[3])")
            save()
        }
        miniSky.place()
        miniSky.animate()
        wallView.update()
    }

    func add(song: String, artist: String, album: String, buddy: MascotView) {
        if let i = data.stars.firstIndex(where: { $0.name == artist }) {
            data.stars[i].plays += 1
            data.stars[i].albums[album, default: [:]][song, default: 0] += 1
        } else {
            // Start near the artist you came from
            let from = data.stars.first { $0.name == current }
            data.stars.append(Star(name: artist,
                                   x: (from?.x ?? 340) + Double.random(in: -90...90),
                                   y: (from?.y ?? 230) + Double.random(in: -90...90),
                                   plays: 1, firstSeen: Date(),
                                   albums: [album: [song: 1]]))
            newStar = artist
            newUntil = Date().addingTimeInterval(8)
            buddy.say("New star!\n\(artist)", .cheer, seconds: 4)
        }

        if let i = data.stars.firstIndex(where: { $0.name == artist }) {
            data.stars[i].lastSeen = Date()
        }
        var day = today() ?? Day()
        day.songs += 1
        day.plays[artist, default: 0] += 1
        data.day = day

        if let old = current, old != artist {
            previous = old
            shotAt = Date()
            if let i = data.links.firstIndex(where: {
                ($0.a == old && $0.b == artist) || ($0.a == artist && $0.b == old)
            }) {
                data.links[i].count += 1
            } else {
                data.links.append(Link(a: old, b: artist, count: 1))
            }
        }
        current = artist
        save()
        needsDisplay = true
    }

    func show(activate: Bool) {
        if window_ == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 460),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = "Your music sky"
            w.isReleasedWhenClosed = false
            w.contentView = self
            w.contentAspectRatio = NSSize(width: 680, height: 460)
            w.contentMinSize = NSSize(width: 476, height: 322)
            w.center()
            window_ = w
        }
        if activate {
            NSApp.activate(ignoringOtherApps: true)
            window_?.makeKeyAndOrderFront(nil)
        } else {
            window_?.orderFrontRegardless()
        }
        if timer == nil {
            let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.move() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    // Only a few stars are shown, so the sky stays calm; the rest stay saved
    var visible: Set<String> {
        let top = data.stars.sorted { $0.plays > $1.plays }.prefix(8).map { $0.name }
        return Set(top + [current, previous, selected, target].compactMap { $0 } + route)
    }

    func today() -> Day? {
        guard let day = data.day, Calendar.current.isDateInToday(day.date) else { return nil }
        return day
    }

    // BFS: the route with the fewest jumps between the two clicked stars
    var route: [String] {
        guard let start = selected, let goal = target else { return [] }
        var parent = [start: start]
        var queue = [start]
        var head = 0
        while head < queue.count {
            let now = queue[head]
            head += 1
            if now == goal { break }
            for link in data.links where link.a == now || link.b == now {
                let next = link.a == now ? link.b : link.a
                if parent[next] == nil {
                    parent[next] = now
                    queue.append(next)
                }
            }
        }
        guard parent[goal] != nil else { return [] }
        var path = [goal]
        while let last = path.last, last != start, let up = parent[last] { path.append(up) }
        return path.reversed()
    }

    // Artists joined by lines used twice or more share a colour
    var clusterColors: [String: Int] {
        let palette = [0x8B7CF6, 0x4FC3F7, 0xF48FB1, 0xFFD166, 0xFF8A65, 0x80CBC4]
        var colors: [String: Int] = [:]
        var used = 0
        for star in data.stars where colors[star.name] == nil {
            var group = [star.name]
            var seen: Set<String> = [star.name]
            var head = 0
            while head < group.count {
                let now = group[head]
                head += 1
                for link in data.links where link.count >= 2 && (link.a == now || link.b == now) {
                    let next = link.a == now ? link.b : link.a
                    if seen.insert(next).inserted { group.append(next) }
                }
            }
            // A star on its own stays grey
            let color = group.count > 1 ? palette[used % palette.count] : 0x9A9DC0
            if group.count > 1 { used += 1 }
            for name in group { colors[name] = color }
        }
        return colors
    }

    func recap() -> String {
        guard let day = today(), let top = day.plays.max(by: { $0.value < $1.value }) else {
            return "No songs yet today."
        }
        let fresh = data.stars.filter { Calendar.current.isDateInToday($0.firstSeen) }.count
        return "\(day.songs) songs, \(fresh) new artists\nMost played:\n\(top.key)"
    }

    // An artist you liked (3+ plays) but haven't played for some days
    func forgotten(days: Double) -> String? {
        let limit = Date().addingTimeInterval(-days * 86400)
        return data.stars
            .filter { $0.plays >= 3 && ($0.lastSeen ?? $0.firstSeen) <= limit }
            .min { ($0.lastSeen ?? $0.firstSeen) < ($1.lastSeen ?? $1.firstSeen) }?.name
    }

    // Stars push each other apart, lines pull them together
    func move() {
        guard window_?.isVisible == true else { return }
        var push = [(x: Double, y: Double)](repeating: (0, 0), count: data.stars.count)
        var index: [String: Int] = [:]
        for (i, star) in data.stars.enumerated() { index[star.name] = i }

        let shown = visible
        for i in data.stars.indices where shown.contains(data.stars[i].name) {
            for j in data.stars.indices where i != j && shown.contains(data.stars[j].name) {
                let dx = data.stars[i].x - data.stars[j].x
                let dy = data.stars[i].y - data.stars[j].y
                let d = max(hypot(dx, dy), 20)
                push[i].x += dx / d * 3000 / (d * d)
                push[i].y += dy / d * 3000 / (d * d)
            }
            push[i].x += (340 - data.stars[i].x) * 0.002
            push[i].y += (230 - data.stars[i].y) * 0.003
        }
        for link in data.links where shown.contains(link.a) && shown.contains(link.b) {
            guard let i = index[link.a], let j = index[link.b] else { continue }
            let dx = data.stars[j].x - data.stars[i].x
            let dy = data.stars[j].y - data.stars[i].y
            let d = max(hypot(dx, dy), 1)
            let pull = (d - 130) * 0.005
            push[i].x += dx / d * pull
            push[i].y += dy / d * pull
            push[j].x -= dx / d * pull
            push[j].y -= dy / d * pull
        }
        for i in data.stars.indices {
            data.stars[i].x = max(50, min(630, data.stars[i].x + max(-2, min(2, push[i].x))))
            data.stars[i].y = max(50, min(380, data.stars[i].y + max(-2, min(2, push[i].y))))
        }
        needsDisplay = true
    }

    func spot(_ i: Int) -> NSPoint {
        let t = Date().timeIntervalSinceReferenceDate * 0.8 + Double(i)
        return P(CGFloat(data.stars[i].x + sin(t) * 3), CGFloat(data.stars[i].y + cos(t) * 3))
    }

    func radius(_ star: Star) -> CGFloat {
        CGFloat(min(36, 14 + 4 * sqrt(Double(star.plays))))
    }

    func write(_ text: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 12,
               color: Int = 0xE8E8FF, centre: Bool = false) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size), .foregroundColor: rgb(color)
        ]
        let width = (text as NSString).size(withAttributes: attributes).width
        (text as NSString).draw(at: P(centre ? x - width / 2 : x, y), withAttributes: attributes)
    }

    override func draw(_ dirtyRect: NSRect) {
        rgb(0x12132B).setFill()
        bounds.fill()
        let time = Date().timeIntervalSinceReferenceDate
        for n in 0..<60 {
            let glow = 0.25 + 0.2 * sin(time * 2 + Double(n))
            rgb(0xFFFFFF).withAlphaComponent(CGFloat(glow)).setFill()
            oval(CGFloat((n * 137) % 680), CGFloat((n * 89) % 400), 1.2, 1.2).fill()
        }

        var index: [String: Int] = [:]
        for (i, star) in data.stars.enumerated() { index[star.name] = i }

        let shown = visible
        let steps = route
        for link in data.links where shown.contains(link.a) && shown.contains(link.b) {
            guard let i = index[link.a], let j = index[link.b] else { continue }
            var onRoute = false
            if let x = steps.firstIndex(of: link.a), let y = steps.firstIndex(of: link.b) { onRoute = abs(x - y) == 1 }
            // Weak lines appear only for the star you clicked
            let picked = link.a == selected || link.b == selected
            let jump = (link.a == previous && link.b == current) || (link.b == previous && link.a == current)
            if !jump && !picked && !onRoute && link.count < 2 { continue }
            let line = path { p in p.move(to: spot(i)); p.line(to: spot(j)) }
            if jump { line.setLineDash([7, 6], count: 2, phase: 0) }
            line.ink(onRoute ? 0xFFD700 : (jump ? 0x1DB954 : 0x7C7FD0), onRoute ? 6 : min(8, 1 + CGFloat(link.count)))
        }

        let colors = clusterColors
        for (i, star) in data.stars.enumerated() where shown.contains(star.name) {
            let c = spot(i)
            var r = radius(star)
            let fresh = star.name == newStar && Date() < newUntil
            if fresh || star.name == current {
                let beat = CGFloat(sin(Date().timeIntervalSinceReferenceDate * 5))
                rgb(fresh ? 0x1DB954 : 0xFFFFFF).withAlphaComponent(0.22).setFill()
                oval(c.x, c.y, r + 10 + beat * 4, r + 10 + beat * 4).fill()
            }
            if star.name == selected { r += 2 }
            coverStar(star.art, c, r, fresh ? 0x1DB954 : colors[star.name] ?? 0x9A9DC0)
            write(star.name, c.x, c.y + r + 3, centre: true)
        }

        if let a = previous, let b = current, let i = index[a], let j = index[b] {
            shootingStar(spot(i), spot(j), Date().timeIntervalSince(shotAt) / 1.2)
        }

        if data.stars.isEmpty {
            write("Play something on Spotify to light the first star.", 340, 210, size: 14, centre: true)
        }

        let today = data.stars.filter { Calendar.current.isDateInToday($0.firstSeen) }.count
        let now = lastTrack.components(separatedBy: "\n").first ?? ""
        box(16, 404, 648, 44, 12).paint(0x1E2042)
        write(now.isEmpty ? "Waiting for a song" : "Now playing: \(now)", 30, 409, size: 13)
        write("\(today) new artists today. Click one star for its tree, two for a path.", 30, 428, color: 0xA5A8D6)

        if target == nil {
            drawTree()
        } else {
            let text = steps.isEmpty ? "No path between these two yet" : steps.joined(separator: " → ")
            write(text, 340, 12, size: 13, color: 0xFFD700, centre: true)
        }
    }

    // The clicked artist's albums and songs
    func drawTree() {
        guard let star = data.stars.first(where: { $0.name == selected }) else { return }
        var lines = [star.name]
        let albums = star.albums.keys.sorted()
        for (i, album) in albums.enumerated() {
            let lastAlbum = i == albums.count - 1
            lines.append((lastAlbum ? "└─ " : "├─ ") + album)
            let songs = (star.albums[album] ?? [:]).sorted { $0.key < $1.key }
            for (j, song) in songs.enumerated() {
                let branch = j == songs.count - 1 ? "└─ " : "├─ "
                lines.append((lastAlbum ? "    " : "│   ") + branch + "\(song.key) ×\(song.value)")
            }
        }
        if lines.count > 20 { lines = Array(lines.prefix(19)) + ["…and more"] }

        box(390, 16, 274, CGFloat(lines.count) * 17 + 20, 12).paint(0x1E2042)
        for (i, line) in lines.enumerated() {
            let short = line.count > 36 ? String(line.prefix(35)) + "…" : line
            write(short, 404, 26 + CGFloat(i) * 17)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let mouse = convert(event.locationInWindow, from: nil)
        let shown = visible
        let hit = data.stars.indices.first {
            if !shown.contains(data.stars[$0].name) { return false }
            let c = spot($0)
            return hypot(mouse.x - c.x, mouse.y - c.y) <= radius(data.stars[$0]) + 4
        }.map { data.stars[$0].name }
        if let name = hit, selected != nil, target == nil, name != selected {
            target = name
        } else {
            selected = hit == selected ? nil : hit
            target = nil
        }
        needsDisplay = true
    }
}

// A small see-through sky on the desktop: this artist and the ones linked to it
class MiniSky: NSView {
    lazy var card: NSPanel = {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 180),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        // Just above the desktop icons, so every app window covers it
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.contentView = self
        return p
    }()

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var flight: Timer?

    var scale: CGFloat {
        let saved = UserDefaults.standard.double(forKey: "miniScale")
        return saved > 0 ? CGFloat(saved) : 1
    }
    var sizeName: String { scale < 1 ? "Small" : (scale > 1 ? "Large" : "Medium") }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        setBoundsSize(NSSize(width: 260, height: 180))
    }

    func animate() {
        flight?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] t in
            self?.needsDisplay = true
            if Date().timeIntervalSince(skyView.shotAt) > 1.3 { t.invalidate() }
        }
        RunLoop.main.add(timer, forMode: .common)
        flight = timer
    }

    // Stays at the top left of the desktop
    func place() {
        guard !UserDefaults.standard.bool(forKey: "miniOff"), UserDefaults.standard.bool(forKey: "wallOff"),
              let area = NSScreen.main?.visibleFrame else {
            card.orderOut(nil)
            return
        }
        card.setContentSize(NSSize(width: 260 * scale, height: 180 * scale))
        card.setFrameOrigin(P(area.minX + 20, area.maxY - 180 * scale - 20))
        card.orderFrontRegardless()
        needsDisplay = true
    }

    func star(_ name: String, _ at: NSPoint, _ r: CGFloat, _ color: Int) {
        coverStar(skyView.data.stars.first { $0.name == name }?.art, at, r, color)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: rgb(0xE8E8FF)
        ]
        let short = name.count > 16 ? String(name.prefix(15)) + "…" : name
        let width = (short as NSString).size(withAttributes: attributes).width
        box(at.x - width / 2 - 5, at.y + r + 2, width + 10, 16, 8).paint(0x12132B)
        (short as NSString).draw(at: P(at.x - width / 2, at.y + r + 3), withAttributes: attributes)
    }

    override func draw(_ dirtyRect: NSRect) {
        // Before any song plays, show your most played artist
        guard let now = skyView.current ?? skyView.data.stars.max(by: { $0.plays < $1.plays })?.name else {
            box(20, 70, 220, 30, 15).paint(0x12132B)
            ("Play a song on Spotify ✦" as NSString).draw(at: P(55, 78), withAttributes: [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: rgb(0xE8E8FF)])
            return
        }
        let linked = skyView.data.links
            .filter { $0.a == now || $0.b == now }
            .sorted { $0.count > $1.count }
            .map { $0.a == now ? $0.b : $0.a }
        var names = Array(linked.prefix(3))
        if let last = skyView.previous, !names.contains(last) { names = [last] + names.prefix(2) }

        let centre = P(130, 76)
        let spots = [P(50, 36), P(212, 40), P(130, 140)]
        for (name, at) in zip(names, spots) {
            let line = path { p in p.move(to: centre); p.line(to: at) }
            let jump = name == skyView.previous
            if jump { line.setLineDash([5, 4], count: 2, phase: 0) }
            line.ink(jump ? 0x1DB954 : 0x7C7FD0, 2)
        }
        let colors = skyView.clusterColors
        for (name, at) in zip(names, spots) { star(name, at, 14, colors[name] ?? 0x9A9DC0) }
        star(now, centre, 22, 0x1DB954)
        if let last = skyView.previous, let i = names.firstIndex(of: last), i < spots.count {
            shootingStar(spots[i], centre, Date().timeIntervalSince(skyView.shotAt) / 1.2)
        }
    }

    // Click it to open the full sky
    override func mouseDown(with event: NSEvent) {
        skyView.show(activate: true)
    }
}

let miniSky = MiniSky(frame: NSRect(x: 0, y: 0, width: 260, height: 180))
let skyView = SkyView(frame: NSRect(x: 0, y: 0, width: 680, height: 460))

extension MascotView {
    @objc func openSky() { skyView.show(activate: true) }
    @objc func resetSky() {
        let alert = NSAlert()
        alert.messageText = "Reset your music sky?"
        alert.informativeText = "All stars and lines are cleared. A backup is kept."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Reset")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return }

        let backup = skyFolder + "/sky-backup.json"
        if !skyView.data.stars.isEmpty {
            try? FileManager.default.removeItem(atPath: backup)
            try? FileManager.default.copyItem(atPath: skyFile, toPath: backup)
        }
        skyView.data = SkyData()
        skyView.current = nil
        skyView.previous = nil
        skyView.selected = nil
        skyView.target = nil
        skyView.newStar = nil
        skyView.save()
        skyView.needsDisplay = true
        miniSky.needsDisplay = true
        say("Fresh sky!", .cheer)
    }
    @objc func showRecap() { say(skyView.recap(), .wave, seconds: 12) }
    @objc func rediscover() {
        if let name = skyView.forgotten(days: 0) {
            say("Missing someone?\nPlay\n\(name)", .wave, seconds: 10)
        } else {
            say("Play some artists\n3 times first.", .wave)
        }
    }

    // Night recap after 9 pm, and one rediscover nudge a day
    func skyNudges() {
        let saved = UserDefaults.standard
        let today = Calendar.current.startOfDay(for: Date())
        if Calendar.current.component(.hour, from: Date()) >= 21 && skyView.today() != nil
            && saved.object(forKey: "recapDay") as? Date != today {
            saved.set(today, forKey: "recapDay")
            say(skyView.recap(), .wave, seconds: 15)
        } else if saved.object(forKey: "nudgeDay") as? Date != today,
                  let name = skyView.forgotten(days: 14) {
            saved.set(today, forKey: "nudgeDay")
            say("Long time!\nPlay\n\(name)?", .wave, seconds: 15)
        }
    }
    // Small, medium, large, then small again
    @objc func resizeMiniSky() {
        let next: Double = miniSky.scale < 1 ? 1 : (miniSky.scale > 1 ? 0.7 : 1.5)
        UserDefaults.standard.set(next, forKey: "miniScale")
        miniSky.place()
    }
    @objc func toggleMiniSky() {
        let off = UserDefaults.standard.bool(forKey: "miniOff")
        UserDefaults.standard.set(!off, forKey: "miniOff")
        miniSky.place()
    }
}
