// The parts of GET /api/snapshot the app's Today tab shows. Every field is
// optional on the wire side so a snapshot with a section missing (no Home
// Assistant token, an older Jarvis) still decodes.
import Foundation

/// Today's slice of the home page snapshot.
public struct Snapshot: Decodable, Sendable {
    public var generatedAt: String
    public var today: [AgendaItem]
    public var offers: Offers?
    public var home: Home?
    public var services: [Service]
    public var jobs: Jobs?
    /// Money from the cloud digest (Copilot), nil until the digest has read it.
    public var money: Money?
    /// Sleep and steps from the cloud digest (Apple Health by way of the PC).
    public var health: Health?
    /// Last night's sleep and a 7 night trend; nil from an older Jarvis or
    /// before any night exists (then `health.sleep` is the fallback).
    public var sleep: SleepSummary?
    /// Calendar events from the cloud digest, with their end and place.
    public var events: [CalendarEvent] = []
    /// Unread notices, newest first; empty from an older server.
    public var notices: [Notice] = []
    /// Today's food numbers; nil from an older Jarvis.
    public var nutrition: Nutrition?
    /// Jarvis's reports and how long they're kept; nil from an older Jarvis.
    public var reports: ReportShelf?
    /// The PC's gauges (memory, GPU memory, processor, disk).
    public var metrics: [Metric] = []
    /// The models Ollama has loaded, with their GPU memory.
    public var models: [LoadedModel] = []
    /// Other things Jarvis says hold GPU memory, when he names them.
    public var gpuUsers: [GpuUser] = []
    /// The card's own reading with every holder named (newer servers).
    public var gpu: GpuReading?
    /// Memory and who holds it (newer servers).
    public var ram: RamReading?
    /// The disks and their biggest folders (newer servers).
    public var disks: [DiskReading]?
    /// Jarvis's local model in Ollama, and whether it's loaded now.
    public var localModel: LocalModel?
    /// Categories picked in the apps for unsorted purchases, waiting to be applied in Copilot.
    public var moneyPicks: [MoneyPick] = []
    /// Jarvis's Claude limits, tokens and spend; nil from an older Jarvis.
    public var claudeUsage: ClaudeUsage?
    /// What the local model (Ornith) did; nil on an older server.
    public var localUsage: LocalUsage?
    /// Claude project threads from the cloud digest.
    public var threads: [ClaudeThread] = []

    enum CodingKeys: String, CodingKey { case generatedAt, today, offers, home, services, jobs, cloud, sleep, notices, nutrition, reports, metrics, models, gpuUsers, gpu, ram, disks, claudeUsage, localUsage, moneyPicks, localModel = "model" }

    /// One notice that may or may not decode; a bad one is skipped, not fatal.
    private struct MaybeNotice: Decodable {
        let notice: Notice?
        init(from decoder: Decoder) throws { notice = try? Notice(from: decoder) }
    }

    /// The cloud digest; the app only reads its money section.
    private struct Cloud: Decodable {
        let money: Money?
        let health: Health?
        let calendar: [CalendarEvent]?
        let threads: [ClaudeThread]?

        enum CodingKeys: String, CodingKey { case money, health, calendar, threads }

