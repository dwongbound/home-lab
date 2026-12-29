// The phone's end of the voice line: the microphone out, Jarvis's voice in,
// over the WebSocket at /api/jarvis/talk. The native twin of the page's
// openTalkLine (src/lib/talk.ts); the wire format lives in JarvisKit/Talk.
//
// Audio runs through one AVAudioEngine with Apple's voice processing on,
// which cancels his voice out of the microphone so he doesn't hear himself.
// The session is play-and-record with the background audio mode, so the
// line keeps going with the screen locked.
import AVFoundation
import JarvisKit

/// What the line tells the screen. Always called on the main thread.
struct TalkHandlers {
    var onEvent: @MainActor (TalkEvent) -> Void
    /// The voice that matters now (Dylan's while Jarvis listens, Jarvis's
    /// while he speaks): how loud it is and how bright it sounds, both 0..1.
    var onLevel: @MainActor (_ level: Float, _ tone: Float) -> Void
    /// The line dropped; the message says why, in words for the screen.
    var onClosed: @MainActor (String) -> Void
    /// True when the microphone stopped and couldn't be brought back (the
    /// screen says "Mic paused. Tap to resume."); false once it's back.
    var onMicStuck: @MainActor (Bool) -> Void = { _ in }
    /// True when his voice starts playing, false once it has all played.
    var onVoice: @MainActor (Bool) -> Void = { _ in }
}

/// Runs `body` on the main thread, after anything already sent there, so
/// events reach the screen in the order they came off the line.
private func onMain(_ body: @escaping @MainActor () -> Void) {
    DispatchQueue.main.async {
        MainActor.assumeIsolated { body() }
    }
}

/// One line about the Talk line: the Xcode console in debug builds, and in
/// every build the phone's own talk-log.txt, so a dropped line can be traced
/// afterwards (Dylan, 2026-11-25: "the line to jarvis just dropped").
func talkLog(_ message: @autoclosure () -> String) {
    let line = message()
    #if DEBUG
    print("[talk] \(line)")
    #endif
    TalkFileLog.shared.add(line)
}

/// The last 2,000 Talk lines in Documents/talk-log.txt, read off the
/// phone from the Mac. Lines collect in memory and are written at most every
/// 3 s, so a burst (a failing mic frame each 20 ms) costs nothing; a line
/// repeated back to back is counted rather than written again. No words
/// Dylan or Jarvis said go in it, only what the line did.
final class TalkFileLog: @unchecked Sendable {
    static let shared = TalkFileLog()
    private let queue = DispatchQueue(label: "talk.filelog", qos: .utility)
    private var pending: [String] = []
    private var last = ""
    private var repeats = 0
    private var flushDue = false
    /// To the millisecond, so the gaps between lines can be measured.
    private let stamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// Queues one line for the file.
    func add(_ line: String) {
        let now = Date()
        queue.async {
            if line == self.last {
                self.repeats += 1
                return
            }
            if self.repeats > 0 { self.pending.append("  (\(self.repeats) more like that)") }
            self.repeats = 0
            self.last = line
            self.pending.append("\(self.stamp.string(from: now)) \(line)")
            guard !self.flushDue else { return }
            self.flushDue = true
            self.queue.asyncAfter(deadline: .now() + 3) { self.flush() }
        }
    }

    /// Writes what's pending, keeping the newest 2,000 lines (400 held only
    /// three turns by 2026-12-25: the app coming and going had filled it).
    private func flush() {
        flushDue = false
        guard !pending.isEmpty, let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = dir.appendingPathComponent("talk-log.txt")
        var lines = ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        lines.append(contentsOf: pending)
        pending = []
        try? lines.suffix(2000).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}

/// Why opening the line failed, worded for the screen.
enum TalkError: LocalizedError {
    case microphone
    case audio(String)
    case noAnswer
    /// He picked up only to say why he can't talk (a game is open on the PC).
    case turnedDown(String)

