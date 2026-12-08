// Claude (Dylan 2026-11-26, mockup approved): Jarvis's plan usage as two
// rings with reset times, tokens this week as bars and by kind of work;
// what's running and today's jobs; the Claude project threads. All read
// from the snapshot the app already loads, so it adds no requests.
// Dylan 2026-12-01: "change it to usage and add a toggle within it between
// claude and ornith. include the ornith stats": the screen is Usage, with a
// Claude | Ornith toggle on top; the Ornith side shows the local model's
// graphics card share, speed, calls and tokens, and the jobs it runs.
// Dylan 2026-12-01 11:09 AM: "i want another tab to compare them as a third
// one called vs": Claude | Ornith | VS, VS = split bars of tokens and calls
// today and this week, the week side by side, and each kind of work. The
// week bars pick a day for the breakdown under them (Dylan, 2026-12-04).
// Dylan 2026-11-26 5:27 PM: "show more information… like total cost" and
// "make the plots and graphs more interactive": cost tiles, a bar chart you
// tap or scrub for each day's numbers, tappable rings and kind rows.
import SwiftUI
import JarvisKit

struct ClaudeView: View {
    @ObservedObject var today: TodayModel
    /// One run of pages, swiped through in order (Dylan, 2026-12-01: "make
    /// the toggling more intuitive… swiping the screen should change tabs"):
    /// Claude's Plan, Schedule and Threads, then Ornith.
    @State private var page = 0
    /// The Claude page to go back to from Ornith.
    @State private var lastClaude = 0
    /// The bars show dollars instead of tokens.
    @State private var showCost = false
    /// Kinds opened to show their calls, tokens and dollars.
    @State private var opened: Set<String> = []
    /// The day picked on Claude's week bars; nil = the whole week.
    @State private var claudeDay: String?

    /// Claude's orange, as on the chat chip.
    static let claude = Color(red: 0xe8 / 255, green: 0x94 / 255, blue: 0x6a / 255)
    /// Ornith's blue, as on the "Jarvis (O)" chip.
    static let ornith = Theme.glacier
    private static let ornithPage = 3
    private static let vsPage = 4
    private static let claudeTabs = ["Plan", "Schedule", "Threads"]

    private var onOrnith: Bool { page == Self.ornithPage }
    private var onVs: Bool { page == Self.vsPage }