        /// Any section that won't decode is left out.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            money = try? c.decodeIfPresent(Money.self, forKey: .money)
            health = try? c.decodeIfPresent(Health.self, forKey: .health)
            calendar = try? c.decodeIfPresent([CalendarEvent].self, forKey: .calendar)
            threads = ((try? c.decodeIfPresent([LenientRow<ClaudeThread>].self, forKey: .threads)) ?? nil)?.compactMap(\.value)
        }
    }

    /// Decodes what's there and leaves out what isn't.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = try c.decodeIfPresent(String.self, forKey: .generatedAt) ?? ""
        today = try c.decodeIfPresent([AgendaItem].self, forKey: .today) ?? []
        offers = try? c.decodeIfPresent(Offers.self, forKey: .offers)
        home = try? c.decodeIfPresent(Home.self, forKey: .home)
        services = (try? c.decodeIfPresent([Service].self, forKey: .services)) ?? []
        jobs = try? c.decodeIfPresent(Jobs.self, forKey: .jobs)
        let cloud = try? c.decodeIfPresent(Cloud.self, forKey: .cloud)
        money = cloud?.money
        events = cloud?.calendar ?? []
        nutrition = try? c.decodeIfPresent(Nutrition.self, forKey: .nutrition)
        notices = ((try? c.decodeIfPresent([MaybeNotice].self, forKey: .notices)) ?? nil)?.compactMap(\.notice) ?? []
        health = cloud?.health
        sleep = (try? c.decodeIfPresent(SleepSummary.self, forKey: .sleep)) ?? nil
        reports = try? c.decodeIfPresent(ReportShelf.self, forKey: .reports)
        metrics = ((try? c.decodeIfPresent([Metric].self, forKey: .metrics)) ?? nil) ?? []
        models = ((try? c.decodeIfPresent([LoadedModel].self, forKey: .models)) ?? nil) ?? []
        gpuUsers = ((try? c.decodeIfPresent([GpuUser].self, forKey: .gpuUsers)) ?? nil) ?? []
        gpu = (try? c.decodeIfPresent(GpuReading.self, forKey: .gpu)) ?? nil
        ram = (try? c.decodeIfPresent(RamReading.self, forKey: .ram)) ?? nil
        disks = ((try? c.decodeIfPresent([LenientRow<DiskReading>].self, forKey: .disks)) ?? nil)?.compactMap(\.value)
        localModel = (try? c.decodeIfPresent(LocalModel.self, forKey: .localModel)) ?? nil
        claudeUsage = (try? c.decodeIfPresent(ClaudeUsage.self, forKey: .claudeUsage)) ?? nil
        localUsage = (try? c.decodeIfPresent(LocalUsage.self, forKey: .localUsage)) ?? nil
        moneyPicks = ((try? c.decodeIfPresent(MoneyPicks.self, forKey: .moneyPicks)) ?? nil)?.picks ?? []
        threads = cloud?.threads ?? []
    }

    /// Who's using the graphics card right now; nil without a GPU reading.
    public var gpuShare: GpuShare? {
        // The server's named reading when there is one; else the guess.
        if let gpu, let share = GpuShare.from(gpu) { return share }
        let gauge = metrics.first { $0.id == "gpu" }
        return GpuShare.from(usedGb: gauge?.value, totalGb: gauge?.total, models: models, users: gpuUsers)
    }

    /// Services that are down or struggling: the app's alert banner.
    public var alerts: [Service] {
        services.filter { $0.status == "down" || $0.status == "degraded" }
    }

    /// The first thermostat Home Assistant knows about, if any.
    /// Devices worth a tile on Today: answering, and not scenes or scripts.
    public var homeTiles: [Device] {
        (home?.devices ?? []).filter { device in
            device.isAvailable && ["climate", "light", "media", "switch", "fan", "lock", "cover"].contains(device.kind)
        }
    }

    public var thermostat: Device? {
        home?.devices.first { $0.kind == "climate" }
    }
}

/// One thing on today's agenda: a calendar event or a Jarvis job.
public struct AgendaItem: Decodable, Identifiable, Sendable {
    public let id: String
    public let at: String
    public let title: String
    public let detail: String?
    public let allDay: Bool?
}

/// Jarvis's greeting line and the tasks he offers to do.
public struct Offers: Decodable, Sendable {
    public let greeting: String?
    public let offers: [Offer]
}

/// One offer card: Start sends `startText` to the chat, Hide drops it.
public struct Offer: Decodable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let body: String
    public let startText: String
}

/// Devices and weather from Home Assistant.
public struct Home: Decodable, Sendable {
    public let devices: [Device]
    public let weather: Weather?
    public let sun: Sun?
    /// Sensor readings, the ones needing a look first. Missing on an older
    /// server.
    public let readings: [Reading]?
    /// Hourly forecast, up to 12 hours. Missing on an older server.
    public let forecast: [ForecastHour]?
    /// What the lights draw right now, in watts.
    public let powerWatts: Int?
    /// Saved places the phone watches for arrive and leave (Home Assistant
    /// zones). Missing on an older server.
    public let places: [Place]?

