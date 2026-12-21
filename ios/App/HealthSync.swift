// Sends a week of Health numbers and workouts to Jarvis (Dylan,
// 2026-12-21: "Do 2, 3, and 4"): per stats day (6 AM to 6 AM) steps,
// active energy, resting heart rate, HRV and weight, plus each workout.
//
// - Off until he turns on Settings → Health to Jarvis; turning it on asks
//   Health for workouts (the rest was allowed for the Activity card).
// - Sent on each return to the app (at most every 15 minutes), with the
//   morning push that sends sleep, and when a workout is saved (Health
//   wakes the app). The same numbers are never sent twice.
// - iPhone only. Read-only: nothing is written to Health.
//
// Never logs, prints or reports a health value.
import Foundation
import HealthKit
import JarvisKit

@MainActor
final class HealthSync {
    static let shared = HealthSync()

    /// Settings → Health to Jarvis (off until he turns it on).
    static let enabledKey = "health.enabled"
    private static let sentKey = "health.sentFingerprint"
    private static let checkedKey = "health.checkedAt"
    /// A return to the app reads Health again after this long.
    private static let recheck: TimeInterval = 15 * 60

    private let store = HKHealthStore()
    private var observing = false
    private var sending = false

    static var available: Bool { SleepSync.available }

    private var enabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    private static let quantities: [HKQuantityTypeIdentifier] = [
        .stepCount, .activeEnergyBurned, .restingHeartRate, .heartRateVariabilitySDNN, .bodyMass,
    ]

    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [HKObjectType.workoutType()]
        for id in Self.quantities { types.insert(HKQuantityType(id)) }
        return types
    }

    /// At every launch: the workout observer back in place when it's on.
    func start() {
        guard Self.available, enabled else { return }
        observeWorkouts()
    }

    /// The Settings switch: on asks Health, then sends the week.
    func setEnabled(_ on: Bool) async {
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        guard on, Self.available else { return }
        try? await store.requestAuthorization(toShare: [], read: readTypes)
        observeWorkouts()
        await send(force: true)
    }

    /// Back in the app, or the morning push: sends if it's been a while.
    func refresh() async {
        guard Self.available, enabled else { return }
        let last = UserDefaults.standard.object(forKey: Self.checkedKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > Self.recheck else { return }
        await send(force: false)
    }

    /// Health wakes the app when a workout is saved.
    private func observeWorkouts() {
        guard !observing else { return }
        observing = true
        let type = HKObjectType.workoutType()
        let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, _ in
            Task { @MainActor in
                await HealthSync.shared.send(force: false)
                completion()
            }
        }
        store.execute(query)
        store.enableBackgroundDelivery(for: type, frequency: .immediate) { _, _ in }
    }

    /// Reads the week and sends it unless it's the same as last time.
    private func send(force: Bool) async {
        guard enabled, !sending else { return }
        sending = true
        defer { sending = false }
        UserDefaults.standard.set(Date(), forKey: Self.checkedKey)
        let days = await readDays()
        let workouts = await readWorkouts()
        let fingerprint = HealthDaily.fingerprint(days: days, workouts: workouts)
        if !force, fingerprint == UserDefaults.standard.string(forKey: Self.sentKey) { return }
        guard let body = HealthDaily.body(days: days, workouts: workouts) else { return }
        do {
            try await IntentClient.client.sendHealthDaily(body)
        } catch {
            // Tried again on the next return or wake.
            UserDefaults.standard.removeObject(forKey: Self.checkedKey)
            return
        }
        UserDefaults.standard.set(fingerprint, forKey: Self.sentKey)
    }

    /// Today's stats day and the 6 before it, oldest first.
    private func readDays(now: Date = Date()) async -> [HealthDay] {
        let calendar = Calendar.current
        let keys = ActivityDay.keys(count: HealthDaily.days, now: now)
        guard let first = keys.first.flatMap({ ActivityDay.date($0) }).map({ StatDay.start(of: $0, calendar: calendar) }) else { return [] }
        var byKey = Dictionary(uniqueKeysWithValues: keys.map { ($0, HealthDay(date: $0)) })
        let activity = ActivitySync.shared
        func fill(_ id: HKQuantityTypeIdentifier, _ option: HKStatisticsOptions, _ unit: HKUnit, _ set: (inout HealthDay, Double) -> Void) async {
            for (date, value) in await activity.dated(id, option, unit: unit, from: first, to: now) {
                let key = ActivityDay.key(StatDay.day(date, calendar: calendar))
                if var day = byKey[key] { set(&day, value); byKey[key] = day }
            }
        }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        await fill(.stepCount, .cumulativeSum, .count()) { $0.steps = Int($1.rounded()) }
        await fill(.activeEnergyBurned, .cumulativeSum, .kilocalorie()) { $0.activeKcal = Int($1.rounded()) }
        await fill(.restingHeartRate, .discreteAverage, bpm) { $0.restingHr = Int($1.rounded()) }
        await fill(.heartRateVariabilitySDNN, .discreteAverage, .secondUnit(with: .milli)) { $0.hrvMs = $1 }
        await fill(.bodyMass, .discreteAverage, .gramUnit(with: .kilo)) { $0.weightKg = $1 }
        return keys.compactMap { byKey[$0] }
    }

    /// Workouts that started in the same week.
    private func readWorkouts(now: Date = Date()) async -> [HealthWorkout] {
        let from = StatDay.todayStart(now: now).addingTimeInterval(-Double(HealthDaily.days - 1) * 86_400)
        let found: [HKWorkout] = await withCheckedContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: from, end: now, options: .strictStartDate)
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let query = HKSampleQuery(sampleType: .workoutType(), predicate: predicate, limit: 100, sortDescriptors: [sort]) { _, samples, _ in
                continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            store.execute(query)
        }
        return found.map { workout in
            let kcal = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            let meters = workout.totalDistance?.doubleValue(for: .meter())
            return HealthWorkout(id: workout.uuid.uuidString, type: Self.name(workout.workoutActivityType),
                                 start: workout.startDate, end: workout.endDate, kcal: kcal, distanceM: meters)
        }
    }

    /// A workout kind in plain words; ones not listed read "other".
    private static func name(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: return "running"
        case .walking: return "walking"
        case .hiking: return "hiking"
        case .cycling: return "cycling"
        case .swimming: return "swimming"
        case .volleyball: return "volleyball"
        case .basketball: return "basketball"
        case .traditionalStrengthTraining: return "strength"
        case .functionalStrengthTraining: return "functional strength"
        case .highIntensityIntervalTraining: return "hiit"
        case .yoga: return "yoga"
        case .elliptical: return "elliptical"
        case .rowing: return "rowing"
        case .stairClimbing: return "stairs"
        case .coreTraining: return "core"
        case .tennis: return "tennis"
        case .pickleball: return "pickleball"
        case .golf: return "golf"
        case .dance: return "dance"
        case .cooldown: return "cooldown"
        case .mixedCardio: return "mixed cardio"
        default: return "other"
        }
    }
}