    var body: some View {
        VStack(spacing: 0) {
            // Claude's own tabs, as words with a sliding underline: plainly a
            // level below the Claude | Ornith switch in the title. Ornith has
            // one page, so the row says what it is instead.
            tabRow
            TabView(selection: $page) {
                pageList { usage }.tag(0)
                pageList { schedule }.tag(1)
                pageList { threads }.tag(2)
                pageList { OrnithUsage(snapshot: snapshot) }.tag(Self.ornithPage)
                pageList { VsUsage(claude: snapshot?.claudeUsage, ornith: snapshot?.localUsage) }.tag(Self.vsPage)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(Theme.sky.ignoresSafeArea())
        .navigationTitle("Usage")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The title is the switch: the picked brain in its own colour.
            ToolbarItem(placement: .principal) { brainSwitch }
        }
        .onChange(of: page) { _, new in
            Haptics.play(.tab)
            if new < Self.ornithPage { lastClaude = new }
        }
    }

    /// "Claude | Ornith | VS" in the title bar; the picked one is bold, in its
    /// colour, on a tinted pill.
    private var brainSwitch: some View {
        HStack(spacing: 4) {
            brainButton("Claude", symbol: "sparkle", tint: Self.claude, picked: page < Self.ornithPage) { lastClaude }
            brainButton("Ornith", symbol: "cpu", tint: Self.ornith, picked: onOrnith) { Self.ornithPage }
            brainButton("VS", symbol: "arrow.left.arrow.right", tint: Theme.frost, picked: onVs) { Self.vsPage }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Usage for")
    }

    private func brainButton(_ name: String, symbol: String, tint: Color, picked: Bool, to target: @escaping () -> Int) -> some View {
        Button {
            withAnimation(.snappy) { page = target() }
        } label: {
            // Icon and name laid out by hand: a Label in the title bar
            // shows its icon only.
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.caption.weight(.bold))
                Text(name).fixedSize()
            }
                .font(.subheadline.weight(picked ? .bold : .medium))
                .foregroundStyle(picked ? tint : Theme.frostDim)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(Capsule().fill(picked ? tint.opacity(0.18) : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    /// Plan · Schedule · Threads with an underline under the open one, or
    /// Ornith's one heading.
    @Namespace private var underline
    private var tabRow: some View {
        HStack(spacing: 0) {
            if onOrnith {
                Text("Local model on the PC")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Self.ornith)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .overlay(alignment: .bottom) { Capsule().fill(Self.ornith).frame(width: 60, height: 3) }
            } else if onVs {
                (Text("Claude").foregroundStyle(Self.claude) + Text("  vs  ").foregroundStyle(Theme.frostDim) + Text("Ornith").foregroundStyle(Self.ornith))
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            } else {
                ForEach(Array(Self.claudeTabs.enumerated()), id: \.offset) { index, name in
                    Button {
                        withAnimation(.snappy) { page = index }
                    } label: {
                        Text(name)
                            .font(.subheadline.weight(page == index ? .semibold : .regular))
                            .foregroundStyle(page == index ? Theme.frost : Theme.frostDim)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .overlay(alignment: .bottom) {
                                if page == index {
                                    Capsule().fill(Self.claude).frame(width: 44, height: 3)
                                        .matchedGeometryEffect(id: "line", in: underline)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(page == index ? .isSelected : [])
                }
            }
        }
        .padding(.horizontal, 16)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
        .animation(.snappy, value: page)
    }

    /// One page: a list in the screen's style.
    private func pageList<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        List { content() }
            .scrollContentBackground(.hidden)
    }

    private var snapshot: Snapshot? { today.snapshot }

    // MARK: Usage

    /// Rings (when Jarvis knows his limits), then tokens by day and by kind.
    @ViewBuilder private var usage: some View {
        if let use = snapshot?.claudeUsage {
            if !use.rings.isEmpty {
                Section("Plan usage") {
                    HStack {
                        ForEach(use.rings) { limit in
                            LimitRing(limit: limit, tint: limit.name == "session" ? Self.claude : Theme.glacier)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            Section("Cost") {
                CostTiles(use: use)
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            }
            let tokens = use.hasTokens && !showCost
            Section {
                if use.hasTokens {
                    Picker("Bars show", selection: $showCost) {
                        Text("Tokens").tag(false)
                        Text("Cost").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: showCost) { _, _ in Haptics.play(.tab) }
                }
                // Each bar stacked by kind, in the same colours as the rows below.
                let colors = KindColors.map((use.kinds(on: nil) ?? []).map(\.kind))
                WeekBars(days: use.days.map { day in
                    WeekBars.Bar(date: day.date, value: tokens ? Double(day.tokens ?? 0) : (day.usd ?? 0), words: Self.dayWords(day),
                                 parts: (day.kinds ?? []).map { WeekBars.Part(kind: $0.kind, value: tokens ? Double($0.tokens ?? 0) : ($0.usd ?? 0)) })
                }, tint: Self.claude, label: tokens ? "Tokens each day this week" : "Spend each day this week",
                   weekWords: Self.weekWords(use), picked: $claudeDay, colors: colors)
                    .padding(.vertical, 6)
                // The kinds follow the bars: the picked day, else the whole week.
                let kinds = use.kinds(on: claudeDay)
                if kinds == nil {
                    Text("Jarvis didn't break this day down.").foregroundStyle(Theme.frostDim).frame(minHeight: 44)
                }
                ForEach(kinds ?? []) { kind in
                    KindRow(kind: kind, top: kinds?.first, tokens: tokens, color: colors[kind.kind] ?? Self.claude, open: opened.contains(kind.kind))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Haptics.play(.tab)
                            withAnimation(.snappy) {
                                if opened.contains(kind.kind) { opened.remove(kind.kind) } else { opened.insert(kind.kind) }
                            }
                        }
                }
                .fullWidthSeparators()
            } header: {
                Text((tokens ? "Tokens " : "Spend ") + (claudeDay.map { WeekBars.heading($0) == "Today" ? "today" : "on " + WeekBars.heading($0) } ?? "this week"))
            } footer: {
                Text(use.rings.isEmpty
                     ? "Plan usage shows once Jarvis has made a Claude call since his last restart. Dollars are background jobs only, at API prices."
                     : "Dollars are background jobs only, at API prices.")
            }
        } else {
            empty("Jarvis isn't sharing his Claude use yet.")
        }
    }

    // MARK: Schedule

    /// Running now, then today's jobs by time with how each went.
    @ViewBuilder private var schedule: some View {
        let running = snapshot?.jobs?.running ?? []
        if !running.isEmpty {
            Section("Running now") {
                ForEach(running) { task in
                    HStack(spacing: 10) {
                        Circle().fill(Theme.glacier).frame(width: 9, height: 9)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(task.label).lineLimit(1)
                            Text(task.stepLine()).font(.caption).foregroundStyle(Theme.frostDim).lineLimit(1)
                        }
                        Spacer()
                        if let chip = ModelWording.jobChip(task.model) {
                            Text(chip.label).font(.caption).foregroundStyle(chip.tone == .claude ? Self.claude : Theme.glacier)
                        }
                    }
                    .frame(minHeight: 44)
                }
                .fullWidthSeparators()
            }
        }
        let rows = ScheduleRow.rows(snapshot?.jobs?.jobs ?? [])
        if rows.isEmpty && running.isEmpty {
            empty("No jobs from Jarvis yet.")
        } else if !rows.isEmpty {
            Section("Today") {
                ForEach(rows) { row in
                    HStack(spacing: 10) {
                        Circle().fill(row.tint).frame(width: 9, height: 9)
                        Text(row.name).lineLimit(1)
                        Spacer()
                        Text(row.when).font(.subheadline).foregroundStyle(row.isNext ? Theme.glacier : Theme.frostDim).monospacedDigit()
                    }
                    .frame(minHeight: 44)
                }
                .fullWidthSeparators()
            }
        }
    }

    // MARK: Threads

    /// A bar of thread states, then the threads, newest first.
    @ViewBuilder private var threads: some View {
        let list = (snapshot?.threads ?? []).sorted { ($0.lastActivityAt ?? "") > ($1.lastActivityAt ?? "") }
        if list.isEmpty {
            empty("No project threads in the digest yet.")
        } else {
            Section("Project threads") {
                StateBar(threads: list).padding(.vertical, 6)
                ForEach(list) { thread in
                    HStack(spacing: 10) {
                        Circle().fill(Self.tint(thread.state)).frame(width: 9, height: 9)
                        Text(thread.title).lineLimit(1)
                        Spacer()
                        Text(Self.ago(thread.lastActivityAt)).font(.subheadline).foregroundStyle(Theme.frostDim)
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(thread.stateWord)
                }
                .fullWidthSeparators()
            }
        }
    }

    /// "1.2M tokens · $1.00" for a day.
    /// The week's tokens and dollars, as dayWords puts a day's.
    private static func weekWords(_ use: ClaudeUsage) -> String {
        var parts: [String] = []
        if let t = use.weekTokens { parts.append(ClaudeUsage.tokenWords(t) + " tokens") }
        parts.append(ClaudeUsage.dollars(use.weekUSD))
        return parts.joined(separator: " · ")
    }

    private static func dayWords(_ day: ClaudeUsage.Day) -> String {
        var parts: [String] = []
        if let t = day.tokens { parts.append(ClaudeUsage.tokenWords(t) + " tokens") }
        parts.append(ClaudeUsage.dollars(day.usd ?? 0))
        return parts.joined(separator: " · ")
    }

    /// One quiet line when there's nothing to show.
    private func empty(_ words: String) -> some View {
        Text(words).foregroundStyle(Theme.frostDim).listRowBackground(Color.clear)
    }

    /// Blue = working, orange = needs Dylan, green = ready for review, grey otherwise.
    static func tint(_ state: String) -> Color {
        switch state {
        case "working": return Theme.glacier
        case "blocked": return Theme.ember
        case "review_ready": return Theme.moss
        case "failed": return Theme.rose
        default: return Theme.frostFaint
        }
    }

    /// "2m", "3h", "1d".
    static func ago(_ raw: String?, now: Date = Date()) -> String {
        guard let raw, let at = ISODate.parse(raw) else { return "" }
        let minutes = max(0, Int(now.timeIntervalSince(at) / 60))
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 1440 { return "\(minutes / 60)h" }
        return "\(minutes / 1440)d"
    }
}

/// One plan limit as a ring with its percent, name and reset time; a tap
/// flips between used and left, and the ring fills in when it first shows.
private struct LimitRing: View {
    let limit: ClaudeUsage.Limit
    let tint: Color
    @State private var showLeft = false
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var used: Int { min(max(limit.usedPct, 0), 100) }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.1), lineWidth: 11)
                Circle()
                    .trim(from: 0, to: shown ? CGFloat(used) / 100 : 0)
                    .stroke(tint, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(showLeft ? 100 - used : used)%").font(.title3.weight(.semibold)).monospacedDigit()
                        .contentTransition(.numericText())
                    Text(ClaudeUsage.limitName(limit.name) + (showLeft ? " left" : " used")).font(.caption2).foregroundStyle(Theme.frostDim)
                }
            }
            .frame(width: 100, height: 100)
            .contentShape(Circle())
            .onTapGesture {
                Haptics.play(.tab)
                withAnimation(.snappy) { showLeft.toggle() }
            }
            .onAppear {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.8)) { shown = true }
            }
            if let reset = ClaudeUsage.resetWords(limit.resetsAt) {
                Text(reset).font(.caption).foregroundStyle(Theme.frostDim)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A colour for each kind of work, the same in the stacked bars and the
/// rows under them, handed out biggest kind first.
enum KindColors {
    private static let palette: [Color] = [
        Color(red: 0.91, green: 0.69, blue: 0.42),
        Color(red: 0.40, green: 0.70, blue: 1.0),
        Color(red: 0.35, green: 0.85, blue: 0.55),
        Color(red: 0.78, green: 0.55, blue: 0.95),
        Color(red: 1.0, green: 0.50, blue: 0.40),
        Color(red: 0.30, green: 0.85, blue: 0.85),
        Color(red: 1.0, green: 0.80, blue: 0.30),
        Color(red: 0.95, green: 0.55, blue: 0.75),
    ]

    /// Kinds in order (biggest first) to their colours; past the palette they
    /// share a grey.
    static func map(_ kinds: [String]) -> [String: Color] {
        var out: [String: Color] = [:]
        for (index, kind) in kinds.enumerated() where out[kind] == nil {
            out[kind] = index < palette.count ? palette[index] : Color.white.opacity(0.45)
        }
        return out
    }
}

/// Seven bars for the week. Nothing picked: all solid and the week's total
/// above. Tap a bar (or slide across them) to pick that day, its numbers
/// above and the rest faded; tap the picked bar again to go back to the
/// whole week (Dylan, 2026-12-04). A dashed line marks the average.
struct WeekBars: View {
    /// One day's bar: its height and the words shown when it's picked.
    struct Bar: Identifiable {
        let date: String
        let value: Double
        let words: String
        /// The day split by kind of work, for a stacked bar; empty = one colour.
        var parts: [Part] = []
        var id: String { date }
    }

    /// One kind's slice of a day's bar.
    struct Part {
        let kind: String
        let value: Double
    }

    let days: [Bar]
    let tint: Color
    /// What VoiceOver calls the chart.
    let label: String
    /// The whole week's numbers, shown while no day is picked.
    let weekWords: String
    /// The picked day; nil = the whole week.
    @Binding var picked: String?
    /// Each kind's colour in the stacked bars (KindColors); none = plain bars.
    var colors: [String: Color] = [:]
    /// What was picked when the finger came down, so a tap on the same bar unpicks it.
    @State private var pickedAtStart: String?? = nil

    /// A day's bar: stacked by kind (biggest at the bottom) when Jarvis broke
    /// the day down (Dylan, 2026-12-08: "would be cool if the bar graph is
    /// stacked too by section"), else one colour.
    @ViewBuilder private func bar(_ day: Bar, top: Double) -> some View {
        let height = CGFloat(max(2, 64 * value(day) / top))
        let parts = day.parts.filter { $0.value > 0 }.sorted { $0.value > $1.value }
        let total = parts.reduce(0) { $0 + $1.value }
        if parts.isEmpty || total <= 0 || colors.isEmpty {
            RoundedRectangle(cornerRadius: 4)
                .fill(tint.opacity(solid(day) ? 1 : 0.4))
                .frame(height: height)
                .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 0) {
                ForEach(parts.reversed(), id: \.kind) { part in
                    Rectangle()
                        .fill(colors[part.kind] ?? tint)
                        .frame(height: height * CGFloat(part.value / total))
                }
            }
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .opacity(solid(day) ? 1 : 0.4)
        }
    }

    private func value(_ day: Bar) -> Double { day.value }

    private var current: Bar? {
        days.first { $0.date == picked }
    }

    /// Solid when it's the picked day, or when the whole week shows.
    private func solid(_ day: Bar) -> Bool { picked == nil || day.date == picked }

    /// "Today", or "Tue, Nov 25".
    static func heading(_ date: String) -> String {
        if date == ActivityDay.key(Date()) { return "Today" }
        guard let day = ActivityDay.date(date) else { return date }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US")
        format.dateFormat = "EEE, MMM d"
        return format.string(from: day)
    }

    var body: some View {
        let top = max(days.map(value).max() ?? 0, 1e-9)
        let average = days.isEmpty ? 0 : days.map(value).reduce(0, +) / Double(days.count)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(current.map { Self.heading($0.date) } ?? "This week").font(.subheadline.weight(.semibold))
                Spacer()
                Text(current?.words ?? weekWords).font(.subheadline).foregroundStyle(Theme.frostDim).monospacedDigit()
                    .contentTransition(.numericText())
            }
            GeometryReader { geo in
                let width = geo.size.width / CGFloat(max(days.count, 1))
                ZStack(alignment: .bottomLeading) {
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(days) { day in
                            bar(day, top: top)
                        }
                    }
                    // The week's average as a dashed line across the bars.
                    if average > 0 {
                        Path { path in
                            let y = 64 - 64 * average / top
                            path.move(to: CGPoint(x: 0, y: y))
                            path.addLine(to: CGPoint(x: geo.size.width, y: y))
                        }
                        .stroke(Theme.frostFaint, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .frame(height: 64)
                    }
                }
                .frame(height: 64, alignment: .bottom)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if pickedAtStart == nil { pickedAtStart = .some(picked) }
                        let index = min(max(Int(drag.location.x / width), 0), days.count - 1)
                        guard days.indices.contains(index), days[index].date != picked else { return }
                        Haptics.play(.tab)
                        withAnimation(.snappy(duration: 0.2)) { picked = days[index].date }
                    }
                    .onEnded { drag in
                        // A tap (not a slide) on the bar that was already picked: back to the week.
                        let index = min(max(Int(drag.location.x / width), 0), days.count - 1)
                        let tapped = abs(drag.translation.width) < 8 && days.indices.contains(index)
                        if tapped, case .some(.some(let before)) = pickedAtStart, days[index].date == before {
                            Haptics.play(.tab)
                            withAnimation(.snappy(duration: 0.2)) { picked = nil }
                        }
                        pickedAtStart = nil
                    })
            }
            .frame(height: 64)
            HStack(spacing: 6) {
                ForEach(days) { day in
                    Text(ClaudeUsage.dayLetter(day.date)).font(.caption2.weight(day.date == picked ? .bold : .regular))
                        .foregroundStyle(solid(day) ? Theme.frost : Theme.frostFaint)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(current.map { Self.heading($0.date) + ", " + $0.words } ?? "This week, " + weekWords)
        // Swipe up and down: the week, then each day in turn.
        .accessibilityAdjustableAction { direction in
            let at = days.firstIndex { $0.date == picked } ?? -1
            let next = direction == .increment ? at + 1 : at - 1
            if days.indices.contains(next) { picked = days[next].date } else if next < 0 { picked = nil }
        }
    }
}

/// Today's and the week's spend, tokens and calls as small tiles. No
/// "budget" (Dylan, 2026-11-27: "drop it … there's no cap"): the server's
/// `dailyUsd` isn't a real limit, so it isn't shown.
private struct CostTiles: View {
    let use: ClaudeUsage

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            tile("Today", ClaudeUsage.dollars(use.todayUSD), note: "background jobs", fill: nil)
            tile("This week", ClaudeUsage.dollars(use.weekUSD), note: "\(ClaudeUsage.dollars(use.dailyAverageUSD)) a day", fill: nil)
            tile("Month at this pace", ClaudeUsage.dollars(use.monthPaceUSD), note: "the daily average × 30", fill: nil)
            if let busiest = use.busiestDay {
                tile("Busiest day", ClaudeUsage.dollars(busiest.usd ?? 0), note: Self.weekday(busiest.date), fill: nil)
            }
            if let tokens = use.todayTokens { tile("Tokens today", ClaudeUsage.tokenWords(tokens), note: use.weekTokens.map { ClaudeUsage.tokenWords($0) + " this week" }, fill: nil) }
            if let calls = use.todayCalls { tile("Calls today", "\(calls)", note: "\(use.today.count) kinds of work", fill: nil) }
        }
    }

    /// "Tuesday" from "2026-11-25".
    private static func weekday(_ date: String) -> String? {
        guard let day = ActivityDay.date(date) else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US")
        format.dateFormat = "EEEE"
        return format.string(from: day)
    }

    /// A tile: name, big number, a note and, when given a fill, a thin bar.
    private func tile(_ title: String, _ value: String, note: String?, fill: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.frostDim)
            Text(value).font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
            if let fill {
                Capsule().fill(Color.white.opacity(0.1)).frame(height: 5)
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule().fill(fill > 1 ? Theme.rose : ClaudeView.claude).frame(width: geo.size.width * min(max(fill, 0), 1))
                        }
                    }
            }
            if let note { Text(note).font(.caption).foregroundStyle(Theme.frostDim).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
        .accessibilityElement(children: .combine)
    }
}

