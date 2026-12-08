// The complications' drawing, shared by the complications and the Watch
// app's debug gallery (screenshots without a real watch face).
import SwiftUI
import WidgetKit
import JarvisKit

/// One moment's complication data.
struct JarvisEntry: TimelineEntry {
    let date: Date
    let data: ComplicationData?
}

/// The orb as a complication glyph: a glowing core in a ring of dots.
struct OrbGlyph: View {
    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                Circle()
                    .frame(width: 3, height: 3)
                    .offset(y: -11)
                    .rotationEffect(.degrees(Double(i) * 45))
                    .opacity(i % 2 == 0 ? 1 : 0.5)
            }
            Circle()
                .fill(.blue.gradient)
                .frame(width: 12, height: 12)
        }
        .widgetAccentable()
    }
}

/// The big number every complication leads with (Dylan, 2026-12-07: "the
/// numbers should be bigger"): bold, rounded, digits that don't jiggle.
private func bigNumber(_ size: CGFloat) -> Font {
    .system(size: size, weight: .bold, design: .rounded).monospacedDigit()
}

/// Items around a ring, orange first then blue, with the orb's core in
/// the middle: how much needs Dylan and how much is running, at a glance
/// (Dylan, 2026-12-05: "more visual stuff like graphs and stuff vs words").
/// With `number`, the count sits big in the middle instead of the core.
struct DotRing: View {
    let orange: Int
    let blue: Int
    /// The most dots drawn; more shows as a full ring.
    var slots = 10
    /// The count to show in the middle; nil keeps the plain core.
    var number: Int? = nil

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let radius = side / 2 - 4
            let lit = min(orange + blue, slots)
            ZStack {
                ForEach(0..<slots, id: \.self) { i in
                    let angle = Angle.degrees(Double(i) / Double(slots) * 360 - 90)
                    Circle()
                        .fill(i < min(orange, slots) ? Color.orange : i < lit ? Color(red: 0.40, green: 0.70, blue: 1.0) : Color.white.opacity(0.18))
                        .frame(width: i < lit ? 5 : 3, height: i < lit ? 5 : 3)
                        .offset(x: cos(angle.radians) * radius, y: sin(angle.radians) * radius)
                }
                if let number {
                    Text("\(number)")
                        .font(bigNumber(side * 0.42))
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(orange > 0 ? Color.orange : number == 0 ? Color.white.opacity(0.5) : Color(red: 0.40, green: 0.70, blue: 1.0))
                        .widgetAccentable()
                } else {
                    Circle()
                        .fill(orange > 0 ? Color.orange.gradient : Color(red: 0.40, green: 0.70, blue: 1.0).gradient)
                        .frame(width: side * 0.3, height: side * 0.3)
                        .opacity(orange + blue == 0 ? 0.35 : 1)
                        .widgetAccentable()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// A row of dots for a count, the same colours: up to `slots`, then "+n".
struct DotRow: View {
    let count: Int
    let color: Color
    var slots = 8

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<min(count, slots), id: \.self) { _ in
                Circle().fill(color).frame(width: 7, height: 7)
            }
            if count == 0 { Circle().stroke(color.opacity(0.5), lineWidth: 1).frame(width: 7, height: 7) }
            if count > slots { Text("+\(count - slots)").font(.system(size: 10, weight: .semibold)).foregroundStyle(color) }
        }
    }
}

struct NeedsView: View {
    let entry: JarvisEntry
    let family: WidgetFamily