    enum CodingKeys: String, CodingKey { case devices, weather, sun, readings, forecast, powerWatts, places }

    /// A section that won't decode reads as missing, not as a failure.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        devices = (try? c.decodeIfPresent([Device].self, forKey: .devices)) ?? []
        weather = try? c.decodeIfPresent(Weather.self, forKey: .weather)
        sun = try? c.decodeIfPresent(Sun.self, forKey: .sun)
        readings = try? c.decodeIfPresent([Reading].self, forKey: .readings)
        forecast = try? c.decodeIfPresent([ForecastHour].self, forKey: .forecast)
        places = try? c.decodeIfPresent([Place].self, forKey: .places)
        powerWatts = (try? c.decodeIfPresent(Int.self, forKey: .powerWatts)) ?? (try? c.decodeIfPresent(Double.self, forKey: .powerWatts)).flatMap { $0.map { Int($0.rounded()) } }
    }
}

/// One hour of the forecast.
public struct ForecastHour: Decodable, Sendable, Equatable {
    public let at: String
    public let condition: String
    public let temperature: Double?
    public let low: Double?
    /// Chance of rain, percent.
    public let rain: Double?
}

/// One calendar event (the cloud digest's calendar).
public struct CalendarEvent: Decodable, Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let start: String
    public let end: String?
    public let allDay: Bool?
    public let location: String?

    public init(id: String, title: String, start: String, end: String?, allDay: Bool? = false, location: String? = nil) {
        self.id = id; self.title = title; self.start = start; self.end = end; self.allDay = allDay; self.location = location
    }
}

/// One Home Assistant sensor: a room's temperature or humidity, a door or
/// window, motion, or a battery.
public struct Reading: Decodable, Identifiable, Sendable {
    public let id: String
    public let name: String
    /// temperature, humidity, door, window, motion or battery.
    public let kind: String
    /// A number as text ("70.5"), or "open", "detected", "low".
    public let value: String
    public let unit: String?
}

/// Today's sunrise and sunset (ISO times).
public struct Sun: Decodable, Sendable {
    public let rising: String?
    public let setting: String?
}

/// The outside weather.
public struct Weather: Decodable, Sendable {
    public let condition: String
    public let temperature: Double?
    public let unit: String
    /// Percent.
    public let humidity: Double?
    /// In Home Assistant's own unit (`windUnit`).
    public let wind: Double?
    public let windUnit: String?
}

/// One Home Assistant device: a light, switch, fan, speaker, scene or thermostat.
public struct Device: Decodable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let kind: String
    public let state: String
    /// False when Home Assistant can't reach it.
    public let available: Bool?
    /// Lights only, 0..1.
    public let brightness: Double?
    /// What's playing, or what a thermostat is doing ("heating").
    public let detail: String?
    public let current: Double?
    public let target: Double?
    /// Indoor humidity, percent (thermostats that report it).
    public let humidity: Double?

    /// True when it's on, playing, or (a thermostat) running a mode.
    /// Home Assistant can reach it.
    public var isAvailable: Bool {
        (available ?? true) && state != "unavailable" && state != "unknown"
    }

    public var isOn: Bool {
        if kind == "climate" { return state != "off" }
        return state == "on" || state == "playing"
    }
}

/// Money from Copilot, by way of the cloud digest. Amounts are US dollars;
/// a credit or loan balance is what's owed.
public struct Money: Decodable, Sendable {
    public let netWorth: Double?
    public let accounts: [Account]
    public let spending: Spending?
    /// Spending by category this month, with any budget set for it.
    public let categories: [Category]
    /// Anything worth a look: a big charge, a new subscription, a low balance.
    public let flags: [Flag]
    /// Newest first; a negative amount is money coming in.
    public let recent: [Transaction]

    enum CodingKeys: String, CodingKey { case netWorth, accounts, spending, categories, flags, recent }

