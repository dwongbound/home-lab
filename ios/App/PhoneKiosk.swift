// The iPhone's StandBy-style kiosk (Dylan, 2026-11-17): turn the phone on
// its side while it's charging and Jarvis becomes a bedside display. A big
// clock, the live orb with its work dots, what's next, the weather and any
// alert. It leaves when the phone goes upright or comes off power; a tap
// shows Close, which keeps it away until the next rotate or plug-in. The
// screen stays awake while it's up. No money, ever. The rule itself is
// PhoneKiosk.decide in JarvisKit.
import SwiftUI
import UIKit
import UserNotifications
import JarvisKit

/// Which ways the app may turn. The normal tabs are portrait on iPhone;
/// only the kiosk turns sideways. The iPad turns freely.
final class OrientationLock: NSObject, UIApplicationDelegate {
    /// The orientations allowed right now on iPhone.
    static var phoneMask: UIInterfaceOrientationMask = .portrait

    /// The notification delegate is set before launch finishes, so a tap on
    /// a notification that opened the app is handled too.
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        MainActor.assumeIsolated {
            UNUserNotificationCenter.current().delegate = PushCenter.shared
            // Sleep's observer must be back in place at every launch, a
            // background one from Health included, for a finished night to
            // go in the morning (once he's allowed it; App/SleepSync.swift).
            SleepSync.shared.start()
            // Location wakes relaunch the app in the background; the
            // watching and its delegate must be back before they arrive.
            LocationSync.shared.start()
            // Battery changes and the workout observer (Settings switches).
            DeviceStatusSync.shared.start()
            HealthSync.shared.start()
        }
        return true
    }

    /// A quiet push (content-available, no alert) from Jarvis: in the
    /// morning he sends `{"sleep": true}` until last night arrives, so the
    /// night goes as soon as the watch has synced and the phone is
    /// unlocked, without opening the app (Dylan, 2026-11-22: "ideally id
    /// want to see them as soon or as early as i can after i wake up").
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        let wantsSleep = userInfo["sleep"] as? Bool == true
        Task { @MainActor in
            if wantsSleep {
                await SleepSync.shared.catchUp()
                // The week's Health numbers ride along with the morning wake.
                await HealthSync.shared.refresh()
            }
            completionHandler(wantsSleep ? .newData : .noData)
        }
    }

    /// APNs gave this device a token (PushCenter sends it on).
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        MainActor.assumeIsolated { PushCenter.shared.gotToken(deviceToken) }
    }

    /// No token this time (no network, or a build without push): tried
    /// again at the next launch.
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        let words = error.localizedDescription
        MainActor.assumeIsolated { PushLog.add("APNs gave no token: \(words)") }
    }

    /// Asked by UIKit whenever it considers rotating.
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : Self.phoneMask
    }

    /// Lets the phone turn to landscape (kiosk) or back to portrait, now.
    @MainActor
    static func allow(_ mask: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        phoneMask = mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}

/// Watches the phone's orientation and power and decides whether the
/// kiosk is up.
@MainActor
final class PhoneKioskMonitor: ObservableObject {
    /// The Settings switch: "Bedside display", on by default.
    static let enabledKey = "kiosk.phoneAuto"

    @Published private(set) var showing = false
    private var dismissed = false
    private var observers: [NSObjectProtocol] = []

