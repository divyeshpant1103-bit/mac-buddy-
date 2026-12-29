import AppKit
import AudioToolbox
import AVFoundation
import CoreAudio
import IOKit.ps

extension MascotView {
    // Random blinks and small habits
    func live() {
        let now = Date()
        if now.timeIntervalSince(blinkStarts) > 0.15 {
            // Sometimes a quick second blink, otherwise a random pause
            let gap = Int.random(in: 0..<6) == 0 ? 0.15 : Double.random(in: 2...6)
            blinkStarts = now.addingTimeInterval(gap)
        }

        let calm = mood == .idle && !typing && !music && !falling && !walking
        if !calm {
            habit = .none
        } else if habit != .none && now > habitEnds {
            habit = .none
        } else if habit == .none && now > nextHabit {
            var choices: [Habit] = [.glasses, .scratch, .stretch, .yawn]
            if energy < 1 { choices += [.yawn, .yawn] }
            habit = choices.randomElement() ?? .glasses
            habitEnds = now.addingTimeInterval(2.2)
            nextHabit = now.addingTimeInterval(Double.random(in: 10...22))
        }

        // Squash a little when a hop lands, then recover
        let hopTime = now.timeIntervalSince(hopStart)
        let hopping = hopTime >= 0 && hopTime < 0.5
        if wasHopping && !hopping { squash = 0.1 }
        wasHopping = hopping
        squash *= 0.82
    }

    // A springy move: overshoots a little, then settles
    func spring(_ point: inout NSPoint, _ speed: inout NSPoint, to goal: NSPoint) {
        speed.x = (speed.x + (goal.x - point.x) * 0.2) * 0.62
        speed.y = (speed.y + (goal.y - point.y) * 0.2) * 0.62
        point.x += speed.x
        point.y += speed.y
    }
}