    var errorDescription: String? {
        switch self {
        case .microphone: return "Jarvis can’t hear you: allow the microphone in Settings › Jarvis."
        case .audio(let why): return "The phone’s audio wouldn’t start (\(why))."
        case .turnedDown(let why): return why
        case .noAnswer: return "Jarvis didn’t pick up. Is Tailscale on and Jarvis running on the PC?"
        }
    }
}

// The engine, socket and counters are touched from the audio thread, the
// socket's callbacks and the main thread; `queue` keeps them in order.
final class TalkLine: @unchecked Sendable {
    private let handlers: TalkHandlers
    // Not constants: after "media services were reset" the old engine is
    // dead and a new one (with new players) takes its place.
    private var engine = AVAudioEngine()
    private var voice = AVAudioPlayerNode()
    private let socket: URLSessionWebSocketTask
    private let queue = DispatchQueue(label: "jarvis.talk")
    private let capture = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!

    private var converter: AVAudioConverter?
    private var cutter = FrameCutter()
    private var voiceRate: Double = 22050
    private var voiceFormat: AVAudioFormat?
    private var state: TalkState = .listening
    /// Sentences scheduled and not yet heard, and when "idle" is due
    /// (JarvisKit PlaybackTracker: callbacks, with the clock as backstop).
    private var playback = PlaybackTracker()
    /// When his voice last fell quiet on this call; nil before his first sound.
    private var quietSince: Date?
    /// Bumped on every "stop", so sentences dropped then don't count down later.
    private var generation = 0
    private var muted = false
    /// Jarvis's "pause" is holding his voice (he may be being interrupted).
    private var held = false
    /// Some of this turn's reply text has arrived. A "stop" before any
    /// (Dylan talking over a filler like "Hmm.") only clears the audio.
    private var replyStarted = false
    private var closed = false
    private(set) var canDoze = false
    private var observers: [NSObjectProtocol] = []
    /// True once startAudio has attached the players and installed taps.
    private var audioStarted = false
    /// Where each turn's time goes, for the log (JarvisKit TalkTiming).
    private var timing = TalkTiming()
    /// Microphone frames sent so far, for the debug log.
    private var framesSent = 0
    /// Notices a microphone that has quietly stopped (JarvisKit MicWatchdog).
    private var watchdog = MicWatchdog()
    /// The once-a-second look at the watchdog.
    private var watchTimer: DispatchSourceTimer?
    /// When an audio interruption began, while one is under way.
    private var interruptedAt: Date?
    /// True while "Mic paused. Tap to resume." is on screen.
    private var stuckShown = false
    /// An interruption whose "ended" never comes (it happens) stops holding
    /// the watchdog back after this long.
    private static let interruptionPatience: TimeInterval = 15

    /// Builds the line; nothing starts until `open()`.
    init(request: URLRequest, handlers: TalkHandlers) {
        self.handlers = handlers
        socket = URLSession.shared.webSocketTask(with: request)
    }

    /// Asks for the microphone, starts the audio, dials Jarvis and waits for
    /// his hello. Throws a TalkError whose words can go straight on screen.
    func open() async throws {
        guard await AVAudioApplication.requestRecordPermission() else {
            talkLog("microphone permission refused")
            throw TalkError.microphone
        }
        // Dial first and wait for his hello, so his voice's rate is known
        // before the speaker is wired and no microphone frame goes out on a
        // socket that isn't open yet. The phone's audio gets ready for a
        // call meanwhile, so the two waits overlap instead of adding up.
        let tapped = Date()
        async let ready: Void = readySession()
        socket.resume()
        let first: URLSessionWebSocketTask.Message
        do {
            first = try await socket.receive()
        } catch {
            talkLog("no hello: \(error)")
            // Finished before hanging up, or the audio would stay on.
            try? await ready
            shutDown(message: nil)
            throw TalkError.noAnswer
        }
        // Words before any hello are his reason for not taking the call.
        if case .string(let text) = first, case .reply(let why) = TalkEvent.parse(text) {
            talkLog("call turned down")
            try? await ready
            shutDown(message: nil)
            throw TalkError.turnedDown(why)
        }
        let answered = Date()
        do {
            try await ready
            queue.sync { handle(first) }
            try startAudio()
        } catch {
            talkLog("audio failed: \(error)")
            shutDown(message: nil)
            throw error
        }
        let session = AVAudioSession.sharedInstance()
        talkLog("open ms: hello \(Self.ms(answered.timeIntervalSince(tapped))), ready \(Self.ms(Date().timeIntervalSince(tapped))); speaker delay \(Self.ms(session.outputLatency)), audio block \(Self.ms(session.ioBufferDuration))")
        send(text: TalkMessage.client(micRate: engine.inputNode.outputFormat(forBus: 0).sampleRate, audioRate: voiceRate))
        listen()
        watchAudio()
        startWatchdog()
    }

