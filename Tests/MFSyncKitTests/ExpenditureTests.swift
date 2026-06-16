import Foundation
import Testing
@testable import MFSyncKit

@Suite("Expenditure — rolling-regression TDEE")
struct ExpenditureTests {
    private func isClose(_ a: Double, _ b: Double, tol: Double = 1e-9) -> Bool { abs(a - b) <= tol }
    private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(n) * 86_400) }

    // Build the exact model trend over `days` (consecutive ints 0..maxDay):
    // trendₜ = trendₜ₋₁ + (intakeₜ − E)/ρ.
    private func modelTrend(maxDay: Int, start: Double, intake: Double, E: Double, rho: Double) -> [Double] {
        var trend = start
        var out = [start]
        for _ in 1...maxDay {
            trend += (intake - E) / rho
            out.append(trend)
        }
        return out
    }

    @Test("recovers a known constant E from an exact dense series")
    func recoversConstantEDense() throws {
        let rho = 7700.0, E = 2500.0, intake = 2000.0
        let trends = modelTrend(maxDay: 19, start: 70, intake: intake, E: E, rho: rho)
        let days = (0..<trends.count).map(Double.init)
        let intervalIntake = [Double](repeating: intake, count: trends.count) // 1 day each

        let est = try #require(Expenditure.estimate(days: days, trends: trends, intervalIntake: intervalIntake, rho: rho))
        #expect(isClose(est.kcalPerDay, E, tol: 1e-6))
        #expect(est.stdError < 1e-6)
        #expect(est.sampleDays == trends.count)
    }

    // The C1 regression test: SPARSE, irregular weigh-ins. x must be elapsed
    // calendar days (not point index) and intake must aggregate across each gap.
    // With the point-index bug this recovers ~3717 instead of 2500.
    @Test("recovers a known constant E on a SPARSE irregular series")
    func recoversConstantESparse() throws {
        let rho = 7700.0, E = 2500.0, intake = 2000.0
        let sampleDays = [0, 1, 5, 6, 7, 14, 20, 21, 27]
        let full = modelTrend(maxDay: 27, start: 70, intake: intake, E: E, rho: rho)

        let trends = sampleDays.map { full[$0] }
        let days = sampleDays.map(Double.init)
        var intervalIntake = [0.0]
        for i in 1..<sampleDays.count {
            intervalIntake.append(intake * Double(sampleDays[i] - sampleDays[i - 1])) // all gap days
        }

        let est = try #require(Expenditure.estimate(days: days, trends: trends, intervalIntake: intervalIntake, rho: rho))
        #expect(isClose(est.kcalPerDay, E, tol: 1e-6))
    }

    @Test("recovers E with a variable intake pattern (cumulative alignment)")
    func recoversWithVariableIntake() throws {
        let rho = 7700.0, E = 2400.0
        let dailyIntake = [0.0, 2200, 1800, 2600, 1500, 3000, 2000, 1900, 2100, 2500, 2300, 1700]
        var trend = 72.0
        var trends = [trend]
        for j in 1..<dailyIntake.count {
            trend += (dailyIntake[j] - E) / rho
            trends.append(trend)
        }
        let days = (0..<trends.count).map(Double.init)
        let est = try #require(Expenditure.estimate(days: days, trends: trends, intervalIntake: dailyIntake, rho: rho))
        #expect(isClose(est.kcalPerDay, E, tol: 1e-6))
    }

    @Test("needs at least three points and matching lengths")
    func tooFewOrMismatched() {
        #expect(Expenditure.estimate(days: [0, 1], trends: [70, 69.9], intervalIntake: [0, 2000]) == nil)
        #expect(Expenditure.estimate(days: [0, 1, 2], trends: [70, 69.9, 69.8], intervalIntake: [0, 2000]) == nil)
    }

    @Test("latest() recovers E from a synthetic daily weight ramp past warmup")
    func latestRecoversFromRecords() throws {
        let rho = 7700.0, E = 2500.0, intake = 2000.0
        let ratePerDay = (intake - E) / rho
        let records = (0..<60).map { i in
            DailyRecord(date: day(i), weightKg: 70.0 + ratePerDay * Double(i), kcalIn: intake)
        }
        let result = try #require(Expenditure.latest(records, rho: rho, window: 14))
        #expect(result.date == day(59))
        #expect(result.estimate.sampleDays == 14)
        #expect(abs(result.estimate.kcalPerDay - E) < 10)
    }

    // latest() must sum intake from days that have no weigh-in. With flat weight,
    // expenditure == intake exactly — but only if the intake on the gap days
    // (which carry no trend point) is folded into the interval. The point-index
    // bug, or forgetting no-weigh-in-day intake, breaks this.
    @Test("latest() aggregates intake across no-weigh-in days (flat weight ⇒ E == intake)")
    func latestAggregatesIntakeAcrossGaps() throws {
        let intake = 2200.0
        let weighDays: Set<Int> = [0, 3, 7, 8, 13]
        let records = (0...13).map { d in
            DailyRecord(date: day(d), weightKg: weighDays.contains(d) ? 66.0 : nil, kcalIn: intake)
        }
        let result = try #require(Expenditure.latest(records, window: 14))
        #expect(result.estimate.sampleDays == weighDays.count)
        #expect(isClose(result.estimate.kcalPerDay, intake, tol: 1e-6))
    }

    @Test("latest() is insufficient when an in-window day has incomplete (forgotten/low) intake")
    func incompleteIntakeDaySuppressesExpenditure() {
        let rho = 7700.0, E = 2500.0, intake = 2000.0
        let ratePerDay = (intake - E) / rho
        var records = (0..<60).map { i in
            DailyRecord(date: day(i), weightKg: 70.0 + ratePerDay * Double(i), kcalIn: intake)
        }
        // Day 55 (inside the trailing 14-day window): a forgotten / under-logged day.
        records[55] = DailyRecord(date: day(55), weightKg: records[55].weightKg, kcalIn: 200)
        #expect(Expenditure.latest(records, rho: rho, window: 14) == nil)
    }

    @Test("latest() returns nil when the window has fewer than three measured days")
    func latestNilWhenSparse() {
        let records = [
            DailyRecord(date: day(0), weightKg: 70.0, kcalIn: 2000),
            DailyRecord(date: day(1), weightKg: 69.9, kcalIn: 2000),
        ]
        #expect(Expenditure.latest(records, window: 14) == nil)
    }

    @Test("estimate reports the calendar span of the window")
    func reportsCalendarSpan() throws {
        let est = try #require(Expenditure.estimate(
            days: [0, 3, 7, 13], trends: [66, 66, 66, 66], intervalIntake: [0, 6600, 8800, 13200]))
        #expect(est.calendarSpanDays == 13)
    }

    @Test("estimate rejects non-finite inputs")
    func rejectsNonFinite() {
        #expect(Expenditure.estimate(days: [0, 1, 2], trends: [70, .nan, 69], intervalIntake: [0, 2000, 2000]) == nil)
        #expect(Expenditure.estimate(days: [0, 1, 2], trends: [70, 69.9, 69.8], intervalIntake: [0, .infinity, 2000]) == nil)
    }
}
