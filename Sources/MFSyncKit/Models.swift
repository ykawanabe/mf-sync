import Foundation

/// One day's measured inputs, already bucketed by a fixed stats-timezone upstream
/// (see CLAUDE.md dev rule #6). Carries the body-weight reading plus the day's
/// nutrition, used for the calorie/PFC averages and protein-floor status.
public struct DailyRecord: Equatable, Sendable {
    public let date: Date
    /// Source-deduped scale weight in kilograms, or nil if the day has no reading.
    public let weightKg: Double?
    /// Total energy in (kcal) for the day — the MacroFactor sum — or nil if the
    /// day has no logged intake. Drives the calorie average and complete-day filter.
    public let kcalIn: Double?
    /// Macros (g) for the day — protein/carbohydrate/fat — for the PFC averages
    /// in the cut review. nil if not logged.
    public let proteinG: Double?
    public let carbG: Double?
    public let fatG: Double?

    public init(
        date: Date,
        weightKg: Double?,
        kcalIn: Double? = nil,
        proteinG: Double? = nil,
        carbG: Double? = nil,
        fatG: Double? = nil
    ) {
        self.date = date
        self.weightKg = weightKg
        self.kcalIn = kcalIn
        self.proteinG = proteinG
        self.carbG = carbG
        self.fatG = fatG
    }
}

/// A single point on the smoothed body-weight trend line.
public struct TrendPoint: Equatable, Sendable {
    public let date: Date
    public let trendKg: Double

    public init(date: Date, trendKg: Double) {
        self.date = date
        self.trendKg = trendKg
    }
}
