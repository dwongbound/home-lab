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

/// Items around a ring, orange first then blue, with the orb's core in
/// the middle: how much needs Dylan and how much is running, at a glance
/// (Dylan, 2026-12-05: "more visual stuff like graphs and stuff vs words").
struct DotRing: View {
    let orange: Int
    let blue: Int
    /// The most dots drawn; more shows as a full ring.
    var slots = 10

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
                Circle()
                    .fill(orange > 0 ? Color.orange.gradient : Color(red: 0.40, green: 0.70, blue: 1.0).gradient)
                    .frame(width: side * 0.3, height: side * 0.3)
                    .opacity(orange + blue == 0 ? 0.35 : 1)
                    .widgetAccentable()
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
                if stale { OrbGlyph().opacity(0.4) } else { DotRing(orange: need, blue: running).padding(2) }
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
                        Text("\(stale ? "–" : "\(need)")").font(.headline.monospacedDigit()).foregroundStyle(.orange).frame(minWidth: 16, alignment: .leading)
                        DotRow(count: need, color: .orange)
                    }
                    HStack(spacing: 6) {
                        Text("\(stale ? "–" : "\(running)")").font(.headline.monospacedDigit()).foregroundStyle(Color(red: 0.40, green: 0.70, blue: 1.0)).frame(minWidth: 16, alignment: .leading)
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
                    Text(next?.time ?? "Free").font(.headline.monospacedDigit()).widgetAccentable()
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
/// left inside; "570 left" over "1,180 of 1,750" (and protein) in the wide
/// size; "570 kcal left" inline. Over the goal it says "120 over". Old or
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
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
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
                // Bars like the phone's layered ring: calories, protein, then
                // fat and carbs when Jarvis has their goals.
                VStack(alignment: .leading, spacing: 3) {
                    MacroBar(symbol: "flame.fill", fraction: food.fraction, value: food.left >= 0 ? "\(Int(food.left.rounded()))" : "+\(Int((-food.left).rounded()))", tint: food.left >= 0 ? .green : .orange)
                    if let p = food.protein, let g = food.proteinGoal, g > 0 {
                        MacroBar(symbol: "p.circle.fill", fraction: min(1, p / g), value: "\(Int(p.rounded()))g", tint: Color(red: 0.56, green: 0.77, blue: 0.92))
                    }
                    if let f = food.fat, let g = food.fatGoal ?? Optional(DietGoals.defaultFat), g > 0 {
                        MacroBar(symbol: "drop.fill", fraction: min(1, f / g), value: "\(Int(f.rounded()))g", tint: Color(red: 1.0, green: 0.62, blue: 0.30))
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

/// Sleep score: a ring filled to last night's score, coloured by its band.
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
                    Text("\(sleep.score)").font(.system(size: 15, weight: .bold).monospacedDigit())
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(sleepTint(sleep.score))
            } else {
                ZStack { AccessoryWidgetBackground(); Image(systemName: "bed.double.fill").font(.title3) }
            }
        case .accessoryCorner:
            Text(sleep.map { "\($0.score)" } ?? "–")
                .font(.title3.weight(.bold))
                .foregroundStyle(sleep.map { sleepTint($0.score) } ?? .secondary)
                .widgetLabel {
                    Gauge(value: Double(sleep?.score ?? 0), in: 0...100) { Text("Sleep") }
                        .gaugeStyle(.accessoryLinear)
                        .tint(sleep.map { sleepTint($0.score) } ?? .gray)
                }
        case .accessoryInline:
            Text(sleep.map { "Sleep \($0.score)" + ($0.asleep.map { " · \($0)" } ?? "") } ?? "No sleep score yet")
        default:
            HStack(spacing: 10) {
                Gauge(value: Double(sleep?.score ?? 0), in: 0...100) { EmptyView() } currentValueLabel: {
                    Text(sleep.map { "\($0.score)" } ?? "–").font(.system(size: 14, weight: .bold).monospacedDigit())
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(sleep.map { sleepTint($0.score) } ?? .gray)
                // The week's nights as bars, last night brightest.
                SleepBars(scores: entry.data?.sleepTrend ?? [])
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The last nights' scores as little bars in their band colours.
struct SleepBars: View {
    let scores: [Int]

    var body: some View {
        if scores.isEmpty {
            Image(systemName: "bed.double.fill").foregroundStyle(.secondary)
        } else {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(scores.enumerated()), id: \.offset) { i, score in
                    Capsule()
                        .fill(score > 0 ? sleepTint(score) : Color.white.opacity(0.2))
                        .frame(width: 7, height: max(4, 40 * CGFloat(score) / 100))
                        .opacity(i == scores.count - 1 ? 1 : 0.6)
                }
            }
            .frame(height: 40, alignment: .bottom)
            .widgetAccentable()
        }
    }
}

/// Claude usage: the session limit as a ring; the wide size adds the week.
struct ClaudeUsageView: View {
    let entry: JarvisEntry
    let family: WidgetFamily
    private let tint = Color(red: 0.91, green: 0.69, blue: 0.42)

    var body: some View {
        let use = entry.data?.claude(now: entry.date)
        let session = use?.session ?? use?.weekly
        switch family {
        case .accessoryCircular:
            if let session {
                Gauge(value: Double(session), in: 0...100) {
                    Text(use?.session != nil ? "5h" : "wk")
                } currentValueLabel: {
                    Text("\(session)%").font(.system(size: 12, weight: .bold).monospacedDigit())
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(session >= 80 ? .orange : tint)
            } else {
                ZStack { AccessoryWidgetBackground(); Image(systemName: "sparkle").font(.title3) }
            }
        case .accessoryCorner:
            Image(systemName: "sparkle")
                .widgetLabel {
                    Gauge(value: Double(session ?? 0), in: 0...100) { Text("Claude") }
                        .gaugeStyle(.accessoryLinear)
                        .tint((session ?? 0) >= 80 ? .orange : tint)
                }
        case .accessoryInline:
            Text(use.map { u in ["Claude", u.session.map { "\($0)% session" }, u.weekly.map { "\($0)% week" }].compactMap { $0 }.joined(separator: " · ") } ?? "Claude usage: open Jarvis")
        default:
            // The 5-hour and the week as two rings side by side.
            HStack(spacing: 12) {
                ring(use?.session, "5h")
                ring(use?.weekly, "wk")
                Image(systemName: "sparkle").font(.title3).foregroundStyle(tint).widgetAccentable()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func ring(_ pct: Int?, _ name: String) -> some View {
        Gauge(value: Double(pct ?? 0), in: 0...100) { Text(name) } currentValueLabel: {
            Text(pct.map { "\($0)" } ?? "–").font(.system(size: 13, weight: .bold).monospacedDigit())
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint((pct ?? 0) >= 80 ? .orange : tint)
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
                if let jobs { DotRing(orange: 0, blue: jobs.count, slots: 8).padding(2) } else { OrbGlyph().opacity(0.4) }
            }
        case .accessoryCorner:
            Text(count).font(.title3.weight(.bold)).foregroundStyle(blue)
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
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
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
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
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