    /// Any missing list reads as empty.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        netWorth = try? c.decodeIfPresent(Double.self, forKey: .netWorth)
        accounts = (try? c.decodeIfPresent([Account].self, forKey: .accounts)) ?? []
        spending = try? c.decodeIfPresent(Spending.self, forKey: .spending)
        categories = (try? c.decodeIfPresent([Category].self, forKey: .categories)) ?? []
        flags = (try? c.decodeIfPresent([Flag].self, forKey: .flags)) ?? []
        recent = (try? c.decodeIfPresent([Transaction].self, forKey: .recent)) ?? []
    }

    /// Cash on hand: every cash account added up.
    public var cash: Double {
        accounts.filter { $0.kind == "cash" }.reduce(0) { $0 + $1.balance }
    }

    /// Owed on cards right now.
    public var cardDebt: Double {
        accounts.filter { $0.kind == "credit" }.reduce(0) { $0 + $1.balance }
    }

    /// Budgeted categories already past their budget, worst first.
    public var overBudget: [Category] {
        categories
            .filter { ($0.budget ?? 0) > 0 && $0.spent > ($0.budget ?? 0) }
            .sorted { $0.spent / ($0.budget ?? 1) > $1.spent / ($1.budget ?? 1) }
    }

    public struct Category: Decodable, Sendable {
        public let name: String
        public let spent: Double
        public let budget: Double?
    }

    public struct Account: Decodable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let kind: String
        public let balance: Double
    }

    public struct Spending: Decodable, Sendable {
        public let thisMonth: Double
        public let lastMonthToDate: Double?
        public let budget: Double?
    }

    public struct Flag: Decodable, Identifiable, Sendable {
        public let id: String
        public let text: String
    }

    public struct Transaction: Decodable, Identifiable, Sendable {
        public let id: String
        public let date: String
        public let merchant: String
        public let amount: Double
        /// Copilot's category; "" or "Other" means not sorted yet.
        public var category: String? = nil
        /// Which account, when the digest says.
        public var account: String? = nil
        public var accountId: String? = nil
        public var pending: Bool? = nil
        /// regular, income or transfer, when the digest says.
        public var type: String? = nil

        public init(id: String, date: String, merchant: String, amount: Double, category: String? = nil, type: String? = nil) {
            self.id = id; self.date = date; self.merchant = merchant; self.amount = amount; self.category = category; self.type = type
        }
    }
}

/// "$1,234" (no cents), for money on a small screen.
public enum MoneyText {
    public static func dollars(_ amount: Double) -> String {
        let format = NumberFormatter()
        format.numberStyle = .currency
        format.currencyCode = "USD"
        format.locale = Locale(identifier: "en_US")
        format.maximumFractionDigits = 0
        return format.string(from: NSNumber(value: amount.rounded())) ?? "$\(Int(amount))"
    }
}

/// One service on the PC and how it's doing.
public struct Service: Decodable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let detail: String
    public let status: String
}

/// Background work Dylan sent Jarvis off to do.
public struct Jobs: Decodable, Sendable {
    public let running: [RunningTask]
    /// What Lookout is keeping an eye on.
    public let lookout: Lookout?
    /// How many messages Jarvis has sent today.
    public let messenger: Messenger?
    /// His regular jobs (Lookout, Messenger, Nightly…) and how each last went.
    public let jobs: [JobRecord]
    /// What ended today, newest first; nil from an older Jarvis.
    public let finished: [FinishedJob]?

    enum CodingKeys: String, CodingKey { case running, lookout, messenger, jobs, finished }

