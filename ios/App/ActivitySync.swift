// Reads the Activity card's numbers from Apple Health on the iPhone (Dylan,
// 2026-11-24: "the health section on iphone app only pulls my steps…
// maybe theres more that can be pulled?"): today's Move, Exercise and Stand
// rings, a week of steps, resting heart rate and heart rate variability,
// 30 days of weight, cardio fitness, walking heart rate and flights.
//
// Read-only: nothing here is sent to Jarvis, logged or printed (what goes
// to Jarvis is App/HealthSync.swift, behind its own Settings switch). Asked once, from the card's own button, never at launch
// (the same rule as SleepSync). iPhone only, like SleepSync.
import Foundation
import HealthKit
import JarvisKit

@MainActor
final class ActivitySync: ObservableObject {
    static let shared = ActivitySync()

    private static let askedKey = "activity.asked"
    private let store = HKHealthStore()
    private var loading = false

    /// The latest reading; nil until the first load after Allow.
    @Published private(set) var glance: ActivityGlance?
    /// Whether he has been asked (the card then reads instead of asking).
    @Published private(set) var asked: Bool

    private init() {
        asked = UserDefaults.standard.bool(forKey: Self.askedKey)
    }

    /// Health exists here: the same test as sleep (iPhone, entitled).
    static var available: Bool { SleepSync.available }

    /// The quantity types the card reads.
    private static let quantities: [HKQuantityTypeIdentifier] = [
        .stepCount, .activeEnergyBurned, .appleExerciseTime, .restingHeartRate,
        .heartRateVariabilitySDNN, .walkingHeartRateAverage, .vo2Max, .bodyMass, .flightsClimbed,
    ]

