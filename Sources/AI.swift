import AppKit
import AudioToolbox
import AVFoundation
import CoreAudio
import IOKit.ps

extension MascotView {
    // Typed question
    @objc func askAI() {
        if waitingForAI { say("Still thinking…", .idle); return }
        if apiKey.isEmpty { say("Add your API key to\n~/.mascot_key first.", .worried, seconds: 8); return }
        guard let answers = ask("Ask me anything", ["Your question"]), !answers[0].isEmpty else { return }
        send([["text": answers[0]]], title: "Q: " + answers[0])
    }

    // Sends the last compiler output for a plain explanation
    func explainError() {
        if waitingForAI { return }
        let log = (try? String(contentsOfFile: folder + "/error.txt", encoding: .utf8)) ?? ""
        if log.isEmpty { return }
        let prompt = "My C++ build failed. Explain the first error in plain words and how to fix it.\n\n"
                   + String(log.prefix(4000))
        send([["text": prompt]], title: "Build error help")
    }

    // Hold Control + Option to talk, release to send
    func checkTalkKey() {
        let held = NSEvent.modifierFlags.contains([.control, .option])
        if !held {
            holdStart = nil
            needRelease = false
            if recorder != nil { stopRecording() }
            return
        }
        if holdStart == nil { holdStart = Date() }
        if let active = recorder {
            if active.currentTime > 30 { needRelease = true; stopRecording() }
        } else if !needRelease && !waitingForAI && Date().timeIntervalSince(holdStart!) > 0.4 {
            startRecording()
        }
    }

    func startRecording() {
        if apiKey.isEmpty { needRelease = true; say("Add your API key first.", .worried); return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            break
        case .notDetermined:
            needRelease = true
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            return
        default:
            needRelease = true
            say("Allow the microphone in\nSystem Settings first.", .worried)
            return
        }
        speaker.stopSpeaking(at: .immediate)
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16
        ]
        recorder = try? AVAudioRecorder(url: recording, settings: settings)
        if recorder?.record() == true {
            say("Listening…", .listen, seconds: 31)
        } else {
            recorder = nil
            needRelease = true
            say("I couldn't use the mic.", .worried)
        }
    }

    func stopRecording() {
        let length = recorder?.currentTime ?? 0
        recorder?.stop()
        recorder = nil
        defer { try? FileManager.default.removeItem(at: recording) }
        guard length > 0.6, let audio = try? Data(contentsOf: recording) else {
            say("Hold the keys a bit longer.", .idle, seconds: 3)
            return
        }
        send([["inline_data": ["mime_type": "audio/wav", "data": audio.base64EncodedString()]],
              ["text": "Answer what I asked in this recording, in under 60 words."]],
             title: "Voice question", aloud: true)
    }

    // Calls Google's Gemini API
    func send(_ parts: [[String: Any]], title: String, aloud: Bool = false) {
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:generateContent")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        let body: [String: Any] = [
            "system_instruction": ["parts": [["text": "You are a study buddy for a computer science student who codes in C++. Answer briefly in plain text without Markdown."]]],
            "contents": [["parts": parts]]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        waitingForAI = true
        say("Thinking…", .idle, seconds: 90)
        URLSession.shared.dataTask(with: request) { data, _, error in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let candidates = json?["candidates"] as? [[String: Any]]
            let content = candidates?.first?["content"] as? [String: Any]
            let replies = content?["parts"] as? [[String: Any]] ?? []
            var answer = replies.compactMap { $0["text"] as? String }.joined()
            let failed = answer.isEmpty
            if failed {
                let failure = json?["error"] as? [String: Any]
                answer = "Sorry, that didn't work.\n\n" + (failure?["message"] as? String
                    ?? error?.localizedDescription ?? "No answer came back.")
            }
            DispatchQueue.main.async {
                self.waitingForAI = false
                self.say(failed ? "Something went wrong." : "Here you go!",
                         failed ? .worried : .cheer, seconds: 3)
                self.show(answer, for: title)
                if aloud && !failed { self.speaker.speak(AVSpeechUtterance(string: answer)) }
            }
        }.resume()
    }

    // A scrollable window for the answer
    func show(_ answer: String, for question: String) {
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 480, height: 360)
        if let text = scroll.documentView as? NSTextView {
            text.string = "\(question)\n\n\(answer)"
            text.isEditable = false
            text.font = NSFont.systemFont(ofSize: 14)
            text.textContainerInset = NSSize(width: 12, height: 12)
        }
        let box = NSWindow(contentRect: scroll.frame,
                           styleMask: [.titled, .closable, .resizable],
                           backing: .buffered, defer: false)
        box.title = "Your buddy says"
        box.isReleasedWhenClosed = false
        box.contentView = scroll
        box.center()
        answerWindow?.close()
        answerWindow = box
        NSApp.activate(ignoringOtherApps: true)
        box.makeKeyAndOrderFront(nil)
    }
}
