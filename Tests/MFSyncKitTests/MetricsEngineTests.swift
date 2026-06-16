import Foundation
import Testing
@testable import MFSyncKit

@Suite("MetricsEngine — cut review")
struct MetricsEngineTests {
    private func isClose(_ a: Double, _ b: Double, tol: Double = 1e-9) -> Bool { abs(a - b) <= tol }
    private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(n) * 86_400) }

    @Test("nil when no day has a weigh-in")
    func nilWithoutWeight() {
        #expect(MetricsEngine.cutReview([DailyRecord(date: day(0), weightKg: nil, kcalIn: 2000)]) == nil)
    }

    @Test("assembles trend, rate, expenditure, deficit, projection, protein floor")
    func assemblesReview() throws {
        let rho = 7700.0, E = 2500.0, intake = 2000.0
        let ratePerDay = (intake - E) / rho
        let records = (0..<60).map {
            DailyRecord(date: day($0), weightKg: 70.0 + ratePerDay * Double($0), kcalIn: intake, proteinG: 160)
        }
        let review = try #require(MetricsEngine.cutReview(records, config: .init(targetKg: 66, proteinFloorG: 155, window: 14)))

        #expect(review.date == day(59))
        let trend = try #require(TrendWeight.latest(records))
        #expect(isClose(review.trendKg, trend))
        #expect((review.rate?.kgPerWeek ?? 0) < 0)                 // losing
        #expect(abs(try #require(review.expenditure).kcalPerDay - E) < 10)
        #expect(abs(try #require(review.deficitKcal) - (E - intake)) < 12)  // ~500
        #expect(review.manualExpenditureKcal == nil)
        #expect(try #require(review.projection).kgPerWeek < 0)
        #expect(review.latestProteinG == 160)
        #expect(review.proteinFloorMet == true)                    // 160 >= 155
    }

    @Test("manual MacroFactor expenditure overrides the reconstructed deficit")
    func manualExpenditureOverrides() throws {
        let records = (0..<14).map {
            DailyRecord(date: day($0), weightKg: 66.0, kcalIn: 1900, proteinG: 150)
        }
        let review = try #require(MetricsEngine.cutReview(
            records, config: .init(proteinFloorG: 155, manualExpenditureKcal: 2400, window: 14)))
        #expect(review.manualExpenditureKcal == 2400)
        #expect(isClose(try #require(review.deficitKcal), 500))    // 2400 - 1900
        #expect(review.proteinFloorMet == false)                   // 150 < 155
    }

    @Test("protein floor is nil when not configured or not logged")
    func proteinFloorOptional() throws {
        let records = (0..<14).map { DailyRecord(date: day($0), weightKg: 66.0, kcalIn: 1900) }
        let review = try #require(MetricsEngine.cutReview(records, config: .init(window: 14)))
        #expect(review.proteinFloorMet == nil)
        #expect(review.latestProteinG == nil)
    }

    @Test("calorie trend + PFC are averaged over fully-logged days only")
    func calorieTrendAndPFC() throws {
        var records = (0..<14).map {
            DailyRecord(date: day($0), weightKg: 66.0, kcalIn: 2000, proteinG: 160, carbG: 200, fatG: 70)
        }
        records[13] = DailyRecord(date: day(13), weightKg: 66.0, kcalIn: 300, proteinG: 20, carbG: 30, fatG: 5) // forgotten day
        let review = try #require(MetricsEngine.cutReview(records, config: .init(window: 14)))
        #expect(isClose(try #require(review.meanIntakeKcal), 2000)) // 300-kcal day excluded
        #expect(isClose(try #require(review.meanProteinG), 160))
        #expect(isClose(try #require(review.meanCarbG), 200))
        #expect(isClose(try #require(review.meanFatG), 70))
    }

    @Test("protein floor uses the latest complete-intake day, not a forgotten/partial one")
    func proteinFloorUsesCompleteDay() throws {
        var records = (0..<14).map { DailyRecord(date: day($0), weightKg: 66.0, kcalIn: 2000, proteinG: 160) }
        records[13] = DailyRecord(date: day(13), weightKg: 66.0, kcalIn: 700, proteinG: 40) // forgotten/partial
        let review = try #require(MetricsEngine.cutReview(records, config: .init(proteinFloorG: 155, window: 14)))
        #expect(review.latestProteinG == 160)  // from the complete day, not the partial 40
        #expect(review.proteinFloorMet == true) // 160 >= 155
    }

    @Test("an implausibly low reconstructed expenditure is suppressed (incomplete intake)")
    func suppressesImplausibleExpenditure() throws {
        // Flat weight + tiny logged intake — the partial-day / sparse-nutrition
        // case seen on real data: E reconstructs to ~700 kcal, below any real
        // TDEE → mark it unreliable rather than show a nonsense number.
        let records = (0..<14).map { DailyRecord(date: day($0), weightKg: 66.0, kcalIn: 700, proteinG: 40) }
        let review = try #require(MetricsEngine.cutReview(records, config: .init(window: 14)))
        #expect(review.expenditure == nil)   // suppressed (< 1000 floor)
        #expect(review.deficitKcal == nil)   // no trusted expenditure → no deficit
        #expect(isClose(review.trendKg, 66.0)) // trend is unaffected
    }
}