    /// Seconds as whole milliseconds, for the log.
    private static func ms(_ seconds: TimeInterval) -> Int { Int((seconds * 1000).rounded()) }

    /// How long ago the audio system's clock read `time`.
    private static func age(_ time: AVAudioTime) -> TimeInterval {
        guard time.isHostTimeValid else { return 0 }
        return AVAudioTime.seconds(forHostTime: mach_absolute_time()) - AVAudioTime.seconds(forHostTime: time.hostTime)
    }

    /// Times one trip to Jarvis and back, for the log.
    private func logRoundTrip() {
        let sent = Date()
        socket.sendPing { error in
            if error == nil { talkLog("round trip \(Self.ms(Date().timeIntervalSince(sent))) ms") }
        }
    }

    /// The turn's times, once his reply has played or been cut off.
    private func logTurn() {
        if let line = timing.finish() { talkLog(line) }
    }

    /// Hangs up: microphone, voice and socket all stop.
    func close() {
        shutDown(message: nil)
    }

    /// Muted, he hears only silence; the line and his voice carry on.
    /// Going muted also tells him the turn is over, so he answers at once.
    func setMuted(_ value: Bool) {
        queue.async {
            let justMuted = value && !self.muted
            self.muted = value
            if justMuted { self.send(text: TalkMessage.endTurn) }
        }
    }

    /// Pause without hanging up: his voice stops and he listens only for "Hey Jarvis".
    func doze() {
        queue.async {
            self.silence()
            self.send(text: TalkMessage.doze)
            self.state = .dozing
        }
    }

    /// Talk again after dozing, same as saying "Hey Jarvis".
    func wake() {
        queue.async {
            self.send(text: TalkMessage.wake)
            self.state = .listening
        }
    }

    // MARK: Audio

    /// Play-and-record for a voice call, out of the loudspeaker unless
    /// AirPods or a car are connected, with echo cancelling on.
    private func readySession() throws {
        let began = Date()
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
            // Lets the heard-you buzz through while the mic records.
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try engine.inputNode.setVoiceProcessingEnabled(true)
        } catch {
            throw TalkError.audio(error.localizedDescription)
        }
        talkLog("audio ready in \(Self.ms(Date().timeIntervalSince(began))) ms")
    }

    /// Wires the microphone and his voice, and starts both.
    private func startAudio() throws {
        engine.attach(voice)
        connectNodes()
        audioStarted = true
        do {
            try engine.start()
        } catch {
            throw TalkError.audio(error.localizedDescription)
        }
        voice.play()
    }

