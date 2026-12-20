import AVFoundation
import Foundation
import Speech

/// "Hey Skybot": while the setting is on, the microphone stays open and Apple's
/// speech recognizer listens on this Mac only (`requiresOnDeviceRecognition`).
/// No sound leaves the Mac. When it hears the name, the words said after it
/// become a request, sent like a typed one.
public enum WakePhrase {
    /// "Skybot" as the recognizer may write it: "Skybot", "Sky bot", "Sky-bot",
    /// "Skype bot", plural or possessive.
    static let name = try! NSRegularExpression(pattern: #"\bsky(?:pe)?[\s-]?bot(?:s|'s)?\b"#, options: [.caseInsensitive])

    /// Words that only stop the task in progress.
    static let stopWords: Set<String> = ["stop", "stop it", "stop that", "cancel", "cancel it", "never mind", "nevermind", "halt"]

    /// The words after the last "Skybot", without leading or trailing
    /// punctuation. nil: the name was not said. "": said, no request yet.
    public static func command(in transcript: String) -> String? {
        let ns = transcript as NSString
        guard let last = name.matches(in: transcript, range: NSRange(location: 0, length: ns.length)).last else { return nil }
        let rest = ns.substring(from: last.range.location + last.range.length)
        return rest.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
    }

    /// "Hey Skybot, stop": stop the task, send nothing.
    public static func isStop(_ command: String) -> Bool {
        let words = command.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        return stopWords.contains(words.joined(separator: " "))
    }
}

/// When a request is complete. Pure and clock-injected, so tests need no
/// microphone. Feed it every transcript the recognizer reports and call
/// `tick` a few times a second.
public struct WakeTracker: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case none
        /// The name was just heard: show Listening.
        case heard
        /// The request after the name, complete.
        case command(String)
        /// The name, then nothing for `wait` seconds.
        case gaveUp
    }

    /// Quiet after the last new word that ends the request.
    public var settle: TimeInterval = 1.0  // Skybot: snappier; still covers a normal pause between words
    /// After the name alone, how long to wait for the request.
    public var wait: TimeInterval = 8
    public private(set) var heard = false
    private var command = ""
    private var lastChange: TimeInterval = 0
    private var heardAt: TimeInterval = 0

    public init() {}

    public mutating func transcript(_ text: String, now: TimeInterval) -> Event {
        guard let c = WakePhrase.command(in: text) else {
            // "Hey Skybot" ... pause ... "open Safari": the recognizer may start a
            // new run without the name, so after the name these words are the request.
            if heard { update(text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)), now: now) }
            return .none
        }
        if !heard {
            heard = true
            heardAt = now
            command = c
            lastChange = now
            return .heard
        }
        update(c, now: now)
        return .none
    }

    private mutating func update(_ c: String, now: TimeInterval) {
        guard c != command else { return }
        command = c
        lastChange = now
    }

    /// The recognizer finished this stretch of speech: a request is complete now.
    public mutating func final(_ text: String, now: TimeInterval) -> Event {
        let first = transcript(text, now: now)
        guard heard, !command.isEmpty else { return first }
        let c = command
        reset()
        return .command(c)
    }

    public mutating func tick(now: TimeInterval) -> Event {
        guard heard else { return .none }
        if !command.isEmpty, now - lastChange >= settle {
            let c = command
            reset()
            return .command(c)
        }
        if command.isEmpty, now - heardAt >= wait {
            reset()
            return .gaveUp
        }
        return .none
    }

    public mutating func reset() {
        heard = false
        command = ""
    }
}

/// The microphone and the on-device recognizer. Main thread only, except the
/// audio tap. A recognition run is restarted after each request and every
/// `refresh` seconds without the name, so it never grows long.
public final class WakeListener {
    public var onHeard: (() -> Void)?
    public var onCommand: ((String) -> Void)?
    public var onGaveUp: (() -> Void)?
    /// Why it could not listen, in plain words. It stops itself first.
    public var onProblem: ((String) -> Void)?
    /// Core Audio device to open; nil = the system default input.
    public var deviceID: UInt32?
    /// True while Skybot's own voice plays: what the mic hears then is not the user.
    public var ownSpeech: () -> Bool = { false }
    public private(set) var running = false

    static let refresh: TimeInterval = 50

    private let engine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private let current = RequestBox()
    private var tracker = WakeTracker()
    private var timer: Timer?
    private var startedAt: TimeInterval = 0
    private var generation = 0
    /// Skybot spoke during this run: its words are in the transcript, so start clean after.
    private var spokeAt: TimeInterval?
    /// Runs that failed within a few seconds, in a row.
    private var quickFailures = 0

    public init() {}

