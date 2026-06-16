import Foundation

/// Cut-review readouts derived from the trend + expenditure reconstruction:
/// how fast the trend is moving, the energy deficit driving it, and when it
/// reaches a target. (Stub: real implementation comes after the tests fail.)
public enum CutMetrics {
    public static let defaultWindow = 14

    public struct Rate: Equatable, Sendable {
        public let kgPerWeek: Double          // negative = losing
        public let percentPerWeek: Double     // relative to the latest trend

        public init(kgPerWeek: Double, percentPerWeek: Double) {
            self.kgPerWeek = kgPerWeek
            self.percentPerWeek = percentPerWeek
        }
    }

    public struct Projection: Equatable, Sendable {
        public let daysToTarget: Double
        public let kgPerWeek: Double

        public init(daysToTarget: Double, kgPerWeek: Double) {
            self.daysToTarget = daysToTarget
            self.kgPerWeek = kgPerWeek
        }
    }

    /// Trend slope over the trailing window, via OLS of trend (kg) on elapsed
    /// days — robust to gaps and to single-day scale noise (unlike an endpoint
    /// difference). Negative = losing.
    public static func rate(_ records: [DailyRecord], window: Int = defaultWindow) -> Rate? {
        let windowed = windowedTrend(records, window: window)
        // Need >=3 points: a 2-point line fits exactly (SE 0) and reports a
        // false-confident rate from what may be two noisy weigh-ins.
        guard windowed.count >= 3, let latestTrend = windowed.last?.trendKg, latestTrend != 0 else {
            return nil
        }
        let start = windowed[0].date
        let xs = windowed.map { $0.date.timeIntervalSince(start) / 86_400 }
        let ys = windowed.map(\.trendKg)
        guard let line = Regression.ols(x: xs, y: ys) else { return nil }

        let kgPerWeek = line.slope * 7
        return Rate(kgPerWeek: kgPerWeek, percentPerWeek: kgPerWeek / latestTrend * 100)
    }

    /// Reconstructed expenditure minus mean in-window intake (kcal/day).
    /// Positive = the trailing window is in an energy deficit.
    public static func deficit(
        _ records: [DailyRecord],
        rho: Double = Expenditure.defaultRho,
        window: Int = defaultWindow
    ) -> Double? {
        guard let (_, estimate) = Expenditure.latest(records, rho: rho, window: window),
              let meanIntake = windowMeanIntake(records, window: window) else { return nil }
        return estimate.kcalPerDay - meanIntake
    }

    /// Deficit against a manually supplied expenditure — the reframe fallback
    /// where the owner reads MacroFactor's own expenditure off the app and
    /// provides it instead of trusting the reconstruction.
    public static func deficit(
        _ records: [DailyRecord],
        expenditureKcal: Double,
        window: Int = defaultWindow
    ) -> Double? {
        guard let meanIntake = windowMeanIntake(records, window: window) else { return nil }
        return expenditureKcal - meanIntake
    }

    /// Days until the trend reaches `targetKg` at the current rate, or nil if the
    /// trend is flat or moving away from the target.
    public static func projection(
        _ records: [DailyRecord],
        targetKg: Double,
        window: Int = defaultWindow
    ) -> Projection? {
        guard let rate = rate(records, window: window),
              let trend = TrendWeight.latest(records) else { return nil }

        let perWeek = rate.kgPerWeek
        let gap = trend - targetKg
        // Need the trend to be moving toward the target: above it & losing, or
        // below it & gaining.
        guard gap != 0, perWeek != 0, (gap > 0) == (perWeek < 0) else { return nil }

        let weeksToTarget = abs(gap) / abs(perWeek)
        return Projection(daysToTarget: weeksToTarget * 7, kgPerWeek: perWeek)
    }

    /// Mean of in-window daily intake (kcal), or nil if no in-window day logged intake.
    private static func windowMeanIntake(_ records: [DailyRecord], window: Int) -> Double? {
        let windowed = windowedTrend(records, window: window)
        var intakeByDate: [Date: Double] = [:]
        for record in records where record.kcalIn != nil {
            intakeByDate[record.date] = record.kcalIn
        }
        let intakes = windowed.compactMap { intakeByDate[$0.date] }
        guard !intakes.isEmpty else { return nil }
        return intakes.reduce(0, +) / Double(intakes.count)
    }

    /// Trend points within the trailing `window` days of the latest measurement.
    private static func windowedTrend(_ records: [DailyRecord], window: Int) -> [TrendPoint] {
        let points = TrendWeight.series(records)
        guard let lastDate = points.last?.date else { return [] }
        let cutoff = lastDate.addingTimeInterval(-Double(window - 1) * 86_400)
        return points.filter { $0.date >= cutoff }
    }
}