    /// Starts listening for rotation and power changes (iPhone only).
    func start() {
        guard UIDevice.current.userInterfaceIdiom == .phone, observers.isEmpty else { return }
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        device.beginGeneratingDeviceOrientationNotifications()
        let center = NotificationCenter.default
        for name in [UIDevice.orientationDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            })
        }
        // A Bedside station closed for a moment comes back when the app does.
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Self.isStation else { return }
                self.dismissed = false
                self.update()
            }
        })
        update()
    }

    /// Close: back to the app until the next rotate or plug-in.
    func dismiss() {
        dismissed = true
        update()
    }

    /// True when Settings says this iPhone is a Bedside station.
    static var isStation: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
            && DeviceMode.from(UserDefaults.standard.string(forKey: DeviceMode.key)) == .bedside
    }

    /// Works out the new state and turns the screen to match. iPhone only:
    /// update() is also called on every settings change and when Settings
    /// closes, and on an iPad lying sideways on its charger it put the
    /// phone's bedside screen over the iPad's own kiosk (Dylan, 2026-12-12).
    func update() {
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            if showing { showing = false }
            return
        }
        let enabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        let next = PhoneKiosk.decide(enabled: enabled, orientation: orientation, power: power, dismissed: dismissed, showing: showing, station: Self.isStation)
        dismissed = next.dismissed
        guard next.showing != showing else { return }
        showing = next.showing
        OrientationLock.allow(showing ? .landscape : .portrait)
        UIApplication.shared.isIdleTimerDisabled = showing
    }

    /// The phone's physical orientation, in the kiosk's terms.
    private var orientation: PhoneKiosk.Orientation {
        #if DEBUG
        // The simulator can't turn a portrait-locked app; this stands in.
        if ProcessInfo.processInfo.arguments.contains("-pretendSideways") { return .landscape }
        #endif
        switch UIDevice.current.orientation {
        case .portrait, .portraitUpsideDown: return .portrait
        case .landscapeLeft, .landscapeRight: return .landscape
        case .faceUp, .faceDown: return .flat
        default: return .unknown
        }
    }

    /// Whether it's charging, in the kiosk's terms.
    private var power: PhoneKiosk.Power {
        #if DEBUG
        // The simulator has no battery; `-pretendCharging` stands in for a cable.
        if ProcessInfo.processInfo.arguments.contains("-pretendCharging") { return .charging }
        #endif
        switch UIDevice.current.batteryState {
        case .charging: return .charging
        case .full: return .full
        case .unplugged: return .unplugged
        default: return .unknown
        }
    }
}

/// The bedside display itself (Dylan approved the mockup 2026-12-04): the
/// clock with the orb under it on the left, cards for last night's sleep,
/// the weather and bedroom, and what's next on the right. A tap shows Close
/// for a few seconds. On a Bedside station the orb dozes on a live line, so
/// "Hey Jarvis" wakes it; otherwise it's tap to talk.
struct PhoneKioskView: View {
    @ObservedObject var today: TodayModel
    @ObservedObject var talk: TalkModel
    let app: AppModel
    /// True on a Bedside station: idle means dozing, listening for the wake word.
    var station = false
    let onClose: () -> Void
    /// True for a few seconds after a tap, while Close shows.
    @State private var showClose = false