    /// An older Jarvis has no `running` list; read that as none. Lookout and
    /// Messenger are optional and skipped if they won't decode.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        running = try c.decodeIfPresent([RunningTask].self, forKey: .running) ?? []
        lookout = try? c.decodeIfPresent(Lookout.self, forKey: .lookout)
        messenger = try? c.decodeIfPresent(Messenger.self, forKey: .messenger)
        jobs = ((try? c.decodeIfPresent([Maybe].self, forKey: .jobs)) ?? nil)?.compactMap(\.job) ?? []
        finished = ((try? c.decodeIfPresent([MaybeFinished].self, forKey: .finished)) ?? nil)?.compactMap(\.job)
    }

    /// One finished job that may or may not decode.
    private struct MaybeFinished: Decodable {
        let job: FinishedJob?
        init(from decoder: Decoder) throws { job = try? FinishedJob(from: decoder) }
    }

    /// The Recently finished rows: from `finished` when Jarvis sends it
    /// (Live, Failed, No change needed), else from the jobs' last runs.
    public func finishedRows(now: Date = Date()) -> [(id: String, name: String, word: String, at: Date?, model: String?, detail: String?)] {
        if let finished {
            return finished.map { ($0.id, $0.label, $0.word, $0.finishedAt.flatMap(AgendaTime.parse), $0.model, nil) }
        }
        return recentlyFinished(now: now).map { ($0.job.id, $0.job.name, $0.word, $0.at, $0.job.model, $0.job.lastResult) }
    }

    /// One job that may or may not decode.
    private struct Maybe: Decodable {
        let job: JobRecord?
        init(from decoder: Decoder) throws { job = try? JobRecord(from: decoder) }
    }

    /// Jobs that finished in the last `hours`, newest first, with a result
    /// word: "Done", or "Failed" for an error. Running and paused ones are
    /// left out.
    public func recentlyFinished(now: Date = Date(), hours: Double = 24) -> [(job: JobRecord, word: String, at: Date)] {
        jobs.compactMap { job in
            guard job.status != "running", job.status != "paused", let raw = job.lastRun, let at = AgendaTime.parse(raw) else { return nil }
            guard now.timeIntervalSince(at) <= hours * 3600, at <= now.addingTimeInterval(60) else { return nil }
            return (job, job.status == "error" ? "Failed" : "Done", at)
        }
        .sorted { $0.at > $1.at }
    }
}

/// Lookout: what it checked last, what it's watching, what it held back.
public struct Lookout: Decodable, Sendable {
    public let checks: [String]
    public let watching: [String]
    /// How many things it decided not to bother Dylan with (the texts are
    /// private and never shown on the TV).
    public let heldBackCount: Int

    enum CodingKeys: String, CodingKey { case checks, watching, heldBack }
    private struct Held: Decodable {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        checks = (try? c.decodeIfPresent([String].self, forKey: .checks)) ?? []
        watching = (try? c.decodeIfPresent([String].self, forKey: .watching)) ?? []
        heldBackCount = ((try? c.decodeIfPresent([Held].self, forKey: .heldBack)) ?? []).count
    }
}

/// Messenger: messages sent today against the daily cap, and quiet hours.
public struct Messenger: Decodable, Sendable {
    public let sentToday: Int
    public let cap: Int?
    public let quiet: String?
}

/// One step of a background task: what it was, and when it finished (nil
/// while it's the step still going).
public struct JobStep: Decodable, Equatable, Sendable {
    public let text: String
    public let at: String?
    public init(text: String, at: String?) { self.text = text; self.at = at }
}

/// The task details drawer's checklist (Dylan 2026-11-30: "a checklist of
/// things its done, how long it took, and when those tasks were finished").
public enum JobTimeline {
    public struct Row: Equatable, Sendable {
        public let text: String
        /// Finished, or still going.
        public let done: Bool
        public let at: Date?
        /// How long this step took, from the step before (or the start).
        public let took: String?

        /// Public so the app can show the one-line step an older Jarvis sends.
        public init(text: String, done: Bool, at: Date?, took: String?) {
            self.text = text
            self.done = done
            self.at = at
            self.took = took
        }
    }

    /// Each step with its finish time and how long it took.
    public static func rows(_ steps: [JobStep], startedAt: String?) -> [Row] {
        var previous = startedAt.flatMap(ISODate.parse)
        return steps.map { step in
            let at = step.at.flatMap(ISODate.parse)
            let took = at.flatMap { end in previous.map { duration(end.timeIntervalSince($0)) } }
            if let at { previous = at }
            return Row(text: step.text, done: at != nil, at: at, took: took)
        }
    }

    /// "12 s", "4 min", "4 min 10 s", "1 h 5 min".
    public static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        if s < 60 { return "\(s) s" }
        if s < 3600 { return s % 60 == 0 || s >= 600 ? "\(s / 60) min" : "\(s / 60) min \(s % 60) s" }
        return "\(s / 3600) h \(s % 3600 / 60) min"
    }
}

