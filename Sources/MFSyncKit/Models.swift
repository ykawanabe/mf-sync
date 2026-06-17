import Foundation

/// One day's logged nutrition, already bucketed by a fixed stats-timezone upstream
/// (see CLAUDE.md dev rule #6). MacroFactor's per-day energy + macros, pulled out
/// of Apple Health. (Body weight is intentionally not tracked here — it comes from
/// a dedicated scale app, e.g. Withings.)
public struct DailyRecord: Equatable, Sendable {
    public let date: Date
    /// Total energy in (kcal) for the day — the MacroFactor sum — or nil if the
    /// day has no logged intake. Drives the calorie average and complete-day filter.
    public let kcalIn: Double?
    /// Macros (g) for the day — protein/carbohydrate/fat — for the PFC averages
    /// in the intake review. nil if not logged.
    public let proteinG: Double?
    public let carbG: Double?
    public let fatG: Double?

    public init(
        date: Date,
        kcalIn: Double? = nil,
        proteinG: Double? = nil,
        carbG: Double? = nil,
        fatG: Double? = nil
    ) {
        self.date = date
        self.kcalIn = kcalIn
        self.proteinG = proteinG
        self.carbG = carbG
        self.fatG = fatG
    }
}
