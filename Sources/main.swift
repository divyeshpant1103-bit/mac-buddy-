import AppKit
import AudioToolbox
import AVFoundation
import CoreAudio
import IOKit.ps

// MARK: - App icon
// "mascot --icon <folder>" draws the icon images and quits (used by build.sh)
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--icon" {
    let view = MascotView(frame: NSRect(x: 0, y: 0, width: 260, height: 300))
    let head = NSRect(x: 72, y: 132, width: 116, height: 116)
    for size in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let pixels = size * scale
            guard let image = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
            image.size = head.size
            view.cacheDisplay(in: head, to: image)
            let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
            let file = URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent(name)
            try? image.representation(using: .png, properties: [:])?.write(to: file)
        }
    }
    exit(0)
}

// MARK: - Start the app

try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

// Only one mascot at a time
let lock = open(folder + "/.lock", O_CREAT | O_RDWR, 0o644)
if lock >= 0 && flock(lock, LOCK_EX | LOCK_NB) != 0 { exit(0) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

// A hidden menu so Cmd+C, Cmd+V and Cmd+A work in our windows
let mainMenu = NSMenu()
let editItem = NSMenuItem()
let editMenu = NSMenu(title: "Edit")
editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
editItem.submenu = editMenu
mainMenu.addItem(editItem)
app.mainMenu = mainMenu

let screen = NSScreen.main!.visibleFrame
let frame = NSRect(x: screen.maxX - 260, y: screen.minY, width: 260, height: 300)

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
    let centre = NSPoint(x: spot.x + 130, y: spot.y + 90)
    if NSScreen.screens.contains(where: { $0.frame.contains(centre) }) {
        panel.setFrameOrigin(spot)
    }
}
panel.orderFrontRegardless()
mascot.greet()
miniSky.place()
wallView.update()

let timer = Timer(timeInterval: 1.0 / 30.0, target: mascot,
                  selector: #selector(MascotView.tick), userInfo: nil, repeats: true)
RunLoop.main.add(timer, forMode: .common)

app.run()