/// One kind of work: name, a short bar against the biggest, tokens and dollars.
private struct KindRow: View {
    let kind: ClaudeUsage.Kind
    let top: ClaudeUsage.Kind?
    let tokens: Bool
    /// The kind's colour in the stacked bars.
    let color: Color
    /// Opened by a tap: a second line with calls, tokens and dollars.
    var open = false

    private var share: Double {
        if tokens { return Double(kind.tokens ?? 0) / Double(max(top?.tokens ?? 1, 1)) }
        return (kind.usd ?? 0) / max(top?.usd ?? 1, 1e-9)
    }

    private var words: String {
        var parts: [String] = []
        if tokens, let t = kind.tokens { parts.append(ClaudeUsage.tokenWords(t)) }
        if let usd = kind.usd, usd > 0 { parts.append(String(format: "$%.2f", usd)) }
        return parts.joined(separator: " · ")
    }

    /// "9 calls · 900K tokens · $0.00".
    private var details: String {
        var parts: [String] = []
        if let calls = kind.calls { parts.append("\(calls) call" + (calls == 1 ? "" : "s")) }
        if let calls = kind.calls, calls > 0, let usd = kind.usd, usd > 0 { parts.append(ClaudeUsage.dollars(usd / Double(calls)) + " a call") }
        if let t = kind.tokens { parts.append(ClaudeUsage.tokenWords(t) + " tokens") }
        parts.append(ClaudeUsage.dollars(kind.usd ?? 0))
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(ClaudeUsage.kindName(kind.kind)).lineLimit(1)
                Spacer()
                Capsule().fill(Color.white.opacity(0.1)).frame(width: 60, height: 6)
                    .overlay(alignment: .leading) {
                        Capsule().fill(color).frame(width: 60 * min(max(share, 0), 1), height: 6)
                    }
                Text(words).font(.subheadline).foregroundStyle(Theme.frostDim).monospacedDigit()
            }
            if open {
                Text(details).font(.caption).foregroundStyle(Theme.frostDim).monospacedDigit()
                    .transition(.opacity)
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// The thread states as one split bar with a legend.
private struct StateBar: View {
    let threads: [ClaudeThread]

    var body: some View {
        let states = ["working", "blocked", "review_ready", "done"]
        let counts = states.map { state in (state, threads.filter { $0.state == state }.count) }.filter { $0.1 > 0 }
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(counts, id: \.0) { state, count in
                        Rectangle().fill(ClaudeView.tint(state))
                            .frame(width: max(0, geo.size.width * CGFloat(count) / CGFloat(max(threads.count, 1)) - 2))
                    }
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())
            HStack(spacing: 12) {
                ForEach(counts, id: \.0) { state, count in
                    HStack(spacing: 5) {
                        Circle().fill(ClaudeView.tint(state)).frame(width: 8, height: 8)
                        Text("\(threads.first { $0.state == state }?.stateWord ?? "") \(count)")
                    }
                    .font(.caption).foregroundStyle(Theme.frostDim)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One of today's job rows: done or failed with its time, or next up.
struct ScheduleRow: Identifiable {
    let id: String
    let name: String
    let when: String
    let tint: Color
    let isNext: Bool
    let sortKey: Date

    /// Jobs that ran today or run later today, in time order; the first
    /// one still to come reads "Next · 6:00 PM".
    static func rows(_ jobs: [JobRecord], now: Date = Date()) -> [ScheduleRow] {
        let calendar = Calendar.current
        var rows: [ScheduleRow] = []
        for job in jobs {
            if let raw = job.lastRun, let at = ISODate.parse(raw), calendar.isDate(at, inSameDayAs: now) {
                let failed = job.status == "error"
                rows.append(ScheduleRow(id: job.id + "-last", name: job.name, when: (failed ? "Failed · " : "") + time(at), tint: failed ? Theme.rose : Theme.moss, isNext: false, sortKey: at))
            }
            if let raw = job.nextRun, let at = ISODate.parse(raw), at > now, calendar.isDate(at, inSameDayAs: now) {
                rows.append(ScheduleRow(id: job.id + "-next", name: job.name, when: time(at), tint: Theme.frostFaint, isNext: false, sortKey: at))
            }
        }
        rows.sort { $0.sortKey < $1.sortKey }
        if let first = rows.firstIndex(where: { $0.sortKey > now }) {
            let row = rows[first]
            rows[first] = ScheduleRow(id: row.id, name: row.name, when: "Next · " + row.when, tint: Theme.glacier, isNext: true, sortKey: row.sortKey)
        }
        return rows
    }

    /// "6:00 PM".
    private static func time(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US")
        format.dateFormat = "h:mm a"
        return format.string(from: date)
    }
}

/// The Ornith side of Usage: what the local model holds on the graphics card
/// and how fast it writes, its calls and tokens this week and today by kind
/// of work, then the jobs that run on it. All from the snapshot.
private struct OrnithUsage: View {
    let snapshot: Snapshot?

    /// Ornith's blue, as on the "Jarvis (O)" chip.
    private let tint = Theme.glacier
    /// The day picked on the week bars; nil = the whole week.
    @State private var day: String?

    private var use: LocalUsage? { snapshot?.localUsage }

    /// What the local model holds on the card, in MB, from the snapshot's GPU users.
    private var heldMb: Double? {
        snapshot?.gpu?.users?.first { $0.kind == "local" }?.mb
    }

    /// The jobs that run on Ornith, from the scheduled list.
    private var jobs: [JobRecord] {
        (snapshot?.jobs?.jobs ?? []).filter { LocalUsage.isLocal($0.model) }
    }

    var body: some View {
        Section("Now") {
            HStack(spacing: 16) {
                CardRing(heldMb: heldMb, totalMb: snapshot?.gpu?.totalMb, loaded: snapshot?.localModel?.loaded ?? (heldMb != nil), tint: tint)
                VStack(alignment: .leading, spacing: 10) {
                    fact("Speed", use?.tokensPerSec.map { String(format: "%.0f tokens/s", $0) } ?? "Not measured")
                    fact("Calls today", use.map { "\($0.todayCalls)" } ?? "Not counted")
                    if let tokens = use?.todayTokens { fact("Tokens today", ClaudeUsage.tokenWords(tokens)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 8)
        }
        if let use {
            let tokens = use.hasTokens
            Section {
                // Each bar stacked by kind, in the same colours as the rows below.
                let colors = KindColors.map((use.kinds(on: nil) ?? []).map(\.kind))
                WeekBars(days: use.days.map { day in
                    WeekBars.Bar(date: day.date, value: tokens ? Double(day.tokens ?? 0) : Double(day.calls), words: Self.dayWords(day),
                                 parts: (day.kinds ?? []).map { WeekBars.Part(kind: $0.kind, value: tokens ? Double($0.tokens ?? 0) : Double($0.calls)) })
                }, tint: tint, label: tokens ? "Ornith's tokens each day this week" : "Ornith's calls each day this week",
                   weekWords: Self.weekWords(use), picked: $day, colors: colors)
                .padding(.vertical, 6)
                // The kinds follow the bars: the picked day, else the whole week.
                let kinds = use.kinds(on: day)
                if kinds == nil {
                    Text("Jarvis didn't break this day down.").foregroundStyle(Theme.frostDim).frame(minHeight: 44)
                }
                ForEach(kinds ?? []) { kind in
                    kindRow(kind, top: kinds?.first, tokens: tokens, color: colors[kind.kind] ?? tint)
                }
                .fullWidthSeparators()
            } header: {
                Text((tokens ? "Tokens " : "Calls ") + (day.map { WeekBars.heading($0) == "Today" ? "today" : "on " + WeekBars.heading($0) } ?? "this week"))
            }
        } else {
            Text("Jarvis isn't counting Ornith's calls yet.").foregroundStyle(Theme.frostDim).listRowBackground(Color.clear)
        }
        let rows = ScheduleRow.rows(jobs)
        if !rows.isEmpty {
            Section("Jobs on Ornith today") {
                ForEach(rows) { row in
                    HStack(spacing: 10) {
                        Circle().fill(row.tint).frame(width: 9, height: 9)
                        Text(row.name).lineLimit(1)
                        Spacer()
                        Text(row.when).font(.subheadline).foregroundStyle(row.isNext ? Theme.glacier : Theme.frostDim).monospacedDigit()
                    }
                    .frame(minHeight: 44)
                }
                .fullWidthSeparators()
            }
        }
    }

    /// The week's tokens and calls, as dayWords puts a day's.
    private static func weekWords(_ use: LocalUsage) -> String {
        var parts: [String] = []
        if let t = use.weekTokens { parts.append(ClaudeUsage.tokenWords(t) + " tokens") }
        parts.append("\(use.weekCalls) call" + (use.weekCalls == 1 ? "" : "s"))
        return parts.joined(separator: " · ")
    }

    /// "280K tokens · 52 calls" for a day.
    private static func dayWords(_ day: LocalUsage.Day) -> String {
        var parts: [String] = []
        if let t = day.tokens { parts.append(ClaudeUsage.tokenWords(t) + " tokens") }
        parts.append("\(day.calls) call" + (day.calls == 1 ? "" : "s"))
        return parts.joined(separator: " · ")
    }

    /// A small name over a number.
    private func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.frostDim)
            Text(value).font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    /// One kind of work: name, a short bar against the biggest, tokens or calls.
    private func kindRow(_ kind: LocalUsage.Kind, top: LocalUsage.Kind?, tokens: Bool, color: Color) -> some View {
        let share: Double
        let words: String
        if tokens {
            share = Double(kind.tokens ?? 0) / Double(max(top?.tokens ?? 1, 1))
            words = ClaudeUsage.tokenWords(kind.tokens ?? 0) + " · \(kind.calls)"
        } else {
            share = Double(kind.calls) / Double(max(top?.calls ?? 1, 1))
            words = "\(kind.calls)"
        }
        return HStack(spacing: 10) {
            Text(ClaudeUsage.kindName(kind.kind)).lineLimit(1)
            Spacer()
            Capsule().fill(Color.white.opacity(0.1)).frame(width: 60, height: 6)
                .overlay(alignment: .leading) {
                    Capsule().fill(color).frame(width: 60 * min(max(share, 0), 1), height: 6)
                }
            Text(words).font(.subheadline).foregroundStyle(Theme.frostDim).monospacedDigit()
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(kind.calls) calls")
    }
}

/// Ornith's share of the graphics card as a ring: GB held of the card's
/// total, or "Asleep" when it isn't loaded.
private struct CardRing: View {
    let heldMb: Double?
    let totalMb: Double?
    let loaded: Bool
    let tint: Color
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fill: Double {
        guard loaded, let heldMb, let totalMb, totalMb > 0 else { return 0 }
        return min(max(heldMb / totalMb, 0), 1)
    }

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: 11)
            Circle()
                .trim(from: 0, to: shown ? fill : 0)
                .stroke(tint, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                if loaded, let heldMb {
                    Text(String(format: "%.1f GB", heldMb / 1024)).font(.headline).monospacedDigit()
                    Text("of the card").font(.caption2).foregroundStyle(Theme.frostDim)
                } else {
                    Text(loaded ? "Loaded" : "Asleep").font(.headline)
                    Text("graphics card").font(.caption2).foregroundStyle(Theme.frostDim)
                }
            }
        }
        .frame(width: 100, height: 100)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.8)) { shown = true }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Claude and Ornith side by side: each number as one bar split orange and
/// blue, today and this week, the week's days as paired bars, and each kind
/// of work. Tokens where both count them, else calls.
private struct VsUsage: View {
    let claude: ClaudeUsage?
    let ornith: LocalUsage?

    var body: some View {
        if claude == nil && ornith == nil {
            Text("Neither brain's numbers have reached the app yet.").foregroundStyle(Theme.frostDim).listRowBackground(Color.clear)
        } else {
            if ornith == nil {
                Text("Ornith's numbers haven't reached the app yet, so it reads 0 for now.")
                    .font(.footnote).foregroundStyle(Theme.frostDim).listRowBackground(Color.clear)
            }
            Section {
                HStack(spacing: 10) {
                    savedTile("Today", ornith?.todaySavedUSD)
                    savedTile("This week", ornith?.weekSavedUSD)
                }
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            } header: {
                Text("Saved by Ornith")
            } footer: {
                Text("What Ornith's work would have cost on Claude at API prices.")
            }
            Section("Today") {
                SplitRow(title: "Tokens", left: claude?.todayTokens ?? 0, right: ornith?.todayTokens ?? 0, words: ClaudeUsage.tokenWords)
                SplitRow(title: "Calls", left: claude?.todayCalls ?? 0, right: ornith?.todayCalls ?? 0, words: { "\($0)" })
            }
            Section {
                SplitRow(title: "Tokens", left: claude?.weekTokens ?? 0, right: ornith?.weekTokens ?? 0, words: ClaudeUsage.tokenWords)
                PairedWeek(claude: claude?.days ?? [], ornith: ornith?.days ?? [])
                    .padding(.vertical, 6)
            } header: {
                Text("This week")
            }
            let kinds = kindRows
            if !kinds.isEmpty {
                Section("By kind of work today") {
                    ForEach(kinds, id: \.kind) { row in
                        SplitRow(title: ClaudeUsage.kindName(row.kind), left: row.claude, right: row.ornith, words: ClaudeUsage.tokenWords)
                    }
                    .fullWidthSeparators()
                }
            }
        }
    }

    /// A saving as a big blue number; a dash until Jarvis prices it.
    private func savedTile(_ title: String, _ usd: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.frostDim)
            Text(usd.map(ClaudeUsage.dollars) ?? "–")
                .font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(ClaudeView.ornith)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
        .accessibilityElement(children: .combine)
    }

    /// Every kind either brain did today, with each one's tokens, biggest first.
    private var kindRows: [(kind: String, claude: Int, ornith: Int)] {
        var rows: [String: (Int, Int)] = [:]
        for kind in claude?.today ?? [] { rows[kind.kind, default: (0, 0)].0 += kind.tokens ?? 0 }
        for kind in ornith?.today ?? [] { rows[kind.kind, default: (0, 0)].1 += kind.tokens ?? 0 }
        return rows.map { (kind: $0.key, claude: $0.value.0, ornith: $0.value.1) }
            .filter { $0.claude + $0.ornith > 0 }
            .sorted { $0.claude + $0.ornith > $1.claude + $1.ornith }
    }
}

/// One number for both brains: the name, Claude's figure in orange on the
/// left, Ornith's in blue on the right, and one bar split between them.
private struct SplitRow: View {
    let title: String
    let left: Int
    let right: Int
    let words: (Int) -> String

    private var share: Double {
        let total = left + right
        return total == 0 ? 0.5 : Double(left) / Double(total)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(words(left)).foregroundStyle(ClaudeView.claude).monospacedDigit()
                Spacer()
                Text(title).font(.subheadline).foregroundStyle(Theme.frostDim)
                Spacer()
                Text(words(right)).foregroundStyle(ClaudeView.ornith).monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            GeometryReader { geo in
                HStack(spacing: 2) {
                    Rectangle().fill(left + right == 0 ? Color.white.opacity(0.1) : ClaudeView.claude)
                        .frame(width: max(0, geo.size.width * share - 1))
                    Rectangle().fill(left + right == 0 ? Color.white.opacity(0.1) : ClaudeView.ornith)
                }
            }
            .frame(height: 8)
            .clipShape(Capsule())
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("Claude \(words(left)), Ornith \(words(right))")
    }
}

/// The week's days, each as an orange Claude bar beside a blue Ornith bar,
/// on one shared scale of tokens.
private struct PairedWeek: View {
    let claude: [ClaudeUsage.Day]
    let ornith: [LocalUsage.Day]

    /// Every date either list has, oldest first, the last seven.
    private var dates: [String] {
        Array(Set(claude.map(\.date) + ornith.map(\.date)).sorted().suffix(7))
    }

    private func claudeTokens(_ date: String) -> Double { Double(claude.first { $0.date == date }?.tokens ?? 0) }
    private func ornithTokens(_ date: String) -> Double { Double(ornith.first { $0.date == date }?.tokens ?? 0) }

    var body: some View {
        let top = max(dates.map { max(claudeTokens($0), ornithTokens($0)) }.max() ?? 0, 1)
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(dates, id: \.self) { date in
                    HStack(alignment: .bottom, spacing: 2) {
                        RoundedRectangle(cornerRadius: 3).fill(ClaudeView.claude)
                            .frame(height: max(2, 64 * claudeTokens(date) / top))
                        RoundedRectangle(cornerRadius: 3).fill(ClaudeView.ornith)
                            .frame(height: max(2, 64 * ornithTokens(date) / top))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 64, alignment: .bottom)
            HStack(spacing: 8) {
                ForEach(dates, id: \.self) { date in
                    Text(ClaudeUsage.dayLetter(date)).font(.caption2).foregroundStyle(Theme.frostFaint).frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tokens each day this week, Claude beside Ornith")
    }
}
