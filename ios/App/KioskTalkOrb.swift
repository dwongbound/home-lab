// Talking to Jarvis from a kiosk (Dylan, 2026-11-18: "even while the kiosk
// mode is on for iphone, we should be able to talk to jarvis… if i tap the
// orb it will show listening animation… talk mode without any text or
// buttons", and "if tapped again it will go back to idle and not listen").
// The bedside display and the iPad kiosk share this: tap the orb to start a
// Talk call, tap again to hang up completely (mic off, no wake word); on
// the iPad kiosk (`wakeWord`) idle is dozing instead, so "Hey Jarvis" wakes
// him and a tap puts him back to dozing. The
// orb alone shows the state; a waiting approval is a small amber ring (say
// yes or no out loud); a problem is the one short line, fading after a few
// seconds. The call is the app's own TalkModel, so the Dynamic Island and
// goodbye-hang-up work exactly as in the Talk tab.
import SwiftUI
import UIKit
import JarvisKit

struct KioskTalkOrb: View {
    @ObservedObject var talk: TalkModel
    /// Observed, so a dot dismissed here leaves at once: as a plain `let`
    /// the orb never redrew when the notices changed (Dylan 2026-12-01).
    @ObservedObject var app: AppModel
    let size: CGFloat
    let work: [RunningTask]
    /// The orb's resting brightness when no call is on.
    var idleDim: Double = 0.85
    /// Idle means dozing, so "Hey Jarvis" wakes him (the iPad kiosk, Dylan
    /// 2026-12-04). Off: idle means hung up, and only a tap starts him.
    var wakeWord = false
    /// The problem showing under the orb, cleared after a few seconds.
    @State private var problem: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            OrbView(
                state: mood,
                size: size,
                level: Double(talk.level),
                tone: Double(talk.tone),
                // Blue tasks and orange notices orbit; tapping one holds the
                // orb still and says what it is (a tap on the orb itself
                // still starts Talk).
                orbit: Orbit.items(running: work, notices: app.orbitNotices),
                dim: dim,
                onAnswer: { notice, ok in Task { await app.answerNotice(notice, ok: ok) } },
                onRead: { notice in Task { await app.readNotice(notice) } },
                // The inner orb, off any dot, starts and stops Talk.
                onCoreTap: tap,
                // A kept (yellow) dot's label can let it go.
                onLetGo: { notice in Task { await app.letGo(notice) } },
                // Dismiss on an orange dot's label clears it everywhere.
                onDismiss: { notice in Task { await app.clearNotices([notice.id]) } }
            )
            // A little bigger while a call is on.
            .scaleEffect(callOpen ? 1.08 : 1)
            .overlay {
                if approvalWaiting {
                    Circle()
                        .strokeBorder(OrbView.workAmber, lineWidth: 3)
                        .frame(width: size * 0.42, height: size * 0.42)
                        .phaseAnimator([0.45, 1]) { ring, glow in ring.opacity(reduceMotion ? 1 : glow) } animation: { _ in .easeInOut(duration: 1.2) }
                        .allowsHitTesting(false)
                }
            }
            .accessibilityLabel(callOpen ? "Stop talking" : "Talk to Jarvis")
            .animation(.smooth(duration: 0.6), value: callOpen)
            Text(problem ?? (talk.micStuck ? TalkModel.micStuckWords : " "))
                .font(.footnote)
                .foregroundStyle(Theme.rose)
                .lineLimit(1)
                .opacity(problem == nil && !talk.micStuck ? 0 : 1)
                .animation(.smooth, value: problem)
                .animation(.smooth, value: talk.micStuck)
                .accessibilityHidden(problem == nil && !talk.micStuck)
        }
        // With the wake word on, keep a dozing line up whenever no call is.
        .task(id: wakeWord) {
            guard wakeWord else { return }
            await standBy()
        }
        .onChange(of: talk.problem) { _, message in
            guard let message, !message.isEmpty else { return }
            problem = message
            Task {
                try? await Task.sleep(for: .seconds(4))
                if problem == message { problem = nil }
            }
        }
    }

    /// Start, or hang up completely (PhoneKiosk.orbTap in JarvisKit).
    private func tap() {
        // A microphone that stopped and wouldn't come back: the tap restarts it.
        if talk.micStuck {
            Haptics.play(.callStarts)
            talk.restartMic()
            return
        }
        switch PhoneKiosk.orbTap(callOpen: callOpen, connecting: talk.phase == .connecting, dozing: talk.phase == .on(.dozing), wakeWord: wakeWord) {
        case .start:
            Haptics.play(.callStarts)
            Task { await talk.start(app: app) }
        case .hangUp:
            talk.hangUp()
        case .doze:
            talk.standBy()
        case .wake:
            Haptics.play(.callStarts)
            talk.wake()
        case .nothing:
            break
        }
    }

    /// Keeps a line open and dozing while the kiosk shows, so saying
    /// "Hey Jarvis" wakes him. Every few seconds: no line (first look, a
    /// goodbye, a dropped line) opens one, and a fresh one dozes once Jarvis
    /// says he can. A line that won't open waits a minute before trying
    /// again, so a PC that's down isn't hammered. A Jarvis that can't doze
    /// gets hung up on, so the room's mic is never left live unasked.
    private func standBy() async {
        // When a line this loop opened must have dozed by; nil when none is waiting.
        var dozeBy: Date?
        while !Task.isCancelled {
            var wait: Duration = .seconds(3)
            if talk.phase == .off && !talk.micStuck {
                await talk.start(app: app)
                if talk.phase == .off {
                    wait = .seconds(60)
                } else {
                    dozeBy = Date().addingTimeInterval(10)
                }
            }
            if let deadline = dozeBy {
                if talk.phase == .on(.listening) && talk.canDoze {
                    // His hello said he can doze; it lands just after the line opens.
                    talk.standBy()
                    dozeBy = nil
                } else if talk.phase == .off {
                    dozeBy = nil
                } else if Date() > deadline {
                    // No wake word on this Jarvis: hang up and stop trying.
                    talk.hangUp()
                    return
                } else {
                    wait = .milliseconds(300)
                }
            }
            try? await Task.sleep(for: wait)
        }
    }

    /// True from dialling until the call ends.
    private var callOpen: Bool { talk.phase != .off }

    /// An approval asked on this call that hasn't been answered.
    private var approvalWaiting: Bool {
        callOpen && talk.approvals.contains { $0.outcome == nil }
    }

    /// The call's state, or the kiosk's own (working when Jarvis has jobs).
    private var mood: OrbView.Mood {
        if talk.working != nil { return .working }
        switch talk.phase {
        case .on(.thinking): return .thinking
        case .on(.speaking): return .speaking
        case .on, .connecting: return .listening
        case .off: return work.isEmpty ? .listening : .working
        }
    }

    /// Full while talking, dim while dozing, resting otherwise.
    private var dim: Double {
        switch talk.phase {
        case .on(.dozing): return 0.55
        case .on, .connecting: return 1
        case .off: return idleDim
        }
    }
}
