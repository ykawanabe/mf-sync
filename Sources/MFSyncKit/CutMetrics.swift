import Foundation

/// Cut-review readouts derived from the trend reconstruction: how fast the
/// trend is moving and when it reaches a target.
public enum CutMetrics {
    public static let defaultWindow = 14

    /// Energy in below this (kcal/day) is treated as a forgotten / under-logged
    /// day, not a real low day — no real eating day is under ~1000 kcal. Used to
    /// exclude partial days from the protein-floor and PFC-average logic.
    public static let minDailyIntakeKcal = 1000.0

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

    /// Trend points within the trailing `window` days of the latest measurement.
    private static func windowedTrend(_ records: [DailyRecord], window: Int) -> [TrendPoint] {
        let points = TrendWeight.series(records)
        guard let lastDate = points.last?.date else { return [] }
        let cutoff = lastDate.addingTimeInterval(-Double(window - 1) * 86_400)
        return points.filter { $0.date >= cutoff }
    }
}
