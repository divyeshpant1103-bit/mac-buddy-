import AppKit
import AudioToolbox
import AVFoundation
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