    /// Wires the microphone tap and the two players. Called again when the
    /// route changes (AirPods in or out), since the formats change with it.
    private func connectNodes() {
        let input = engine.inputNode
        let micFormat = input.outputFormat(forBus: 0)
        converter = AVAudioConverter(from: micFormat, to: capture)
        talkLog("mic format \(micFormat), converter \(converter == nil ? "missing" : "ok")")
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: micFormat) { [weak self] buffer, time in
            self?.heard(buffer, captured: time)
        }
        let format = playFormat()
        engine.connect(voice, to: engine.mainMixerNode, format: format)
        tapVoice()
    }

    /// Listens to his voice as it actually plays, so the orb follows each
    /// word's loudness and pitch instead of one number per sentence.
    private func tapVoice() {
        voice.removeTap(onBus: 0)
        voice.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, time in
            guard let self, let channel = buffer.floatChannelData?[0] else { return }
            let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
            let level = TalkAudio.loudness(samples)
            let tone = TalkAudio.brightness(samples, rate: buffer.format.sampleRate)
            let began = Date().addingTimeInterval(-Self.age(time))
            self.queue.async {
                if level > 0 { self.timing.played(at: began) }
                guard !self.closed, self.state == .speaking else { return }
                onMain { self.handlers.onLevel(level, tone) }
            }
        }
    }

    /// Mono floats at his voice's rate; the mixer converts to the speaker's.
    private func playFormat() -> AVAudioFormat {
        if let voiceFormat, voiceFormat.sampleRate == voiceRate { return voiceFormat }
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: voiceRate, channels: 1, interleaved: false)!
        voiceFormat = format
        return format
    }

    /// One chunk from the microphone: down to 16 kHz, into 20 ms frames, out
    /// to Jarvis. Runs on the audio thread.
    private func heard(_ buffer: AVAudioPCMBuffer, captured: AVAudioTime) {
        let now = Date()
        let age = Self.age(captured)
        let chunk = Double(buffer.frameLength) / buffer.format.sampleRate
        // Exact zeros mean a dead input, not a quiet room. While Jarvis
        // speaks the echo cancelling may flatten the input, so only buffers
        // arriving count then.
        let zeros = buffer.floatChannelData.map {
            MicWatchdog.isDigitalSilence(UnsafeBufferPointer(start: $0[0], count: Int(buffer.frameLength)))
        } ?? true
        queue.async {
            self.watchdog.heard(silent: zeros && self.state != .speaking)
            if self.stuckShown, !zeros {
                self.stuckShown = false
                talkLog("mic back")
                onMain { self.handlers.onMicStuck(false) }
            }
        }
        guard let converter else { return }
        let ratio = capture.sampleRate / buffer.format.sampleRate
        let room = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: capture, frameCapacity: room) else { return }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let channel = out.floatChannelData?[0] else {
            talkLog("mic convert failed: \(String(describing: error))")
            return
        }
        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(out.frameLength)))
        let level = samples.withUnsafeBufferPointer { TalkAudio.loudness($0) }
        let tone = samples.withUnsafeBufferPointer { TalkAudio.brightness($0, rate: capture.sampleRate) }
        queue.async {
            guard !self.closed else { return }
            for frame in self.cutter.add(samples) {
                // Muted, a frame of silence goes instead, so his listening
                // clock keeps running and a half-finished turn still ends.
                let bytes = self.muted ? Data(count: frame.count) : frame
                self.socket.send(.data(bytes)) { error in
                    if let error { talkLog("mic frame not sent: \(error)") }
                }
                self.framesSent += 1
                if self.framesSent == 1 || self.framesSent % 500 == 0 {
                    talkLog("mic frames sent: \(self.framesSent), level \(level), chunk \(Self.ms(chunk)) ms, sent \(Self.ms(age)) ms after it began")
                }
            }
            // Only once he's awake: dozing, the orb stays still until "Hey
            // Jarvis" (Dylan, 2026-12-04: "it shouldnt be dynamic until after
            // hey jarvis since thats the wake word").
            if self.state == .listening {
                if level >= TalkTiming.voiceLevel, !self.muted { self.timing.heardVoice(at: now) }
                let shown = self.muted ? 0 : level
                let shownTone = self.muted ? 0 : tone
                onMain { self.handlers.onLevel(shown, shownTone) }
            }
        }
    }

    /// Queues one sentence of his voice after the one before it.
    private func play(_ data: Data) {
        var floats = TalkAudio.floats(fromPCM16: data)
        guard !floats.isEmpty else { return }
        // Nothing playing: he's being waited for, so quiet at the start
        // (Jarvis puts 0.4 s before an answer that follows a waiting line)
        // counts as already heard for as long as the speaker has been
        // quiet. A line that only just ended still gets its pause.
        if playback.queued == 0 {
            let waited = quietSince.map { Date().timeIntervalSince($0) } ?? .infinity
            let quiet = TalkAudio.quietStart(floats, rate: voiceRate, waited: waited)
            floats.removeFirst(quiet)
            talkLog("skipped \(Self.ms(Double(quiet) / voiceRate)) ms of quiet")
            guard !floats.isEmpty else { return }
        }
        TalkAudio.softenEdges(&floats, rate: voiceRate)
        let format = playFormat()
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(floats.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(floats.count)
        floats.withUnsafeBufferPointer { source in
            buffer.floatChannelData?[0].update(from: source.baseAddress!, count: floats.count)
        }
        playback.scheduled(seconds: Double(floats.count) / format.sampleRate, now: Date())
        if playback.queued == 1 { onMain { self.handlers.onVoice(true) } }
        let mine = generation
        voice.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                guard mine == self.generation else { return }
                self.playback.played()
                if self.playback.queued <= 0 {
                    self.quietSince = Date()
                    onMain { self.handlers.onVoice(false) }
                }
                self.maybeIdle()
            }
        }
        // While held, the new sentence waits in the queue behind the spot.
        if !voice.isPlaying, !held { startVoice() }
    }

    /// Tells Jarvis the speaker's quiet, once his whole reply has played:
    /// exactly once, whichever comes last of "done" and the audio ending.
    /// If a played callback never comes (the route reconfigured mid-reply),
    /// a timer set for the audio's expected end sends it anyway.
    private func maybeIdle() {
        let now = Date()
        if playback.takeIdle(now: now) {
            talkLog("idle")
            logTurn()
            send(text: TalkMessage.idle)
            return
        }
        if let check = playback.nextCheck(now: now) {
            let mine = generation
            queue.asyncAfter(deadline: .now() + check.timeIntervalSince(now) + 0.01) { [weak self] in
                guard let self, !self.closed, mine == self.generation else { return }
                self.maybeIdle()
            }
        }
    }

    /// Drops whatever of his voice is still queued (Dylan talked over him).
    private func silence() {
        generation += 1
        held = false
        quietSince = Date()
        onMain { self.handlers.onVoice(false) }
        // A reply cut off still ends: tell Jarvis the speaker is quiet,
        // once (he'd otherwise wait out his 3 s watchdog).
        if playback.interrupted() {
            talkLog("idle (cut short)")
            logTurn()
            send(text: TalkMessage.idle)
        }
        voice.stop()
        startVoice()
    }

    /// Jarvis stopped a filler ("Hmm.", "One sec") that Dylan talked over:
    /// drop its audio and nothing else. No idle goes out (the real reply is
    /// still to come and gets its own, once), and nothing changes on screen.
    private func dropFiller() {
        generation += 1
        held = false
        quietSince = Date()
        playback.reset()
        onMain { self.handlers.onVoice(false) }
        voice.stop()
        startVoice()
    }

    /// Starts his voice player, but only while the engine runs: play() on a
    /// player whose engine has stopped (a call, a route change, the app
    /// going to the background mid-reply) throws an Objective-C exception
    /// that kills the app. A stopped engine is the watchdog's to restart.
    private func startVoice() {
        guard audioStarted, engine.isRunning else {
            talkLog("voice not started: engine stopped")
            return
        }
        voice.play()
    }

    // MARK: Socket

    /// Reads messages until the line drops.
    private func listen() {
        socket.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                self.queue.async {
                    self.handle(message)
                    self.listen()
                }
            case .failure(let error):
                // The close code and reason too, for matching with Jarvis's log.
                let reason = self.socket.closeReason.map { String(decoding: $0.prefix(120), as: UTF8.self) } ?? ""
                talkLog("line dropped: \(error.localizedDescription) (code \((error as NSError).code), close \(self.socket.closeCode.rawValue) \(reason), engine \(self.engine.isRunning ? "running" : "stopped"))")
                self.shutDown(message: "The line to Jarvis dropped. Tap Talk to call again.")
            }
        }
    }

    /// One message: his voice (binary) or an event (text).
    private func handle(_ message: URLSessionWebSocketTask.Message) {
        switch message {
        case .data(let data):
            timing.gotAudio(at: Date())
            play(data)
        case .string(let text):
            guard let event = TalkEvent.parse(text) else {
                talkLog("unread event (\(text.count) characters)")
                return
            }
            if case .transcript(let words, _, _) = event { talkLog("heard \(words.split(separator: " ").count) words") }
            apply(event)
            onMain { self.handlers.onEvent(event) }
        @unknown default:
            break
        }
    }

    /// What an event changes on the line itself (the screen gets it too).
    private func apply(_ event: TalkEvent) {
        switch event {
        case .hello(let rate, let wakeWord):
            voiceRate = rate
            canDoze = wakeWord
            if engine.isRunning, voiceFormat?.sampleRate != rate {
                let format = playFormat()
                engine.connect(voice, to: engine.mainMixerNode, format: format)
                tapVoice()
                voice.play()
            }
        case .state(let next):
            talkLog("state \(next)")
            if state == .listening, next == .thinking || next == .speaking {
                timing.turnAccepted(at: Date())
                logRoundTrip()
            }
            // A buzz, not a sound, when he's heard Dylan out (Dylan,
            // 2026-12-08: "remove the sound effect ... replace it with a vibration").
            if TalkAudio.heardYouOut(before: state, after: next) { Task { @MainActor in Haptics.play(.heardYou) } }
            state = next
        case .done:
            replyStarted = false
            playback.done()
            maybeIdle()
        case .stop:
            if replyStarted {
                silence()
            } else {
                dropFiller()
            }
        case .reply:
            timing.gotWords(at: Date())
            replyStarted = true
        case .transcript:
            // A new turn: its reply hasn't begun.
            replyStarted = false
        case .pause:
            // AVAudioPlayerNode.pause keeps the exact spot and the queue.
            talkLog("pause")
            held = true
            playback.pause(now: Date())
            if audioStarted, engine.isRunning { voice.pause() }
        case .resume:
            guard held else { break }
            talkLog("resume")
            held = false
            playback.resume(now: Date())
            startVoice()
            maybeIdle()
        case .bye:
            // He's said goodbye and is closing the line: hang up quietly
            // (no "line dropped" message), mic and audio off, no reconnect.
            shutDown(message: nil)
        case .noAudio(let seconds):
            // Jarvis has heard nothing from this line for a while: restart
            // the microphone, keeping the line open.
            talkLog("jarvis heard no audio for \(seconds)s")
            watchdog.restarting()
            recoverMic(reason: "jarvis heard nothing", rebuild: watchdog.tries > 1)
        default:
            break
        }
    }

    /// Sends one JSON message if the line's still open.
    private func send(text: String) {
        guard !closed else { return }
        socket.send(.string(text)) { _ in }
    }

    // MARK: Phone audio changes

    /// Keeps the microphone alive through whatever the phone does to its
    /// audio (Dylan, 2026-11-18: the line stayed open for eight minutes with
    /// no audio going out). The line itself is never dropped for these:
    /// - A call, Siri or another app interrupts: the watchdog holds off;
    ///   when it ends the engine restarts, whether or not iOS says "should
    ///   resume" (and if the "ended" never comes, the watchdog steps in).
    /// - AirPods in or out, or the engine's own setup changing: rewire.
    /// - Media services reset: a whole new engine.
    private func watchAudio() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            self?.queue.async {
                guard let self, !self.closed else { return }
                if raw == AVAudioSession.InterruptionType.began.rawValue {
                    talkLog("audio interrupted")
                    self.interruptedAt = Date()
                    self.watchdog.held = true
                } else {
                    talkLog("interruption ended")
                    self.interruptedAt = nil
                    self.watchdog.held = false
                    self.watchdog.reset()
                    self.recoverMic(reason: "interruption ended")
                }
            }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { [weak self] note in
            self?.queue.async {
                guard let self, note.object as? AVAudioEngine === self.engine else { return }
                self.rewire()
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            self?.queue.async {
                guard let self, !self.closed, self.audioStarted else { return }
                talkLog("route changed (\(String(describing: reason)))")
                // Usually the engine's own change notice rewires it; if the
                // route change left it stopped, start it again here.
                if !self.engine.isRunning, self.interruptedAt == nil { self.recoverMic(reason: "route change stopped the engine") }
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: nil) { [weak self] _ in
            self?.queue.async {
                guard let self, !self.closed else { return }
                self.watchdog.reset()
                self.recoverMic(reason: "media services reset", rebuild: true)
            }
        })
    }

    /// Restarts the engine on the new route. If it won't start, the
    /// watchdog sees no buffers and takes it from there.
    private func rewire() {
        guard !closed else { return }
        talkLog("audio route changed, rewiring")
        // Buffers in flight won't report played after this; go by the clock.
        // A held voice went with the engine, so nothing is held now.
        playback.engineRestarted()
        held = false
        engine.stop()
        connectNodes()
        do {
            try engine.start()
            voice.play()
        } catch {
            talkLog("rewire failed: \(error)")
        }
        // A reply already done is owed its idle now, not after a timer.
        maybeIdle()
    }

    // MARK: The microphone watchdog

    /// Looks at the watchdog once a second while the line is open.
    private func startWatchdog() {
        queue.async {
            self.watchdog.reset()
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now() + 1, repeating: 1)
            timer.setEventHandler { [weak self] in self?.checkMic() }
            timer.resume()
            self.watchTimer = timer
        }
    }

    /// One look: fine, restart (a full rebuild on the second try), or say
    /// it's stuck. Runs on `queue`.
    private func checkMic() {
        guard !closed, audioStarted else { return }
        if let interruptedAt, Date().timeIntervalSince(interruptedAt) > Self.interruptionPatience {
            talkLog("interruption never ended; checking the mic anyway")
            self.interruptedAt = nil
            watchdog.held = false
        }
        switch watchdog.check() {
        case .fine:
            break
        case .restart:
            watchdog.restarting()
            recoverMic(reason: "no microphone buffers", rebuild: watchdog.tries > 1)
        case .giveUp:
            guard !stuckShown else { return }
            stuckShown = true
            talkLog("mic would not come back")
            onMain { self.handlers.onMicStuck(true) }
        }
    }

    /// Tears the microphone down and starts it again, keeping the socket.
    /// `rebuild` swaps in a whole new engine (after a media reset, or when a
    /// plain restart didn't work). Runs on `queue`.
    private func recoverMic(reason: String, rebuild: Bool = false) {
        guard !closed, audioStarted else { return }
        talkLog("restarting mic: \(reason)\(rebuild ? " (new engine)" : "")")
        engine.inputNode.removeTap(onBus: 0)
        voice.removeTap(onBus: 0)
        playback.engineRestarted()
        held = false
        engine.stop()
        if rebuild {
            engine = AVAudioEngine()
            voice = AVAudioPlayerNode()
            engine.attach(voice)
            // Whatever of his voice was queued went with the old engine.
            generation += 1
            playback.engineRestarted()
        }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
            // Lets the heard-you buzz through while the mic records.
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try engine.inputNode.setVoiceProcessingEnabled(true)
        } catch {
            talkLog("session wouldn't come back: \(error)")
        }
        connectNodes()
        engine.prepare()
        do {
            try engine.start()
            voice.play()
        } catch {
            talkLog("engine wouldn't start: \(error)")
        }
        maybeIdle()
    }

    /// "Mic paused. Tap to resume.": a fresh engine and a fresh count.
    func restartMic(asked: Bool) {
        queue.async {
            guard !self.closed else { return }
            self.watchdog.reset()
            self.watchdog.held = false
            self.interruptedAt = nil
            if self.stuckShown {
                self.stuckShown = false
                onMain { self.handlers.onMicStuck(false) }
            }
            self.recoverMic(reason: asked ? "tapped resume" : "asked", rebuild: true)
        }
    }

    /// Stops everything once; the message goes to the screen unless Dylan hung up.
    private func shutDown(message: String?) {
        queue.async {
            guard !self.closed else { return }
            self.closed = true
            self.watchTimer?.cancel()
            self.watchTimer = nil
            for observer in self.observers { NotificationCenter.default.removeObserver(observer) }
            self.observers = []
            // Only an engine that started has taps to remove; removing one
            // from a player that was never attached throws (and crashed
            // the app when Talk couldn't reach Jarvis).
            if self.audioStarted {
                self.engine.inputNode.removeTap(onBus: 0)
                self.voice.removeTap(onBus: 0)
            }
            self.voice.stop()
            self.engine.stop()
            self.socket.cancel(with: .normalClosure, reason: nil)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            if let message {
                onMain { self.handlers.onClosed(message) }
            }
        }
    }
}