    var body: some View {
        let data = entry.data
        let stale = data?.isStale(now: entry.date) ?? true
        let need = stale ? 0 : data?.needCount ?? 0
        let running = stale ? 0 : data?.runningCount ?? 0
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                // The big number is what needs him, or what's running when nothing does.
                if stale { OrbGlyph().opacity(0.4) } else { DotRing(orange: need, blue: running, number: need > 0 ? need : running).padding(2) }
            }
        case .accessoryCorner:
            OrbGlyph()
                .widgetLabel {
                    Gauge(value: Double(min(need, 5)), in: 0...5) { Text("Need") }
                        .gaugeStyle(.accessoryLinear)
                        .tint(.orange)
                }
        case .accessoryInline:
            Text(data?.summary(now: entry.date) ?? "Open Jarvis to update")
        default:
            HStack(spacing: 10) {
                DotRing(orange: need, blue: running).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("\(stale ? "–" : "\(need)")").font(bigNumber(20)).foregroundStyle(.orange).frame(minWidth: 22, alignment: .leading)
                        DotRow(count: need, color: .orange)
                    }
                    HStack(spacing: 6) {
                        Text("\(stale ? "–" : "\(running)")").font(bigNumber(20)).foregroundStyle(Color(red: 0.40, green: 0.70, blue: 1.0)).frame(minWidth: 22, alignment: .leading)
                        DotRow(count: running, color: Color(red: 0.40, green: 0.70, blue: 1.0))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// How long until an event, as a bar that fills over the last hour: empty
/// an hour out (or more), full at the start. The range starts an hour
/// before, not now, so 40 minutes out already reads a third full.
private func countdown(to start: Date, from now: Date) -> ClosedRange<Date> {
    start.addingTimeInterval(-3600)...start
}

struct NextView: View {
    let entry: JarvisEntry
    let family: WidgetFamily

    var body: some View {
        let next = entry.data?.nextLine(now: entry.date)
        let start = entry.data?.nextStart(now: entry.date)
        switch family {
        case .accessoryInline:
            Text(next.map { "\($0.title) · \($0.time)" } ?? "Nothing else today")
        default:
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: "calendar").font(.caption2.weight(.semibold)).widgetAccentable()
                    Text(next?.time ?? "Free").font(bigNumber(22)).minimumScaleFactor(0.7).widgetAccentable()
                }
                Text(next?.title ?? "Nothing else today").font(.caption).lineLimit(1)
                // Fills as it gets closer: empty an hour out, full at the start.
                if let start {
                    ProgressView(timerInterval: countdown(to: start, from: entry.date), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.linear)
                        .tint(.blue)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}


/// Calories left today: a ring of eaten against the goal with the number
/// left big inside; the wide size has the number left big beside bars for
/// calories eaten, protein and fat; "570 kcal left" inline. Over the goal it says "120 over". Old or
/// missing numbers say "Open Jarvis to update".
struct CaloriesView: View {
    let entry: JarvisEntry
    let family: WidgetFamily

    var body: some View {
        let food = entry.data?.calories(now: entry.date)
        switch family {
        case .accessoryCircular:
            if let food {
                Gauge(value: food.fraction) {
                    Text("kcal")
                } currentValueLabel: {
                    Text(food.left >= 0 ? "\(Int(food.left.rounded()))" : "+\(Int((-food.left).rounded()))")
                        .font(bigNumber(17))
                        .minimumScaleFactor(0.6)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(food.left >= 0 ? .green : .orange)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "fork.knife").font(.title3)
                }
            }
        case .accessoryCorner:
            Image(systemName: "fork.knife")
                .widgetLabel {
                    Gauge(value: food?.fraction ?? 0) { Text("kcal") }
                        .gaugeStyle(.accessoryLinear)
                        .tint(food.map { $0.left >= 0 ? Color.green : .orange } ?? .gray)
                }
        case .accessoryInline:
            Text(food.map { $0.leftWords.replacingOccurrences(of: " left", with: " kcal left").replacingOccurrences(of: " over", with: " kcal over") } ?? "Open Jarvis to update")
        default:
            if let food {
                // Calories left big on the left, the bars beside it.
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(food.left >= 0 ? "\(Int(food.left.rounded()))" : "+\(Int((-food.left).rounded()))")
                            .font(bigNumber(28))
                            .minimumScaleFactor(0.6)
                            .foregroundStyle(food.left >= 0 ? Color.green : Color.orange)
                            .widgetAccentable()
                        Text(food.left >= 0 ? "kcal left" : "kcal over").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    }
                    .fixedSize()
                    VStack(alignment: .leading, spacing: 3) {
                        MacroBar(symbol: "flame.fill", fraction: food.fraction, value: "\(Int(food.eaten.rounded()))", tint: food.left >= 0 ? .green : .orange)
                        if let p = food.protein, let g = food.proteinGoal, g > 0 {
                            MacroBar(symbol: "p.circle.fill", fraction: min(1, p / g), value: "\(Int(p.rounded()))g", tint: Color(red: 0.56, green: 0.77, blue: 0.92))
                        }
                        if let f = food.fat, let g = food.fatGoal ?? Optional(DietGoals.defaultFat), g > 0 {
                            MacroBar(symbol: "drop.fill", fraction: min(1, f / g), value: "\(Int(f.rounded()))g", tint: Color(red: 1.0, green: 0.62, blue: 0.30))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack { Image(systemName: "fork.knife"); Text("Open Jarvis to update").font(.caption) }
            }
        }
    }
}

/// One bar of the food rectangle: a symbol, the bar, the number.
struct MacroBar: View {
    let symbol: String
    let fraction: Double
    let value: String
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint).frame(width: 12)
            Gauge(value: min(max(fraction, 0), 1)) { EmptyView() }
                .gaugeStyle(.accessoryLinearCapacity)
                .tint(tint)
            Text(value).font(.system(size: 11, weight: .semibold).monospacedDigit()).frame(minWidth: 30, alignment: .trailing)
        }
    }
}

