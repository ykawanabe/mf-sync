import Foundation

/// Exponentially-weighted moving average of scale weight — MacroFactor-style
/// "trend weight", the smoothed line MF shows instead of the noisy daily scale.
///
/// Recurrence over *measured* days, in date order:
///
///     trend₀ = weight₀                       (seed on the first reading)
///     trendₜ = trendₜ₋₁ + α · (weightₜ − trendₜ₋₁)
///
/// Days with no reading are **skipped** — the EWMA does not advance on a missing
/// day (CLAUDE.md / `p0/READ.md`). This keeps the smoothing independent of how
/// gaps are represented upstream: a day absent from the input and a day present
/// with `weightKg == nil` produce identical trends.
public enum TrendWeight {
    /// MacroFactor's "trend weight" smoothing factor.
    public static let defaultAlpha = 0.1

    /// Trend value after each measured day, in date order. Days whose
    /// `weightKg` is nil are skipped and produce no point. Input order is
    /// irrelevant — records are sorted by date first.
    public static func series(_ records: [DailyRecord], alpha: Double = defaultAlpha) -> [TrendPoint] {
        let measured = records
            .compactMap { record -> (date: Date, weight: Double)? in
                guard let weight = record.weightKg, weight.isFinite else { return nil }
                return (record.date, weight)
            }
            .sorted { $0.date < $1.date }

        var trend: Double?
        return measured.map { day in
            let updated = trend.map { $0 + alpha * (day.weight - $0) } ?? day.weight
            trend = updated
            return TrendPoint(date: day.date, trendKg: updated)
        }
    }

    /// The most recent trend value, or nil if no day has a measurement.
    public static func latest(_ records: [DailyRecord], alpha: Double = defaultAlpha) -> Double? {
        series(records, alpha: alpha).last?.trendKg
    }
}
