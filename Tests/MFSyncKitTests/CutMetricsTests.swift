import Foundation
import Testing
@testable import MFSyncKit

@Suite("CutMetrics — rate, deficit, projection")
struct CutMetricsTests {
    private func isClose(_ a: Double, _ b: Double, tol: Double = 1e-9) -> Bool { abs(a - b) <= tol }
    private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(n) * 86_400) }

    @Test("a flat trend has zero rate")
    func flatRateIsZero() throws {
        let records = (0..<30).map { DailyRecord(date: day($0), weightKg: 66.0, kcalIn: 2000) }
        let rate = try #require(CutMetrics.rate(records))
        #expect(isClose(rate.kgPerWeek, 0))
        #expect(isClose(rate.percentPerWeek, 0))
    }

    @Test("rate recovers a known trend slope (kg/wk, negative when losing)")
    func rampRateRecoversSlope() throws {
        let slopePerDay = -0.05
        let records = (0..<60).map {
            DailyRecord(date: day($0), weightKg: 70.0 + slopePerDay * Double($0), kcalIn: 2000)
        }
        let rate = try #require(CutMetrics.rate(records, window: 14))
        #expect(rate.kgPerWeek < 0)
        #expect(abs(rate.kgPerWeek - slopePerDay * 7) < 0.02)
        // percent/wk is kg/wk relative to the latest trend
        let trend = try #require(TrendWeight.latest(records))
        #expect(abs(rate.percentPerWeek - rate.kgPerWeek / trend * 100) < 1e-9)
    }

    @Test("rate needs at least two in-window points")
    func rateNilWhenSparse() {
        #expect(CutMetrics.rate([DailyRecord(date: day(0), weightKg: 66.0)]) == nil)
    }

    @Test("deficit equals expenditure minus mean intake")
    func deficitMatchesEnergyGap() throws {
        let rho = 7700.0, E = 2500.0, intake = 2000.0
        let slopePerDay = (intake - E) / rho
        let records = (0..<60).map {
            DailyRecord(date: day($0), weightKg: 70.0 + slopePerDay * Double($0), kcalIn: intake)
        }
        let deficit = try #require(CutMetrics.deficit(records, rho: rho, window: 14))
        #expect(abs(deficit - (E - intake)) < 12)   // ≈ 500 kcal/day
    }

    @Test("projection estimates days to a target at the current rate")
    func projectionDaysToTarget() throws {
        let slopePerDay = -0.06
        let records = (0..<60).map {
            DailyRecord(date: day($0), weightKg: 70.0 + slopePerDay * Double($0), kcalIn: 2000)
        }
        let trend = try #require(TrendWeight.latest(records))
        let projection = try #require(CutMetrics.projection(records, targetKg: trend - 1.2, window: 14))
        #expect(projection.kgPerWeek < 0)
        #expect(abs(projection.daysToTarget - 1.2 / abs(slopePerDay)) < 2.5)  // ≈ 20 days
    }

    @Test("projection is nil when the trend diverges from the target")
    func projectionNilWhenDiverging() throws {
        let slopePerDay = -0.05  // losing
        let records = (0..<60).map {
            DailyRecord(date: day($0), weightKg: 70.0 + slopePerDay * Double($0), kcalIn: 2000)
        }
        let trend = try #require(TrendWeight.latest(records))
        // target ABOVE the current trend while losing → never reached → nil
        #expect(CutMetrics.projection(records, targetKg: trend + 2.0, window: 14) == nil)
    }

    @Test("rate needs at least three in-window points (no false-confident 2-point line)")
    func rateNeedsThreePoints() {
        let records = [
            DailyRecord(date: day(0), weightKg: 66.0),
            DailyRecord(date: day(1), weightKg: 66.1),
        ]
        #expect(CutMetrics.rate(records) == nil)
    }

    @Test("manual-expenditure deficit = expenditure − mean intake")
    func manualDeficit() throws {
        let records = (0..<14).map { DailyRecord(date: day($0), weightKg: 66.0, kcalIn: 1900) }
        let deficit = try #require(CutMetrics.deficit(records, expenditureKcal: 2400, window: 14))
        #expect(isClose(deficit, 500))   // 2400 − 1900
    }
}
