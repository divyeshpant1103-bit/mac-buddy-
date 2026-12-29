import AppKit
import AudioToolbox
import AVFoundation
import CoreAudio
import IOKit.ps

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

enum Habit: CaseIterable { case none, glasses, scratch, stretch, yawn }

enum Watching { case none, video, song }

enum Mood { case idle, wave, cheer, worried, sleep, listen }