// MARK: The second set (Dylan, 2026-11-26: "do sleep score ring, claude
// usage, number of jobs running, diet ring, and next event")

/// A score's band colour, as on the phone's Sleep card.
private func sleepTint(_ score: Int) -> Color {
    switch score {
    case 85...: return Color(red: 0.35, green: 0.85, blue: 0.55)
    case 70..<85: return Color(red: 0.36, green: 0.78, blue: 0.98)
    case 55..<70: return Color(red: 1.0, green: 0.80, blue: 0.30)
    default: return Color(red: 1.0, green: 0.50, blue: 0.40)
    }
}

/// A score's band word, the same words Jarvis says (great 85+, good 70+,
/// fair 50+, poor).
private func sleepBand(_ score: Int) -> String {
    switch score {
    case 85...: return "Great"
    case 70..<85: return "Good"
    case 50..<70: return "Fair"
    default: return "Poor"
    }
}

/// Sleep score: a ring filled to last night's score, coloured by its band,
/// the score big inside.
struct SleepScoreView: View {
    let entry: JarvisEntry
    let family: WidgetFamily

    var body: some View {
        let sleep = entry.data?.sleep
        switch family {
        case .accessoryCircular:
            if let sleep {
                Gauge(value: Double(sleep.score), in: 0...100) {
                    Image(systemName: "bed.double.fill")
                } currentValueLabel: {
                    Text("\(sleep.score)").font(bigNumber(22)).minimumScaleFactor(0.6)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(sleepTint(sleep.score))
            } else {
                ZStack { AccessoryWidgetBackground(); Image(systemName: "bed.double.fill").font(.title3) }
            }
        case .accessoryCorner:
            Text(sleep.map { "\($0.score)" } ?? "–")
                .font(bigNumber(22))
                .foregroundStyle(sleep.map { sleepTint($0.score) } ?? .secondary)
                .widgetLabel {
                    Gauge(value: Double(sleep?.score ?? 0), in: 0...100) { Text("Sleep") }
                        .gaugeStyle(.accessoryLinear)
                        .tint(sleep.map { sleepTint($0.score) } ?? .gray)
                }
        case .accessoryInline:
            Text(sleep.map { "Sleep \($0.score)" + ($0.asleep.map { " · \($0)" } ?? "") } ?? "No sleep score yet")
        default:
            // The score big, its band and hours under it, the week's nights
            // as small bars beside (last night brightest).
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(sleep.map { "\($0.score)" } ?? "–")
                        .font(bigNumber(34))
                        .foregroundStyle(sleep.map { sleepTint($0.score) } ?? .secondary)
                        .widgetAccentable()
                    Text(sleep.map { [sleepBand($0.score), $0.asleep].compactMap { $0 }.joined(separator: " · ") } ?? "No score yet")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .fixedSize()
                SleepBars(scores: entry.data?.sleepTrend ?? [], height: 30)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The last nights' scores as little bars in their band colours.
struct SleepBars: View {
    let scores: [Int]
    var height: CGFloat = 40

    var body: some View {
        if scores.isEmpty {
            Image(systemName: "bed.double.fill").foregroundStyle(.secondary)
        } else {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(scores.enumerated()), id: \.offset) { i, score in
                    Capsule()
                        .fill(score > 0 ? sleepTint(score) : Color.white.opacity(0.2))
                        .frame(width: 6, height: max(4, height * CGFloat(score) / 100))
                        .opacity(i == scores.count - 1 ? 1 : 0.6)
                }
            }
            .frame(height: height, alignment: .bottom)
            .widgetAccentable()
        }
    }
}

/// Claude usage as percentages of the plan (Dylan, 2026-12-07: "more
/// informative maybe like a percentage"). The round slots show whichever of
/// the 5-hour session and the week is fuller, big inside its ring; the wide
/// size shows both, each a big percentage over its bar.
struct ClaudeUsageView: View {
    let entry: JarvisEntry
    let family: WidgetFamily
    private let tint = Color(red: 0.91, green: 0.69, blue: 0.42)

    var body: some View {
        let use = entry.data?.claude(now: entry.date)
        let fuller = fullest(use)
        switch family {
        case .accessoryCircular:
            if let fuller {
                Gauge(value: Double(fuller.pct), in: 0...100) {
                    Text(fuller.name)
                } currentValueLabel: {
                    percent(fuller.pct, size: 20)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(color(fuller.pct))
            } else {
                ZStack { AccessoryWidgetBackground(); Image(systemName: "sparkle").font(.title3) }
            }
        case .accessoryCorner:
            percent(fuller?.pct, size: 20)
                .foregroundStyle(color(fuller?.pct ?? 0))
                .widgetLabel {
                    Gauge(value: Double(fuller?.pct ?? 0), in: 0...100) { Text(fuller.map { "Claude \($0.name)" } ?? "Claude") }
                        .gaugeStyle(.accessoryLinear)
                        .tint(color(fuller?.pct ?? 0))
                }
        case .accessoryInline:
            Text(use.map { u in ["Claude", u.session.map { "\($0)% 5h" }, u.weekly.map { "\($0)% week" }].compactMap { $0 }.joined(separator: " · ") } ?? "Claude usage: open Jarvis")
        default:
            HStack(alignment: .top, spacing: 14) {
                column(use?.session, "5-hour")
                column(use?.weekly, "Week")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The fuller of the two limits and its short name; nil when neither is known.
    private func fullest(_ use: (session: Int?, weekly: Int?)?) -> (pct: Int, name: String)? {
        guard let use else { return nil }
        if let s = use.session, let w = use.weekly {
            if w > s { return (w, "wk") }
            return (s, "5h")
        }
        if let s = use.session { return (s, "5h") }
        if let w = use.weekly { return (w, "wk") }
        return nil
    }

    /// Orange from 80%, when Jarvis starts slowing his background work.
    private func color(_ pct: Int) -> Color {
        pct >= 80 ? .orange : tint
    }

    /// "62%" with the number big and the sign smaller; "–" when unknown.
    private func percent(_ pct: Int?, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(pct.map { "\($0)" } ?? "–").font(bigNumber(size))
            if pct != nil { Text("%").font(.system(size: size * 0.5, weight: .bold, design: .rounded)) }
        }
        .minimumScaleFactor(0.6)
    }

    /// One limit for the wide size: the big percentage, its name, its bar.
    private func column(_ pct: Int?, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            percent(pct, size: 26)
                .foregroundStyle(color(pct ?? 0))
                .widgetAccentable()
            Gauge(value: Double(pct ?? 0), in: 0...100) { EmptyView() }
                .gaugeStyle(.accessoryLinearCapacity)
                .tint(color(pct ?? 0))
            Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
        }
    }
}

/// Jobs running: Jarvis's blue count; the wide size names the first few.
struct JobsView: View {
    let entry: JarvisEntry
    let family: WidgetFamily
    private let blue = Color(red: 0.40, green: 0.70, blue: 1.0)

    var body: some View {
        let jobs = entry.data?.jobs(now: entry.date)
        let count = jobs.map { "\($0.count)" } ?? "–"
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                if let jobs { DotRing(orange: 0, blue: jobs.count, slots: 8, number: jobs.count).padding(2) } else { OrbGlyph().opacity(0.4) }
            }
        case .accessoryCorner:
            Text(count).font(bigNumber(22)).foregroundStyle(blue)
                .widgetLabel {
                    Gauge(value: Double(min(jobs?.count ?? 0, 5)), in: 0...5) { Text("Jobs") }
                        .gaugeStyle(.accessoryLinear)
                        .tint(blue)
                }
        case .accessoryInline:
            Text(jobs.map { $0.count == 0 ? "Jarvis is idle" : "\($0.count) running" + ($0.names.first.map { ": \($0)" } ?? "") } ?? "Open Jarvis to update")
        default:
            // A blue bar per running job, its name small on it.
            VStack(alignment: .leading, spacing: 3) {
                if let jobs, jobs.count > 0 {
                    ForEach(Array(jobs.names.prefix(3).enumerated()), id: \.offset) { _, name in
                        HStack(spacing: 5) {
                            Capsule().fill(blue).frame(width: 4, height: 12)
                            Text(name).font(.system(size: 12)).lineLimit(1)
                        }
                    }
                    if jobs.count > 3 { DotRow(count: jobs.count - 3, color: blue, slots: 6) }
                } else {
                    HStack(spacing: 6) {
                        DotRing(orange: 0, blue: 0, slots: 8).frame(width: 30, height: 30)
                        Text(jobs == nil ? "Open Jarvis to update" : "Idle").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Diet ring: calories outside, protein inside (the phone's layered ring),
/// what's left in the middle.
struct DietRingView: View {
    let entry: JarvisEntry
    let family: WidgetFamily

    var body: some View {
        let food = entry.data?.calories(now: entry.date)
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                if let food {
                    let protein = food.protein.flatMap { p in food.proteinGoal.map { g in g > 0 ? min(1, p / g) : 0 } } ?? 0
                    Circle().stroke(.white.opacity(0.18), lineWidth: 4).padding(3)
                    Circle().trim(from: 0, to: food.fraction)
                        .stroke(food.left >= 0 ? Color.green : Color.orange, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90)).padding(3)
                    Circle().stroke(.white.opacity(0.18), lineWidth: 4).padding(9)
                    Circle().trim(from: 0, to: protein)
                        .stroke(Color(red: 0.56, green: 0.77, blue: 0.92), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90)).padding(9)
                        .widgetAccentable()
                    Text(food.left >= 0 ? "\(Int(food.left.rounded()))" : "+\(Int((-food.left).rounded()))")
                        .font(bigNumber(12))
                        .minimumScaleFactor(0.6)
                } else {
                    Image(systemName: "fork.knife").font(.title3)
                }
            }
        default:
            CaloriesView(entry: entry, family: family)
        }
    }
}

/// Next event for the round slots: the time, under a calendar mark.
struct NextCircleView: View {
    let entry: JarvisEntry
    let family: WidgetFamily

    var body: some View {
        let next = entry.data?.nextLine(now: entry.date)
        switch family {
        case .accessoryCircular:
            if let start = entry.data?.nextStart(now: entry.date) {
                // A ring that fills over the last hour, the time inside.
                ProgressView(timerInterval: countdown(to: start, from: entry.date), countsDown: false) {
                    Image(systemName: "calendar")
                } currentValueLabel: {
                    Text(next.map { $0.time.replacingOccurrences(of: " AM", with: "").replacingOccurrences(of: " PM", with: "") } ?? "–")
                        .font(bigNumber(17))
                        .minimumScaleFactor(0.6)
                }
                .progressViewStyle(.circular)
                .tint(.blue)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "calendar").font(.title3).foregroundStyle(.secondary)
                }
            }
        case .accessoryCorner:
            Image(systemName: "calendar").widgetLabel(next.map { "\($0.time) \($0.title)" } ?? "Nothing else today")
        default:
            NextView(entry: entry, family: family)
        }
    }
}