/// Something Jarvis finished today.
public struct FinishedJob: Decodable, Identifiable, Sendable {
    public let id: String
    public let label: String
    /// live, failed or nothing.
    public let state: String
    public let finishedAt: String?
    public let model: String?
    /// When it started, and what it did step by step, when Jarvis says.
    public var startedAt: String? = nil
    public var steps: [JobStep]? = nil

    /// The result in plain words: "Live", "Failed", "No change needed".
    public var word: String {
        switch state {
        case "live": return "Live"
        case "failed": return "Failed"
        case "nothing": return "No change needed"
        case "stopped": return "Stopped"
        default: return state.prefix(1).uppercased() + state.dropFirst()
        }
    }
}

/// One of Jarvis's regular jobs, as the snapshot lists it.
public struct JobRecord: Decodable, Identifiable, Sendable {
    public let id: String
    public let name: String
    /// ok, running, error or paused.
    public let status: String
    public let lastRun: String?
    /// One plain sentence about the last run.
    public let lastResult: String?
    /// The model doing it (same raw names as chat turns); nil for plain code.
    public let model: String?
    /// When it runs next (ISO), when Jarvis says.
    public var nextRun: String? = nil

    public init(id: String, name: String, status: String, lastRun: String?, lastResult: String?, model: String? = nil) {
        self.id = id; self.name = name; self.status = status; self.lastRun = lastRun; self.lastResult = lastResult; self.model = model
    }
}

public struct RunningTask: Decodable, Identifiable, Sendable {
    public let id: String
    public let label: String
    /// "running" or "queued".
    public let state: String
    /// When it started (ISO), if Jarvis said.
    public let startedAt: String?
    /// The model doing it ("claude-opus-5-5"); nil for plain code.
    public let model: String?
    /// Where it's at, one plain line ("Running tests"); nil when unsaid.
    public let step: String?
    /// Whether Jarvis can stop it (POST /api/jarvis/jobs/stop). Absent on a
    /// server without stopping: then no Stop is offered at all.
    public var stoppable: Bool? = nil
    /// What it has done so far, step by step, when Jarvis says.
    public var steps: [JobStep]? = nil

    /// A swipe-to-stop is offered only when the server says it can.
    public var canStop: Bool { stoppable == true }

    public init(id: String, label: String, state: String, startedAt: String? = nil, model: String? = nil, step: String? = nil) {
        self.id = id
        self.label = label
        self.state = state
        self.startedAt = startedAt
        self.model = model
        self.step = step
    }

    /// True while it waits its turn.
    public var isQueued: Bool { state == "queued" }

    /// The one line under the name: the step when Jarvis says it, else
    /// the usual status ("Running for 4 min", "Queued").
    public func stepLine(now: Date = Date()) -> String {
        if let step = step?.trimmingCharacters(in: .whitespacesAndNewlines), !step.isEmpty { return step }
        return runningWords(now: now)
    }

    /// "Queued", "Just started", "Running for 4 min", "Running for 1 h 5 min".
    public func runningWords(now: Date = Date()) -> String {
        if state == "queued" { return "Queued" }
        guard let startedAt, let start = ISODate.parse(startedAt) else { return "Running" }
        let minutes = Int(now.timeIntervalSince(start) / 60)
        if minutes < 1 { return "Just started" }
        if minutes < 60 { return "Running for \(minutes) min" }
        return "Running for \(minutes / 60) h \(minutes % 60) min"
    }
}

public enum AgendaTime {
    /// "10:00 PM" for a timed item, "All day" for an all-day one, and the raw
    /// text when it isn't a date at all (Jarvis sometimes sends "Tonight").
    public static func label(at: String, allDay: Bool, timeZone: TimeZone = .current) -> String {
        if allDay { return "All day" }
        guard let date = parse(at) else { return at }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US")
        format.timeZone = timeZone
        format.dateFormat = "h:mm a"
        return format.string(from: date)
    }

    /// Reads an ISO 8601 time with or without fractional seconds.
    static func parse(_ text: String) -> Date? { ISODate.parse(text) }
}

/// Sleep and activity from the digest (Apple Health by way of the PC).
public struct Health: Decodable, Sendable {
    public let yesterday: Day?
    public let sleep: Sleep?

