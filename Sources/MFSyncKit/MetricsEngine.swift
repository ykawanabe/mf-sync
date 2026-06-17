import Foundation

/// The readout an agent (or the CLI) consumes: the recent calorie/PFC averages
/// over fully-logged days, plus protein-floor status. No body weight — that comes
/// from a dedicated scale app (e.g. Withings), not from MacroFactor's food log.
public struct IntakeReview: Equatable, Sendable {
    public let date: Date
    public let latestProteinG: Double?
    public let proteinFloorMet: Bool?
    /// Averages over recent fully-logged days — the "calorie trend" + PFC.
    public let meanIntakeKcal: Double?
    public let meanProteinG: Double?
    public let meanCarbG: Double?
    public let meanFatG: Double?

    public init(
        date: Date,
        latestProteinG: Double?,
        proteinFloorMet: Bool?,
        meanIntakeKcal: Double? = nil,
        meanProteinG: Double? = nil,
        meanCarbG: Double? = nil,
        meanFatG: Double? = nil
    ) {
        self.date = date
        self.latestProteinG = latestProteinG
        self.proteinFloorMet = proteinFloorMet
        self.meanIntakeKcal = meanIntakeKcal
        self.meanProteinG = meanProteinG
        self.meanCarbG = meanCarbG
        self.meanFatG = meanFatG
    }
}

public enum MetricsEngine {
    /// Trailing window (days) the intake/PFC averages are taken over.
    public static let defaultWindow = 14

    /// Energy in below this (kcal/day) is treated as a forgotten / under-logged
    /// day, not a real low day — no real eating day is under ~1000 kcal. Used to
    /// exclude partial days from the protein-floor and PFC-average logic.
    public static let minDailyIntakeKcal = 1000.0

    public struct Config: Equatable, Sendable {
        public var proteinFloorG: Double?
        public var window: Int

        public init(proteinFloorG: Double? = nil, window: Int = MetricsEngine.defaultWindow) {
            self.proteinFloorG = proteinFloorG
            self.window = window
        }
    }

    /// Assemble the intake review, or nil if there are no records at all.
    public static func intakeReview(_ records: [DailyRecord], config: Config = Config()) -> IntakeReview? {
        guard let last = records.max(by: { $0.date < $1.date }) else { return nil }

        // Protein floor from the latest day whose intake looks complete — a
        // forgotten/partial day's low protein shouldn't read as "below floor".
        let latestProtein = records
            .filter { ($0.kcalIn ?? 0) >= minDailyIntakeKcal && $0.proteinG != nil }
            .max(by: { $0.date < $1.date })?
            .proteinG

        let proteinFloorMet: Bool? = {
            guard let floor = config.proteinFloorG, let protein = latestProtein else { return nil }
            return protein >= floor
        }()

        // Calorie trend + PFC: averages over recent FULLY-LOGGED days only —
        // forgotten/partial days would drag the average down with phantom values.
        let cutoff = last.date.addingTimeInterval(-Double(config.window - 1) * 86_400)
        let completeDays = records.filter {
            $0.date >= cutoff && ($0.kcalIn ?? 0) >= minDailyIntakeKcal
        }
        func mean(_ value: (DailyRecord) -> Double?) -> Double? {
            let values = completeDays.compactMap(value)
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }

        return IntakeReview(
            date: last.date,
            latestProteinG: latestProtein,
            proteinFloorMet: proteinFloorMet,
            meanIntakeKcal: mean { $0.kcalIn },
            meanProteinG: mean { $0.proteinG },
            meanCarbG: mean { $0.carbG },
            meanFatG: mean { $0.fatG }
        )
    }
}
