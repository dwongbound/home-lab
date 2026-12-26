// Settings: which address the app talks to, and whether it's reachable;
// Jarvis's voice and his memory (2026-11-26, moved from the web page).
import SwiftUI
import JarvisKit

struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var checking = false
    @AppStorage(PhoneKioskMonitor.enabledKey) private var bedside = true
    @AppStorage(DeviceMode.key) private var mode = DeviceMode.phone.rawValue
    @AppStorage(AppModel.idleKioskKey) private var idleKiosk = true
    @AppStorage(PushCenter.enabledKey) private var pushOn = true
    @AppStorage(Haptics.settingKey) private var haptics = true
    @AppStorage(SleepSync.enabledKey) private var sleepOn = true
    @ObservedObject private var sleepSync = SleepSync.shared
    @ObservedObject private var push = PushCenter.shared
    @AppStorage(LocationSync.enabledKey) private var locationOn = false
    @AppStorage(DeviceStatusSync.enabledKey) private var deviceOn = false
    @AppStorage(HealthSync.enabledKey) private var healthOn = false
    @ObservedObject private var location = LocationSync.shared
    @AppStorage(OrbTuning.dotsKey) private var dotsRiseMs: Double = OrbTuning.dotsDefault
    @AppStorage(OrbTuning.coreKey) private var coreRiseMs: Double = OrbTuning.coreDefault

    /// Connection section with a Check button; Close in the corner.
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Group {
                        TextField("https://jarvis.snakebird-ph.ts.net", text: $app.server)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        HStack {
                            Text(statusWords).foregroundStyle(statusColor)
                            Spacer()
                            if checking {
                                ProgressView().accessibilityLabel("Checking")
                            } else {
                                Button("Check") { check() }
                            }
                        }
                    }
                    .fullWidthSeparators()
                } header: {
                    Text("Jarvis")
                } footer: {
                    Text("Reached through Tailscale. Tailscale signs you in, so there's no password. Turn on VPN On Demand in the Tailscale app so it reconnects by itself.")
                }
                VoiceSection()
                if UIDevice.current.userInterfaceIdiom == .phone {
                    // iPhone only: the iPad has its own kiosk (Dylan, 2026-12-12:
                    // the phone's bedside screen came up on the iPad, "empty and bare").
                    if UIDevice.current.userInterfaceIdiom == .phone { thisIPhone }
                    Section {
                        Group {
                            Toggle("Haptics", isOn: $haptics)
                        }
                        .fullWidthSeparators()
                    } footer: {
                        Text("Small taps as you switch pages, send, and when Jarvis answers or a call connects.")
                    }
                    if SleepSync.available {
                        Section {
                            Group {
                                // On only once Health has been asked: before that nothing is sent.
                                Toggle("Sleep details", isOn: Binding(
                                    get: { sleepOn && sleepSync.asked },
                                    set: { on in Task { await sleepSync.setEnabled(on) } }))
                            }
                            .fullWidthSeparators()
                        } footer: {
                            Text(sleepSync.askProblem ?? "Sends each night's sleep from Apple Health (stages, heart rate, breathing, oxygen, wrist temperature) to your own Jarvis, in the morning. Nothing is written to Health. To change what Jarvis may read, open the Health app, then Sharing, Apps, Jarvis.")
                        }
                    }
                    if HealthSync.available {
                        Section {
                            Group {
                                Toggle("Health to Jarvis", isOn: $healthOn)
                                    .onChange(of: healthOn) { _, on in Task { await HealthSync.shared.setEnabled(on) } }
                                Toggle("Focus and battery", isOn: $deviceOn)
                                    .onChange(of: deviceOn) { _, on in Task { await DeviceStatusSync.shared.setEnabled(on) } }
                            }
                            .fullWidthSeparators()
                        } footer: {
                            Text("Health: a week of steps, active calories, resting heart rate, HRV, weight and workouts, to your own Jarvis. Focus and battery: whether a Focus is on and when the phone is charging or low. For the Focus's name, add \"Set Jarvis Focus\" to a Focus automation in Shortcuts.")
                        }
                    }
                    if LocationSync.available {
                        Section {
                            Group {
                                Toggle("Location", isOn: $locationOn)
                                    .onChange(of: locationOn) { _, on in LocationSync.shared.setEnabled(on) }
                                if locationOn {
                                    LabeledContent("Last sent", value: lastSentWords)
                                }
                            }
                            .fullWidthSeparators()
                        } footer: {
                            Text(location.problem ?? "Sends where you are to your own Jarvis, for leave-by and drive-time heads-ups and arrive and leave playbooks. Light on battery: only when you move a fair way or reach or leave a saved place.")
                        }
                    }
                    // A Bedside station is always the display; the switch is for My phone.
                    if UIDevice.current.userInterfaceIdiom == .phone, DeviceMode.from(mode) == .phone {
                        Section {
                            Group {
                                Toggle("Bedside display", isOn: $bedside)
                            }
                            .fullWidthSeparators()
                        } footer: {
                            Text("Turn the phone on its side while it's charging and Jarvis shows a big clock, the orb and what's next. Tap it for Close. Never shows money.")
                        }
                    }
                }
                Section {
                    Group {
                        Toggle("Notifications", isOn: $pushOn)
                            .onChange(of: pushOn) { _, on in PushCenter.shared.setEnabled(on) }
                        // Whether push is actually working, in words.
                        Text(push.status.words)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .fullWidthSeparators()
                } footer: {
                    Text("Jarvis's messages, approvals and alerts as banners, even when the app is closed. Approve from the lock screen needs the phone unlocked. At night a Focus such as Sleep can hold them in Notification Center; allow Jarvis in that Focus to see them.")
                }
                .task { await push.refreshStatus() }
                if UIDevice.current.userInterfaceIdiom == .pad {
                    Section {
                        Group {
                            Toggle("Kiosk when idle on charge", isOn: $idleKiosk)
                        }
                        .fullWidthSeparators()
                    } footer: {
                        Text("After five quiet minutes on Talk or Chat while the iPad is charging, it switches to the kiosk by itself.")
                    }
                }
                Section {
                    Group {
                        tuning("Dots (your voice)", value: $dotsRiseMs)
                        tuning("Inner orb (Jarvis)", value: $coreRiseMs)
                        Button("Reset to defaults") {
                            dotsRiseMs = OrbTuning.dotsDefault
                            coreRiseMs = OrbTuning.coreDefault
                        }
                    }
                    .fullWidthSeparators()
                } header: {
                    Text("Orb feel")
                } footer: {
                    Text("How fast the orb follows a voice. Lower is snappier and moves more with each syllable; higher is calmer and smoother. Changes show on the Talk orb straight away.")
                }
            }
            .jarvisRows()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SheetClose { dismiss() }
            }
        }
    }

    /// "This iPhone": what the phone is for, one tick (Dylan, 2026-12-04, a
    /// spare iPhone by the bed). Picking Bedside station closes Settings so
    /// the bedside display can come up straight away.
    private var thisIPhone: some View {
        Section {
            Group {
                ForEach(DeviceMode.allCases) { choice in
                    Button {
                        Haptics.play(.tab)
                        mode = choice.rawValue
                        if choice == .bedside { dismiss() }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(choice.name).foregroundStyle(.primary)
                                Text(choice.blurb).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if DeviceMode.from(mode) == choice {
                                Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(DeviceMode.from(mode) == choice ? .isSelected : [])
                }
            }
            .fullWidthSeparators()
        } header: {
            Text("This iPhone")
        } footer: {
            Text("A Bedside station opens straight into the bedside display and wakes on “Hey Jarvis”. Tap the display, then Close, to get back here.")
        }
    }

    /// Connected, can't reach, or not tried yet.
    /// When Jarvis last took a location: "Just now", "5 min ago", or "Not yet".
    private var lastSentWords: String {
        guard let sent = location.lastSent else { return "Not yet" }
        if Date().timeIntervalSince(sent) < 60 { return "Just now" }
        return sent.formatted(.relative(presentation: .named))
    }

    private var statusWords: String {
        switch app.reachable {
        case .some(true): return "Connected"
        case .some(false): return "Can’t reach Jarvis"
        case .none: return "Not checked yet"
        }
    }

    /// Green, rose or quiet, to match the words.
    private var statusColor: Color {
        switch app.reachable {
        case .some(true): return Theme.moss
        case .some(false): return Theme.rose
        case .none: return Theme.frostDim
        }
    }

    /// Asks the PC for a snapshot to see if it answers.
    private func check() {
        checking = true
        Task {
            do {
                _ = try await app.client.snapshot()
                app.noteReach(nil)
            } catch {
                app.noteReach(error)
            }
            checking = false
        }
    }

    /// One smoothing slider: 20 ms (snappy) to 250 ms (calm), with the value shown.
    private func tuning(_ title: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(value.wrappedValue)) ms")
                    .monospacedDigit()
                    .foregroundStyle(Theme.frostDim)
            }
            Slider(value: value, in: 20...250, step: 5) {
                Text(title)
            } minimumValueLabel: {
                Text("Snappy").font(.caption2)
            } maximumValueLabel: {
                Text("Calm").font(.caption2)
            }
        }
    }
}