    /// What it asks to read: those, plus the rings' goals and stand hours.
    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [HKObjectType.activitySummaryType()]
        for id in Self.quantities { types.insert(HKQuantityType(id)) }
        return types
    }

    /// "Show more" on the card: Health's own sheet, then the first read.
    func allow() async {
        guard Self.available else { return }
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
        } catch {
            // Asking failed (no capability in this build): stay on the old card.
            return
        }
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        asked = true
        await refresh()
    }

    /// Reads everything again; quiet when Health has nothing.
    func refresh(now: Date = Date()) async {
        guard Self.available, asked, !loading else { return }
        loading = true
        defer { loading = false }
        let calendar = Calendar.current
        // A day runs 6 AM to 6 AM (StatDay; Dylan, 2026-12-05): Health's
        // daily totals are bucketed from there, so 12-6 AM goes to yesterday.
        let today = StatDay.todayStart(now: now, calendar: calendar)
        let weekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let monthStart = calendar.date(byAdding: .day, value: -30, to: today) ?? today

        var glance = ActivityGlance()
        let kcal = HKUnit.kilocalorie()
        let bpm = HKUnit.count().unitDivided(by: .minute())
        glance.steps = await daily(.stepCount, .cumulativeSum, unit: .count(), from: weekStart, to: now)
        glance.moveKcal = await daily(.activeEnergyBurned, .cumulativeSum, unit: kcal, from: today, to: now).last
        glance.exerciseMin = await daily(.appleExerciseTime, .cumulativeSum, unit: .minute(), from: today, to: now).last
        glance.flights = await daily(.flightsClimbed, .cumulativeSum, unit: .count(), from: today, to: now).last
        glance.restingHR = await daily(.restingHeartRate, .discreteAverage, unit: bpm, from: weekStart, to: now)
        glance.hrv = await daily(.heartRateVariabilitySDNN, .discreteAverage, unit: .secondUnit(with: .milli), from: weekStart, to: now)
        glance.walkingHR = await daily(.walkingHeartRateAverage, .discreteAverage, unit: bpm, from: today, to: now).last
        glance.weightKg = await samples(.bodyMass, unit: .gramUnit(with: .kilo), from: monthStart, to: now)
        let vo2Unit = HKUnit.literUnit(with: .milli).unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute()))
        glance.vo2Max = await samples(.vo2Max, unit: vo2Unit, from: calendar.date(byAdding: .day, value: -180, to: today) ?? monthStart, to: now).last
        if let summary = await activitySummary(for: StatDay.day(now, calendar: calendar)) {
            glance.moveGoal = summary.activeEnergyBurnedGoal.doubleValue(for: kcal)
            glance.standHours = summary.appleStandHours.doubleValue(for: .count())
            glance.standGoal = summary.appleStandHoursGoal.doubleValue(for: .count())
            glance.exerciseGoal = summary.appleExerciseTimeGoal.doubleValue(for: .minute())
            // The ring's own numbers win when the watch has them.
            glance.moveKcal = summary.activeEnergyBurned.doubleValue(for: kcal)
            glance.exerciseMin = summary.appleExerciseTime.doubleValue(for: .minute())
        }
        self.glance = glance
    }

    // MARK: Days (the Activity screen)

    /// The last 14 days for the Activity screen, oldest first; nil until read.
    @Published private(set) var days: [ActivityDay]?

    /// Reads the last 14 days: rings from the watch, then each day's totals.
    func loadDays(now: Date = Date()) async {
        guard Self.available, asked else { days = []; return }
        let calendar = Calendar.current
        let keys = ActivityDay.keys(count: 14, now: now)
        // Buckets from 6 AM, so each total lands on its 6 AM day.
        guard let first = keys.first.flatMap({ ActivityDay.date($0) }).map({ StatDay.start(of: $0, calendar: calendar) }) else { return }
        var byKey = Dictionary(uniqueKeysWithValues: keys.map { ($0, ActivityDay(day: $0)) })
        let kcal = HKUnit.kilocalorie()
        let bpm = HKUnit.count().unitDivided(by: .minute())
        for summary in await activitySummaries(from: first, to: now) {
            guard let date = summary.dateComponents(for: calendar).date else { continue }
            let key = ActivityDay.key(date)
            guard var day = byKey[key] else { continue }
            day.moveKcal = summary.activeEnergyBurned.doubleValue(for: kcal)
            day.moveGoal = summary.activeEnergyBurnedGoal.doubleValue(for: kcal)
            day.exerciseMin = summary.appleExerciseTime.doubleValue(for: .minute())
            day.exerciseGoal = summary.appleExerciseTimeGoal.doubleValue(for: .minute())
            day.standHours = summary.appleStandHours.doubleValue(for: .count())
            day.standGoal = summary.appleStandHoursGoal.doubleValue(for: .count())
            byKey[key] = day
        }
        func fill(_ id: HKQuantityTypeIdentifier, _ option: HKStatisticsOptions, _ unit: HKUnit, _ set: (inout ActivityDay, Double) -> Void) async {
            for (date, value) in await dated(id, option, unit: unit, from: first, to: now) {
                let key = ActivityDay.key(StatDay.day(date, calendar: calendar))
                if var day = byKey[key] { set(&day, value); byKey[key] = day }
            }
        }
        await fill(.stepCount, .cumulativeSum, .count()) { $0.steps = $1 }
        await fill(.flightsClimbed, .cumulativeSum, .count()) { $0.flights = $1 }
        await fill(.restingHeartRate, .discreteAverage, bpm) { $0.restingHR = $1 }
        await fill(.heartRateVariabilitySDNN, .discreteAverage, .secondUnit(with: .milli)) { $0.hrv = $1 }
        await fill(.walkingHeartRateAverage, .discreteAverage, bpm) { $0.walkingHR = $1 }
        // Keep any hours already read for a day.
        let hours = Dictionary(uniqueKeysWithValues: (days ?? []).map { ($0.day, $0.hourlySteps) })
        days = keys.compactMap { key in
            var day = byKey[key]
            day?.hourlySteps = hours[key] ?? []
            return day
        }
    }

    /// Steps in each hour of one day, read when that day is shown. The day
    /// runs 6 AM to 6 AM, so slot 0 is 6 AM and the last six are after midnight.
    func loadHours(_ key: String) async {
        guard let start = ActivityDay.date(key).map({ StatDay.start(of: $0) }), let end = Calendar.current.date(byAdding: .day, value: 1, to: start),
              let index = days?.firstIndex(where: { $0.day == key }), days?[index].hourlySteps.isEmpty == true else { return }
        var hours = Array(repeating: 0.0, count: 24)
        for (date, value) in await dated(.stepCount, .cumulativeSum, unit: .count(), from: start, to: end, step: DateComponents(hour: 1)) {
            let slot = (Calendar.current.component(.hour, from: date) - StatDay.rolloverHour + 24) % 24
            if hours.indices.contains(slot) { hours[slot] += value }
        }
        if let index = days?.firstIndex(where: { $0.day == key }) { days?[index].hourlySteps = hours }
    }

    /// One value per interval (a day unless said), with the interval's start.
    /// (HealthSync reads the days it sends to Jarvis with this too.)
    func dated(_ id: HKQuantityTypeIdentifier, _ option: HKStatisticsOptions, unit: HKUnit, from: Date, to: Date, step: DateComponents = DateComponents(day: 1)) async -> [(Date, Double)] {
        await withCheckedContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate)
            let query = HKStatisticsCollectionQuery(quantityType: HKQuantityType(id), quantitySamplePredicate: predicate, options: option,
                                                    anchorDate: from, intervalComponents: step)
            query.initialResultsHandler = { _, results, _ in
                var values: [(Date, Double)] = []
                results?.enumerateStatistics(from: from, to: to) { stats, _ in
                    let quantity = option == .cumulativeSum ? stats.sumQuantity() : stats.averageQuantity()
                    if let quantity, quantity.is(compatibleWith: unit) { values.append((stats.startDate, quantity.doubleValue(for: unit))) }
                }
                continuation.resume(returning: values)
            }
            store.execute(query)
        }
    }

    /// The watch's ring summaries for each day in the range.
    private func activitySummaries(from: Date, to: Date) async -> [HKActivitySummary] {
        await withCheckedContinuation { continuation in
            let calendar = Calendar.current
            var start = calendar.dateComponents([.era, .year, .month, .day], from: from)
            var end = calendar.dateComponents([.era, .year, .month, .day], from: to)
            start.calendar = calendar
            end.calendar = calendar
            let predicate = HKQuery.predicate(forActivitySummariesBetweenStart: start, end: end)
            let query = HKActivitySummaryQuery(predicate: predicate) { _, summaries, _ in
                continuation.resume(returning: summaries ?? [])
            }
            store.execute(query)
        }
    }

    // MARK: Reading

    /// One value per day from `from` to `to` (days with no data left out).
    private func daily(_ id: HKQuantityTypeIdentifier, _ option: HKStatisticsOptions, unit: HKUnit, from: Date, to: Date) async -> [Double] {
        await withCheckedContinuation { continuation in
            let type = HKQuantityType(id)
            let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate)
            let query = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: predicate, options: option,
                                                    anchorDate: from, intervalComponents: DateComponents(day: 1))
            query.initialResultsHandler = { _, results, _ in
                var values: [Double] = []
                results?.enumerateStatistics(from: from, to: to) { stats, _ in
                    let quantity = option == .cumulativeSum ? stats.sumQuantity() : stats.averageQuantity()
                    if let quantity, quantity.is(compatibleWith: unit) { values.append(quantity.doubleValue(for: unit)) }
                }
                continuation.resume(returning: values)
            }
            store.execute(query)
        }
    }

    /// Every reading in the range, oldest first.
    private func samples(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async -> [Double] {
        await withCheckedContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
            let sort = [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            let query = HKSampleQuery(sampleType: HKQuantityType(id), predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: sort) { _, results, _ in
                let values = (results ?? []).compactMap { sample -> Double? in
                    guard let quantity = (sample as? HKQuantitySample)?.quantity, quantity.is(compatibleWith: unit) else { return nil }
                    return quantity.doubleValue(for: unit)
                }
                continuation.resume(returning: values)
            }
            store.execute(query)
        }
    }

    /// Today's Activity rings, from the watch.
    private func activitySummary(for day: Date) async -> HKActivitySummary? {
        await withCheckedContinuation { continuation in
            var parts = Calendar.current.dateComponents([.era, .year, .month, .day], from: day)
            parts.calendar = Calendar.current
            let predicate = HKQuery.predicateForActivitySummary(with: parts)
            let query = HKActivitySummaryQuery(predicate: predicate) { _, summaries, _ in
                continuation.resume(returning: summaries?.first)
            }
            store.execute(query)
        }
    }
}