    public struct Day: Decodable, Sendable {
        public let steps: Int?
        public let activeKcal: Int?
    }

    public struct Sleep: Decodable, Sendable {
        public let asleepMin: Int?
        public let deepMin: Int?
        public let remMin: Int?

        enum CodingKeys: String, CodingKey {
            case asleepMin = "asleep_min", deepMin = "deep_min", remMin = "rem_min"
        }
    }
}

/// The snapshot's `model`: Jarvis's local model and whether it holds GPU memory.
public struct LocalModel: Decodable, Equatable, Sendable {
    public let name: String
    public let loaded: Bool
    public let vramGb: Double?
}

/// Today's food numbers from Jarvis's meal log (numbers only, never meals).
public struct Nutrition: Decodable, Equatable, Sendable {
    /// The Pacific-time day these are for, "2026-11-18".
    public let date: String
    public let eaten: Double
    public let goal: Double
    /// goal minus eaten; negative when over.
    public let left: Double
    public let burned: Double?
    public let protein: Double?
    public let proteinGoal: Double?
    /// Grams of fat and carbs today and their goals; nil on an older Jarvis or an empty day.
    public var fat: Double? = nil
    public var fatGoal: Double? = nil
    public var carbs: Double? = nil
    public var carbsGoal: Double? = nil

    public init(date: String, eaten: Double, goal: Double, left: Double, burned: Double? = nil, protein: Double? = nil, proteinGoal: Double? = nil) {
        self.date = date; self.eaten = eaten; self.goal = goal; self.left = left
        self.burned = burned; self.protein = protein; self.proteinGoal = proteinGoal
    }

    /// True when these are today's numbers: Pacific time and 6 AM days,
    /// like Jarvis (StatDay; before 6 AM, yesterday's food is still today's).
    public func isToday(now: Date = Date()) -> Bool {
        date == Diet.statToday(now)
    }

    /// "570 left", or "120 over" past the goal.
    public var leftWords: String {
        let n = Int(left.rounded())
        return n >= 0 ? "\(Self.number(n)) left" : "\(Self.number(-n)) over"
    }

    /// "1,180 of 1,750".
    public var ofGoalWords: String { "\(Self.number(Int(eaten.rounded()))) of \(Self.number(Int(goal.rounded())))" }

    /// "96 of 140 g", when both are known.
    public var proteinWords: String? {
        guard let protein, let proteinGoal else { return nil }
        return "\(Int(protein.rounded())) of \(Int(proteinGoal.rounded())) g"
    }

    /// How full the ring is, 0…1.
    public var fraction: Double { goal > 0 ? min(1, max(0, eaten / goal)) : 0 }

    static func number(_ n: Int) -> String {
        let format = NumberFormatter()
        format.numberStyle = .decimal
        format.locale = Locale(identifier: "en_US")
        return format.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// As a WatchConnectivity dictionary, and back.
    public var dictionary: [String: Any] {
        var out: [String: Any] = ["date": date, "eaten": eaten, "goal": goal, "left": left]
        if let burned { out["burned"] = burned }
        if let protein { out["protein"] = protein }
        if let proteinGoal { out["proteinGoal"] = proteinGoal }
        if let fat { out["fat"] = fat }
        if let fatGoal { out["fatGoal"] = fatGoal }
        if let carbs { out["carbs"] = carbs }
        if let carbsGoal { out["carbsGoal"] = carbsGoal }
        return out
    }

    public init?(dictionary: [String: Any]) {
        guard let date = dictionary["date"] as? String, let eaten = dictionary["eaten"] as? Double,
              let goal = dictionary["goal"] as? Double, let left = dictionary["left"] as? Double else { return nil }
        self.init(date: date, eaten: eaten, goal: goal, left: left, burned: dictionary["burned"] as? Double,
                  protein: dictionary["protein"] as? Double, proteinGoal: dictionary["proteinGoal"] as? Double)
        fat = dictionary["fat"] as? Double
        fatGoal = dictionary["fatGoal"] as? Double
        carbs = dictionary["carbs"] as? Double
        carbsGoal = dictionary["carbsGoal"] as? Double
    }
}

