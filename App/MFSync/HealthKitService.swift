import Foundation
import MFSyncKit

#if canImport(HealthKit)
import HealthKit

/// Reads MacroFactor nutrition (dietary energy + protein/carb/fat) out of Apple
/// Health and assembles it into `[DailyRecord]` for the engine. (Body weight is
/// intentionally not read — it comes from a dedicated scale app, e.g. Withings.)
///
/// NOTE: this is the on-device producer. It compiles anywhere HealthKit is
/// importable, but only returns data on a real device whose Health store has the
/// MacroFactor samples + the read permission granted.
@MainActor
final class HealthKitService {
    enum HealthKitError: Error { case unavailable }

    private let store = HKHealthStore()
    private var observers: [HKObserverQuery] = []
    private let statsTimeZone = DayFileDecoder.defaultStatsTimeZone

    /// The quantity types we read and observe.
    static let readTypes: [HKQuantityType] = [
        HKQuantityType(.dietaryEnergyConsumed),
        HKQuantityType(.dietaryProtein),
        HKQuantityType(.dietaryCarbohydrates),
        HKQuantityType(.dietaryFatTotal),
    ]

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = statsTimeZone
        return calendar
    }

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthKitError.unavailable }
        try await store.requestAuthorization(toShare: [], read: Set(Self.readTypes))
    }

    /// Ask HealthKit to wake the app in the background when new samples land, so
    /// new MacroFactor/Withings data syncs without opening the app. On device,
    /// also enable "Background Delivery" under the HealthKit capability.
    func enableBackgroundDelivery() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthKitError.unavailable }
        for type in Self.readTypes {
            try await store.enableBackgroundDelivery(for: type, frequency: .hourly)
        }
    }

    /// Register long-lived observer queries. `onUpdate` runs (read → write →
    /// recompute) each time HealthKit reports new data; HealthKit's completion is
    /// then signalled so delivery keeps flowing. The queries are retained here.
    func startObserving(_ onUpdate: @escaping @Sendable () async -> Void) {
        observers = Self.readTypes.map { type in
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completionHandler, _ in
                // completionHandler isn't Sendable; it's invoked exactly once.
                nonisolated(unsafe) let complete = completionHandler
                Task { await onUpdate(); complete() }
            }
            store.execute(query)
            return query
        }
    }

    /// Assemble daily records over the trailing `daysBack` days, bucketed to
    /// midnight in the stats timezone (dev rule #6).
    func readRecords(daysBack: Int = 120) async throws -> [DailyRecord] {
        let calendar = self.calendar
        let anchor = calendar.startOfDay(for: Date())
        guard let start = calendar.date(byAdding: .day, value: -daysBack, to: anchor) else { return [] }

        async let energyDays = dailySums(.dietaryEnergyConsumed, unit: .kilocalorie(), start: start, anchor: anchor)
        async let proteinDays = dailySums(.dietaryProtein, unit: .gram(), start: start, anchor: anchor)
        async let carbDays = dailySums(.dietaryCarbohydrates, unit: .gram(), start: start, anchor: anchor)
        async let fatDays = dailySums(.dietaryFatTotal, unit: .gram(), start: start, anchor: anchor)

        let energy = try await energyDays
        let protein = try await proteinDays
        let carb = try await carbDays
        let fat = try await fatDays

        let days = Set(energy.keys).union(protein.keys).union(carb.keys).union(fat.keys)
        return days.sorted().map { day in
            DailyRecord(date: day, kcalIn: energy[day],
                        proteinG: protein[day], carbG: carb[day], fatG: fat[day])
        }
    }

    /// Per-day cumulative sum of a quantity type. Buckets are anchored to the
    /// stats-tz midnight; the day key is recomputed in the same calendar.
    private func dailySums(
        _ identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        anchor: Date
    ) async throws -> [Date: Double] {
        let type = HKQuantityType(identifier)
        let calendar = self.calendar
        let end = Date()
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        var interval = DateComponents()
        interval.day = 1

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum,
                anchorDate: anchor,
                intervalComponents: interval
            )
            query.initialResultsHandler = { _, results, error in
                if let error { continuation.resume(throwing: error); return }
                var out: [Date: Double] = [:]
                results?.enumerateStatistics(from: start, to: end) { stat, _ in
                    if let sum = stat.sumQuantity() {
                        out[calendar.startOfDay(for: stat.startDate)] = sum.doubleValue(for: unit)
                    }
                }
                continuation.resume(returning: out)
            }
            store.execute(query)
        }
    }
}

#else

/// Fallback so the app target still compiles where HealthKit is unavailable.
@MainActor
final class HealthKitService {
    enum HealthKitError: Error { case unavailable }
    func requestAuthorization() async throws { throw HealthKitError.unavailable }
    func enableBackgroundDelivery() async throws { throw HealthKitError.unavailable }
    func startObserving(_ onUpdate: @escaping @Sendable () async -> Void) {}
    func readRecords(daysBack: Int = 120) async throws -> [DailyRecord] { [] }
}

#endif