    private static func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Opens the microphone and starts listening, or calls `onProblem`.
    public func start(locale: Locale) async {
        guard !running else { return }
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)  // macOS lists the app only after it asks
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            return problem("Hey Skybot needs the microphone. Allow it in System Settings > Privacy & Security > Microphone.")
        }
        guard await AppleOnDeviceSpeech().authorize() else {
            return problem("Hey Skybot needs Speech Recognition. Allow it in System Settings > Privacy & Security > Speech Recognition.")
        }
        guard let r = SFSpeechRecognizer(locale: locale), r.supportsOnDeviceRecognition else {
            return problem("This Mac cannot recognize \(locale.identifier) speech on device, so Hey Skybot stays off. Nothing is sent to Apple's servers instead.")
        }
        recognizer = r
        let input = engine.inputNode
        if var id = deviceID, let unit = input.audioUnit {
            _ = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                     &id, UInt32(MemoryLayout<UInt32>.size))
        }
        let fmt = MicStreamer.tapFormat(hardware: input.inputFormat(forBus: 0), node: input.outputFormat(forBus: 0))
        let box = current
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, _ in box.append(buf) }
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)  // a tap left in place breaks the next start
            return problem("The microphone could not start, so Hey Skybot is off.")
        }
        running = true
        beginRun()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
    }

    public func stop() {
        guard running else { return }
        running = false
        timer?.invalidate()
        timer = nil
        endRun()
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        tracker.reset()
    }

    private func problem(_ why: String) {
        stop()
        onProblem?(why)
    }

    /// A new recognition run. Only on device; never a server request.
    private func beginRun() {
        guard running, let recognizer else { return }
        endRun()
        generation &+= 1
        let gen = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.contextualStrings = ["Skybot", "Hey Skybot"]
        current.set(request)
        startedAt = Self.now()
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            DispatchQueue.main.async {
                guard let self, self.running, self.generation == gen else { return }
                if let text, !self.hearingOwnVoice() {
                    let now = Self.now()
                    self.handle(isFinal ? self.tracker.final(text, now: now) : self.tracker.transcript(text, now: now))
                }
                if isFinal || error != nil, self.generation == gen {  // handle() may have restarted it already
                    // Silence ends a run with an error too; start a fresh one shortly.
                    self.generation &+= 1
                    let quick = error != nil && result == nil && Self.now() - self.startedAt < 3
                    self.quickFailures = quick ? self.quickFailures + 1 : 0
                    if self.quickFailures >= 5 {
                        let code = (error as NSError?).map { " (\($0.domain) \($0.code))" } ?? ""
                        return self.problem("Speech recognition on this Mac keeps failing, so Hey Skybot is off. "
                            + "Turn on Dictation in System Settings > Keyboard and let its language download, then turn Hey Skybot on again." + code)
                    }
                    let wait = 0.3 * Double(1 << min(self.quickFailures, 4))  // 0.3 s, then slower while it keeps failing
                    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.beginRun() }
                }
            }
        }
    }

    private func endRun() {
        current.set(nil)?.endAudio()
        task?.cancel()
        task = nil
    }

    /// While Skybot speaks, and 1 s after, nothing heard counts; then the run starts
    /// over so the reply's words (which may say "Skybot") are not in the transcript.
    private func hearingOwnVoice() -> Bool {
        let now = Self.now()
        if ownSpeech() {
            spokeAt = now
            tracker.reset()
            return true
        }
        guard let at = spokeAt else { return false }
        if now - at < 1 { return true }
        spokeAt = nil
        beginRun()
        return true
    }

    private func tick() {
        guard running else { return }
        if hearingOwnVoice() { return }
        let now = Self.now()
        let e = tracker.tick(now: now)
        handle(e)
        if e == .none, !tracker.heard, now - startedAt >= Self.refresh { beginRun() }
    }

    private func handle(_ e: WakeTracker.Event) {
        switch e {
        case .none: return
        case .heard: onHeard?()
        case .command(let c):
            beginRun()  // the next request starts from a clean transcript
            onCommand?(c)
        case .gaveUp:
            beginRun()
            onGaveUp?()
        }
    }
}

/// The request the audio tap appends to, swapped on the main thread.
final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    /// Sets the new request and returns the old one.
    @discardableResult
    func set(_ r: SFSpeechAudioBufferRecognitionRequest?) -> SFSpeechAudioBufferRecognitionRequest? {
        lock.lock()
        defer { lock.unlock() }
        let old = request
        request = r
        return old
    }

    func append(_ buf: AVAudioPCMBuffer) {
        lock.lock()
        let r = request
        lock.unlock()
        r?.append(buf)
    }
}
