import AppKit
import AudioToolbox
import AVFoundation
import CoreAudio
import IOKit.ps

extension MascotView {
    // MARK: Drawing

    func drawBubble() {
        if Date() > messageEnds || message.isEmpty { return }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineSpacing = 2
        let base = NSFont.systemFont(ofSize: 13, weight: .medium)
        let font = base.fontDescriptor.withDesign(.rounded)
            .flatMap { NSFont(descriptor: $0, size: 13) } ?? base
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: rgb(0x1F2430),
            .paragraphStyle: style
        ]
        let text = message as NSString
        let size = text.boundingRect(with: NSSize(width: 212, height: 76),
                                     options: .usesLineFragmentOrigin,
                                     attributes: attributes).size
        let width = max(ceil(size.width) + 28, 70)
        let height = min(ceil(size.height), 76) + 18
        let area = NSRect(x: 130 - width / 2, y: 104 - height, width: width, height: height)

        // Rounded bubble with a small tail and a soft shadow
        let bubble = box(area.minX, area.minY, width, height, 14)
        let tail = path { p in
            p.move(to: P(121, 103)); p.line(to: P(130, 113)); p.line(to: P(139, 103)); p.close()
        }
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 6
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.set()
        bubble.paint(0xFFFDF8)
        tail.paint(0xFFFDF8)
        NSGraphicsContext.restoreGraphicsState()
        bubble.ink(0x4C8DFF, 1.5)
        rgb(0xFFFDF8).setFill()
        box(122, 101, 16, 4, 0).fill()
        tail.paint(0xFFFDF8)
        text.draw(with: NSRect(x: area.minX + 14, y: area.minY + 9, width: width - 28, height: height - 18),
                  options: .usesLineFragmentOrigin, attributes: attributes)
    }

    func drawArm(from shoulder: NSPoint, to hand: NSPoint, side: CGFloat) {
        let elbow = P((shoulder.x + hand.x) / 2 + side * 16, (shoulder.y + hand.y) / 2 + 6)
        path { p in p.move(to: shoulder); p.quad(hand, elbow) }.ink(topColor, 24)
        oval(hand.x, hand.y, 13, 13).paint(0xD99B72)
    }

    // Back view: sitting on the bench, eating popcorn
    func drawFromBehind(_ now: Double) {
        // Legs and heels under the seat
        for x in [CGFloat(306), CGFloat(344)] {
            box(x, 350, 30, 30, 8).paint(isNight ? 0x8FA6D9 : 0xA9ABAE)
            oval(x + 15, 378, 20, 10).paint(0xFFFFFF)
        }

        NSGraphicsContext.saveGraphicsState()
        let down = NSAffineTransform()
        down.translateX(by: 0, yBy: 18 + CGFloat(sin(now * 1.8 * energy)) * 2)
        down.concat()

        // Back of the coat
        path { p in
            p.move(to: P(298, 236)); p.quad(P(382, 236), P(340, 224))
            p.line(to: P(394, 340)); p.line(to: P(286, 340)); p.close()
        }.paint(topColor)

        // Back of the head
        box(322, 214, 36, 30, 10).paint(0xD99B72)
        oval(340, 150, 92, 88).paint(0x1F1A18)

        // Headphones
        path { p in
            p.move(to: P(250, 140))
            p.curve(to: P(340, 40), controlPoint1: P(251, 75), controlPoint2: P(281, 41))
            p.curve(to: P(430, 140), controlPoint1: P(399, 41), controlPoint2: P(429, 75))
        }.ink(0x3A3A3D, 10)
        box(232, 132, 30, 58, 14).paint(0x3A3A3D)
        box(418, 132, 30, 58, 14).paint(0x3A3A3D)

        if festive {
            path { p in
                p.move(to: P(270, 78)); p.quad(P(420, 30), P(330, -40))
                p.quad(P(408, 80), P(390, 50)); p.close()
            }.paint(0xD64541)
            box(266, 68, 148, 22, 11).paint(0xFFFFFF)
            oval(422, 32, 15, 15).paint(0xFFFFFF)
        }
        NSGraphicsContext.restoreGraphicsState()

        // Bench back and seat, between you and him
        box(258, 280, 10, 80, 4).paint(0x6B4226)
        box(412, 280, 10, 80, 4).paint(0x6B4226)
        box(244, 292, 192, 18, 6).paint(0xA86F3E)
        box(236, 350, 208, 18, 6).paint(0xA86F3E)

        // Popcorn beside him, with a hand that goes up to eat
        box(394, 310, 46, 40, 6).paint(0xD64541)
        box(405, 310, 7, 40, 0).paint(0xFFFFFF)
        box(423, 310, 7, 40, 0).paint(0xFFFFFF)
        for x in [400, 411, 423, 434] as [CGFloat] {
            oval(x, 308, 8, 7).paint(0xF7E3A1)
        }
        let eating = now.truncatingRemainder(dividingBy: 2.4) < 0.9
        let hand = eating ? P(422, 224) : P(416, 300)
        drawArm(from: P(378, 270), to: hand, side: 1)
    }

    override func draw(_ dirtyRect: NSRect) {
        drawBubble()

        let now = Date().timeIntervalSinceReferenceDate
        var lift: CGFloat = 0
        let hop = Date().timeIntervalSince(hopStart) / 0.5
        if hop >= 0 && hop < 1 { lift = CGFloat(sin(hop * Double.pi)) * 18 }
        else if music && !falling { lift = CGFloat(abs(sin(now * 7))) * 18 }

        if seated { lift = 0 }

        let transform = NSAffineTransform()
        transform.translateX(by: 76, yBy: 132 - lift)
        transform.scale(by: 0.45)
        transform.translateX(by: -220, yBy: -24)
        transform.translateX(by: 340, yBy: 386)
        transform.scaleX(by: 1 + squash, yBy: 1 - squash)
        transform.translateX(by: -340, yBy: -386)
        transform.concat()

        // Watching a video: turn around to face the screen
        if watching == .video && mood == .idle && !typing {
            drawFromBehind(now)
            return
        }

        // Bench, drawn behind the body
        if seated {
            box(258, 270, 10, 90, 4).paint(0x6B4226)
            box(412, 270, 10, 90, 4).paint(0x6B4226)
            box(244, 282, 192, 18, 6).paint(0xA86F3E)
            box(236, 350, 208, 18, 6).paint(0xA86F3E)
            box(250, 366, 12, 22, 3).paint(0x6B4226)
            box(418, 366, 12, 22, 3).paint(0x6B4226)
        }

        // Legs and sneakers
        let step: CGFloat = (walking && mood == .idle) ? CGFloat(sin(now * 9)) * 7 : 0
        let standing: [(CGFloat, CGFloat)] = seated ? [] : [(306, min(step, 0)), (344, min(-step, 0))]
        for (x, dy) in standing {
            box(x, 312, 30, 62 + dy, 8).paint(isNight ? 0x8FA6D9 : 0xA9ABAE)
            let shoe = oval(x == 306 ? 314 : 366, 374 + dy, 27, 12)
            shoe.paint(0xFFFFFF)
            shoe.ink(0xB4B2A9, 2)
        }

        // Lower the upper body onto the seat
        if seated {
            let down = NSAffineTransform()
            down.translateX(by: 0, yBy: 18)
            down.concat()
        }

        // Breathing: the upper body rises and falls
        let breath = CGFloat(sin(now * 1.8 * energy)) * 2.5
        NSGraphicsContext.saveGraphicsState()
        let chest = NSAffineTransform()
        chest.translateX(by: 0, yBy: breath)
        chest.concat()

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
        box(352, 304, 28, 5, 2).paint(0x2C2C2A)
        if isNight {
            for dot in [P(308, 262), P(372, 266), P(302, 300), P(378, 308), P(314, 326), P(366, 330)] {
                oval(dot.x, dot.y, 4, 4).paint(0xF2D36B)
            }
        }

        // The head leans towards the cursor
        NSGraphicsContext.saveGraphicsState()
        let tilt = NSAffineTransform()
        tilt.translateX(by: 340 + look.x * 0.6, yBy: 240 + breath * 0.4)
        tilt.rotate(byDegrees: look.x * 0.7)
        tilt.translateX(by: -340, yBy: -240)
        tilt.concat()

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
        } else if habit == .yawn {
            oval(340, 212, 17, 21).paint(0x7A2E2E)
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

        // Eyes: random blinks, closed when asleep or yawning
        let closed = mood == .sleep || habit == .yawn || isBlinking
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

        NSGraphicsContext.restoreGraphicsState() // head

        if typing {
            box(296, 290, 88, 40, 6).paint(0xC9CBD0)
            box(284, 328, 112, 10, 4).paint(0x9A9DA3)
            oval(340, 310, 6, 6).paint(0xFFFFFF)
        }

        if watching == .video && !typing {
            box(314, 296, 52, 44, 6).paint(0xD64541)
            box(326, 296, 8, 44, 0).paint(0xFFFFFF)
            box(346, 296, 8, 44, 0).paint(0xFFFFFF)
            for x in [320, 332, 346, 360] as [CGFloat] {
                oval(x, 294, 9, 8).paint(0xF7E3A1)
            }
        }

        drawArm(from: P(298, 248), to: leftHand, side: -1)
        drawArm(from: P(382, 248), to: rightHand, side: 1)
        NSGraphicsContext.restoreGraphicsState() // breathing

        // Bent legs, in front of the coat
        if seated {
            for x in [CGFloat(302), CGFloat(344)] {
                let swing = CGFloat(sin(now * 2.2 * energy + (x == 302 ? 0 : Double.pi))) * 5
                box(x + swing / 2, 330, 34, 30, 12).paint(isNight ? 0x8FA6D9 : 0xA9ABAE)
                let shoe = oval((x == 302 ? 314 : 366) + swing, 357 - abs(swing) / 2, 27, 12)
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
}
