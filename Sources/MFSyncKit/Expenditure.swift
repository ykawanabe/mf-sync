import Foundation

/// Reconstructs MacroFactor-style expenditure (TDEE) — the number MF computes
/// but does not sync — by inverting the energy-balance identity over a trailing
/// window:
///
///     ρ·trendₜ = ρ·trend₀ + Σintake − E·t       (E roughly constant in-window)
///     ⇒  yₜ = ρ·trendₜ − cumulativeIntakeₜ = ρ·trend₀ − E·t
///
/// so an OLS of `y` on **elapsed calendar days** has slope `−E`; the slope's
/// standard error becomes the expenditure confidence band. ρ = 7700 kcal/kg.
///
/// Calendar days matter: weigh-ins are sparse and irregular (gaps of 1–7+ days),
/// so the regressor must be elapsed days, not the measurement index, and intake
/// must be aggregated over every calendar day in each gap — not just weigh-in days.
public enum Expenditure {
    /// Energy density of body-mass change, kcal per kg.
    public static let defaultRho = 7700.0
    /// Trailing window length in days.
    public static let defaultWindow = 14

    public struct Estimate: Equatable, Sendable {
        public let kcalPerDay: Double
        /// Standard error of the *line fit only* — it does NOT capture water,
        /// glycogen, adaptive drift, or intake-logging error, so the true
        /// uncertainty is wider. Pair it with `sampleDays`/`calendarSpanDays`
        /// to judge whether the estimate is decision-grade.
        public let stdError: Double
        public let sampleDays: Int
        /// Elapsed calendar days spanned by the window (last − first weigh-in).
        /// A 14-day window with only 2–3 weigh-ins over a few days is not the
        /// same as 14 days of coverage.
        public let calendarSpanDays: Double

        public var low95: Double { kcalPerDay - 1.96 * stdError }
        public var high95: Double { kcalPerDay + 1.96 * stdError }

        public init(kcalPerDay: Double, stdError: Double, sampleDays: Int, calendarSpanDays: Double) {
            self.kcalPerDay = kcalPerDay
            self.stdError = stdError
            self.sampleDays = sampleDays
            self.calendarSpanDays = calendarSpanDays
        }
    }

    /// Estimate constant expenditure from a window of measured trend points.
    /// `days[i]` = elapsed days of point i from the window start; `trends[i]` =
    /// the smoothed weight at that point; `intervalIntake[i]` = total energy
    /// consumed over the calendar days in (point i−1, point i] — aggregating
    /// across gaps. `intervalIntake[0]` is unused. Returns nil for mismatched
    /// lengths or fewer than three points.
    public static func estimate(
        days: [Double],
        trends: [Double],
        intervalIntake: [Double],
        rho: Double = defaultRho
    ) -> Estimate? {
        let n = trends.count
        guard n == days.count, n == intervalIntake.count, n >= 3 else { return nil }
        guard days.allSatisfy(\.isFinite), trends.allSatisfy(\.isFinite), intervalIntake.allSatisfy(\.isFinite) else {
            return nil
        }

        var ys = [Double]()
        ys.reserveCapacity(n)
        var cumulativeIntake = 0.0
        for i in 0..<n {
            if i > 0 { cumulativeIntake += intervalIntake[i] }
            ys.append(rho * trends[i] - cumulativeIntake)
        }

        guard let line = Regression.ols(x: days, y: ys) else { return nil }
        let span = (days.max() ?? 0) - (days.min() ?? 0)
        return Estimate(kcalPerDay: -line.slope, stdError: line.slopeStdError, sampleDays: n, calendarSpanDays: span)
    }

    /// Latest expenditure estimate from daily records: smooths weight into a
    /// trend (`TrendWeight`), takes the trailing `window` days, aligns intake by
    /// calendar day (summing energy from days that have no weigh-in), and fits.
    /// Returns nil if the window has fewer than three measured days.
    /// Energy in below this (kcal/day) is treated as a forgotten / under-logged
    /// day, not a real low day — no real eating day is under ~1000 kcal.
    public static let minDailyIntakeKcal = 1000.0

    public static func latest(
        _ records: [DailyRecord],
        rho: Double = defaultRho,
        window: Int = defaultWindow,
        minDailyIntake: Double = minDailyIntakeKcal
    ) -> (date: Date, estimate: Estimate)? {
        let trendPoints = TrendWeight.series(records)
        guard let lastDate = trendPoints.last?.date else { return nil }

        let cutoff = lastDate.addingTimeInterval(-Double(window - 1) * 86_400)
        let windowed = trendPoints.filter { $0.date >= cutoff }
        guard windowed.count >= 3 else { return nil }

        // Every intake-bearing record, so energy on no-weigh-in days still counts.
        let intakeRecords = records
            .compactMap { record in record.kcalIn.map { (date: record.date, kcal: $0) } }
            .sorted { $0.date < $1.date }

        let start = windowed[0].date

        // Intake completeness — a day-file can be missing or under-logged (a
        // forgotten meal/day). Energy balance needs EVERY calendar day's calories;
        // without plausible intake on each day in the span the total is
        // under-counted, so report insufficient instead of a wrong number.
        var intakeByDate: [Date: Double] = [:]
        for record in records {
            if let kcal = record.kcalIn { intakeByDate[record.date] = kcal }
        }
        let spanDays = Int((lastDate.timeIntervalSince(start) / 86_400).rounded())
        if spanDays >= 1 {
            for offset in 1...spanDays {
                let day = start.addingTimeInterval(Double(offset) * 86_400)
                guard let kcal = intakeByDate[day], kcal >= minDailyIntake else { return nil }
            }
        }
        var days = [Double](), trends = [Double](), intervalIntake = [Double]()
        var previous = start
        for (i, point) in windowed.enumerated() {
            days.append(point.date.timeIntervalSince(start) / 86_400)
            trends.append(point.trendKg)
            if i == 0 {
                intervalIntake.append(0)
            } else {
                let lower = previous, upper = point.date
                let sum = intakeRecords
                    .filter { $0.date > lower && $0.date <= upper }
                    .reduce(0.0) { $0 + $1.kcal }
                intervalIntake.append(sum)
            }
            previous = point.date
        }

        guard let estimate = estimate(days: days, trends: trends, intervalIntake: intervalIntake, rho: rho) else {
            return nil
        }
        return (lastDate, estimate)
    }
}