    /// Two columns over the night sky, a dim Close in the corner when tapped.
    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .topTrailing) {
                Theme.sky.ignoresSafeArea()
                HStack(spacing: 32) {
                    left(orb: min(area.size.height * 0.3, 110))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    cards
                        .frame(maxWidth: area.size.width * 0.42)
                        // Calmer while talking, so the orb has the room.
                        .opacity(talk.phase == .off || talk.phase == .on(.dozing) ? 1 : 0.55)
                        .animation(.smooth(duration: 0.6), value: talk.phase)
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 24)
                if showClose {
                    Button("Close", action: onClose)
                        .font(.headline)
                        .foregroundStyle(Theme.frostDim)
                        .frame(minWidth: 88, minHeight: 44)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .padding(16)
                        .transition(.opacity)
                        .accessibilityLabel("Close bedside display")
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.smooth) { showClose = true }
                Task {
                    try? await Task.sleep(for: .seconds(4))
                    withAnimation(.smooth) { showClose = false }
                }
            }
        }
        .fontDesign(.rounded)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }

    /// The date and big clock up top, the orb and how to talk at the bottom.
    private func left(orb size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            TimelineView(.everyMinute) { context in
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.title3.weight(.medium))
                        .foregroundStyle(Theme.frostDim)
                    Text(context.date, format: .dateTime.hour().minute())
                        .font(.system(size: 120, weight: .thin, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }
            }
            Spacer(minLength: 12)
            HStack(spacing: 16) {
                // Tap to talk; on a station "Hey Jarvis" too (KioskTalkOrb).
                KioskTalkOrb(talk: talk, app: app, size: size, work: today.snapshot?.jobs?.running ?? [], idleDim: 1, wakeWord: station)
                VStack(alignment: .leading, spacing: 2) {
                    Text(station ? "Say “Hey Jarvis”" : "Tap to talk").font(.headline)
                    Text(station ? "Or tap the orb" : "Jarvis listens until you tap again")
                        .font(.subheadline)
                        .foregroundStyle(Theme.frostDim)
                }
            }
        }
    }

    /// Sleep, weather and the bedroom, and what's next: whichever have something.
    private var cards: some View {
        VStack(spacing: 12) {
            sleepCard
            weatherCard
            matters
        }
        .frame(maxHeight: .infinity)
    }

    /// Last night's score as a ring, how long and when he went to bed.
    @ViewBuilder
    private var sleepCard: some View {
        if let snapshot = today.snapshot {
            let sleep = SleepSlide.card(snapshot)
            if sleep.kind != .noNight {
                card {
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.12), lineWidth: 6)
                        Circle()
                            .trim(from: 0, to: Double(sleep.score ?? 0) / 100)
                            .stroke(Theme.glacier, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text(sleep.score.map(String.init) ?? "–").font(.headline).monospacedDigit()
                    }
                    .frame(width: 52, height: 52)
                } title: {
                    (sleep.whenWords ?? "Last night") + (sleep.bandWord.map { ": \($0)" } ?? "")
                } detail: {
                    [sleep.asleep.map { "\($0) asleep" }, sleep.bedtime.map { "bed \($0)" }].compactMap { $0 }.joined(separator: " · ")
                }
            }
        }
    }

    /// The temperature large, the sky in words, and one home line (something
    /// wanting a look, else the thermostat).
    @ViewBuilder
    private var weatherCard: some View {
        if let weather = today.snapshot?.home?.weather {
            let home = HomeGlance.lines(today.snapshot?.home).first
            card {
                Text(weather.temperature.map { "\(Int($0.rounded()))°" } ?? "–")
                    .font(.system(size: 30, weight: .light, design: .rounded))
                    .monospacedDigit()
            } title: {
                TodayWording.weatherWords(weather.condition)
            } detail: {
                home.map { "\($0.title) · \($0.value)" } ?? ""
            }
        }
    }

    /// One card: a picture on the left, a bold line and a dim one beside it.
    private func card<Lead: View>(@ViewBuilder lead: () -> Lead, title: () -> String, detail: () -> String) -> some View {
        HStack(spacing: 14) {
            lead().frame(width: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(title()).font(.headline).lineLimit(1)
                let more = detail()
                if !more.isEmpty {
                    Text(more).font(.subheadline).foregroundStyle(Theme.frostDim).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.07)))
    }

    /// An alert or what's next, from the same rule as the iPad kiosk.
    @ViewBuilder
    private var matters: some View {
        switch KioskPlan.hero(snapshot: today.snapshot, pending: []) {
        case .alert(let name, let status):
            card {
                Image(systemName: "exclamationmark.triangle.fill").font(.title2).foregroundStyle(Theme.ember)
            } title: {
                "\(name) is \(status)"
            } detail: {
                ""
            }
        case .soon(let title, let minutes):
            card {
                Image(systemName: "calendar.badge.clock").font(.title2).foregroundStyle(Theme.glacier)
            } title: {
                title
            } detail: {
                minutes <= 0 ? "Starting now" : "In \(minutes) min"
            }
        default:
            if let next = nextUp {
                card {
                    Text(AgendaTime.label(at: next.at, allDay: next.allDay ?? false))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.glacier)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                } title: {
                    next.title
                } detail: {
                    "Next today"
                }
            }
        }
    }

    /// The next thing on today's schedule that hasn't started.
    private var nextUp: AgendaItem? {
        let now = Date()
        let format = ISO8601DateFormatter()
        return today.snapshot?.today.first { item in
            guard let start = format.date(from: item.at) else { return false }
            return start > now
        }
    }
}
