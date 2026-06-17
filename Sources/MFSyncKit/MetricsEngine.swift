import Foundation

/// The one decision-grade readout an agent (or the dashboard) consumes for the
/// weekly cut review. Trend + rate + projection are the validated core, alongside
/// the protein-floor status and the calorie/PFC averages.
public struct CutReview: Equatable, Sendable {
    public let date: Date
    public let trendKg: Double
    public let rate: CutMetrics.Rate?
    public let projection: CutMetrics.Projection?
    public let latestProteinG: Double?
    public let proteinFloorMet: Bool?
    /// Averages over recent fully-logged days — the "calorie trend" + PFC.
    public let meanIntakeKcal: Double?
    public let meanProteinG: Double?
    public let meanCarbG: Double?
    public let meanFatG: Double?

    public init(
        date: Date,
        trendKg: Double,
        rate: CutMetrics.Rate?,
        projection: CutMetrics.Projection?,
        latestProteinG: Double?,
        proteinFloorMet: Bool?,
        meanIntakeKcal: Double? = nil,
        meanProteinG: Double? = nil,
        meanCarbG: Double? = nil,
        meanFatG: Double? = nil
    ) {
        self.date = date
        self.trendKg = trendKg
        self.rate = rate
        self.projection = projection
        self.latestProteinG = latestProteinG
        self.proteinFloorMet = proteinFloorMet
        self.meanIntakeKcal = meanIntakeKcal
        self.meanProteinG = meanProteinG
        self.meanCarbG = meanCarbG
        self.meanFatG = meanFatG
    }
}

public enum MetricsEngine {
    public struct Config: Equatable, Sendable {
        public var targetKg: Double?
        public var proteinFloorG: Double?
        public var window: Int
        /// Your MacroFactor targets — NOT synced from MF (Apple Health has no
        /// adaptive targets), so set them by hand to see adherence.
        public var targetKcal: Double?
        public var targetProteinG: Double?
        public var targetCarbG: Double?
        public var targetFatG: Double?

        public init(
            targetKg: Double? = nil,
            proteinFloorG: Double? = nil,
            window: Int = CutMetrics.defaultWindow,
            targetKcal: Double? = nil,
            targetProteinG: Double? = nil,
            targetCarbG: Double? = nil,
            targetFatG: Double? = nil
        ) {
            self.targetKg = targetKg
            self.proteinFloorG = proteinFloorG
            self.window = window
            self.targetKcal = targetKcal
            self.targetProteinG = targetProteinG
            self.targetCarbG = targetCarbG
            self.targetFatG = targetFatG
        }
    }

    /// Assemble the cut review, or nil if no day has a weigh-in.
    public static func cutReview(_ records: [DailyRecord], config: Config = Config()) -> CutReview? {
        let series = TrendWeight.series(records)
        guard let last = series.last else { return nil }

        let rate = CutMetrics.rate(records, window: config.window)

        let projection = config.targetKg.flatMap {
            CutMetrics.projection(records, targetKg: $0, window: config.window)
        }

        // Protein floor from the latest day whose intake looks complete — a
        // forgotten/partial day's low protein shouldn't read as "below floor".
        let latestProtein = records
            .filter { ($0.kcalIn ?? 0) >= CutMetrics.minDailyIntakeKcal && $0.proteinG != nil }
            .max(by: { $0.date < $1.date })?
            .proteinG

        let proteinFloorMet: Bool? = {
            guard let floor = config.proteinFloorG, let protein = latestProtein else { return nil }
            return protein >= floor
        }()

        // Calorie trend + PFC: averages over recent FULLY-LOGGED days only —
        // forgotten/partial days would drag the average down with phantom values.
        let intakeCutoff = last.date.addingTimeInterval(-Double(config.window - 1) * 86_400)
        let completeDays = records.filter {
            $0.date >= intakeCutoff && ($0.kcalIn ?? 0) >= CutMetrics.minDailyIntakeKcal
        }
        func mean(_ value: (DailyRecord) -> Double?) -> Double? {
            let values = completeDays.compactMap(value)
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }

        return CutReview(
            date: last.date,
            trendKg: last.trendKg,
            rate: rate,
            projection: projection,
            latestProteinG: latestProtein,
            proteinFloorMet: proteinFloorMet,
            meanIntakeKcal: mean { $0.kcalIn },
            meanProteinG: mean { $0.proteinG },
            meanCarbG: mean { $0.carbG },
            meanFatG: mean { $0.fatG }
        )
    }
}
