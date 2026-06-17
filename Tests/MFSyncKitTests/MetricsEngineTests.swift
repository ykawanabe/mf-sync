import Foundation
import Testing
@testable import MFSyncKit

@Suite("MetricsEngine — intake review")
struct MetricsEngineTests {
    private func isClose(_ a: Double, _ b: Double, tol: Double = 1e-9) -> Bool { abs(a - b) <= tol }
    private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(n) * 86_400) }

    @Test("nil when there are no records")
    func nilWithoutRecords() {
        #expect(MetricsEngine.intakeReview([]) == nil)
    }

    @Test("dates the review at the latest record")
    func datesAtLatest() throws {
        let records = (0..<14).map { DailyRecord(date: day($0), kcalIn: 2000, proteinG: 160) }
        let review = try #require(MetricsEngine.intakeReview(records))
        #expect(review.date == day(13))
    }

    @Test("protein floor is nil when not configured or not logged")
    func proteinFloorOptional() throws {
        let records = (0..<14).map { DailyRecord(date: day($0), kcalIn: 1900) }
        let review = try #require(MetricsEngine.intakeReview(records, config: .init(window: 14)))
        #expect(review.proteinFloorMet == nil)
        #expect(review.latestProteinG == nil)
    }

    @Test("calorie trend + PFC are averaged over fully-logged days only")
    func calorieTrendAndPFC() throws {
        var records = (0..<14).map {
            DailyRecord(date: day($0), kcalIn: 2000, proteinG: 160, carbG: 200, fatG: 70)
        }
        records[13] = DailyRecord(date: day(13), kcalIn: 300, proteinG: 20, carbG: 30, fatG: 5) // forgotten day
        let review = try #require(MetricsEngine.intakeReview(records, config: .init(window: 14)))
        #expect(isClose(try #require(review.meanIntakeKcal), 2000)) // 300-kcal day excluded
        #expect(isClose(try #require(review.meanProteinG), 160))
        #expect(isClose(try #require(review.meanCarbG), 200))
        #expect(isClose(try #require(review.meanFatG), 70))
    }

    @Test("protein floor uses the latest complete-intake day, not a forgotten/partial one")
    func proteinFloorUsesCompleteDay() throws {
        var records = (0..<14).map { DailyRecord(date: day($0), kcalIn: 2000, proteinG: 160) }
        records[13] = DailyRecord(date: day(13), kcalIn: 700, proteinG: 40) // forgotten/partial
        let review = try #require(MetricsEngine.intakeReview(records, config: .init(proteinFloorG: 155, window: 14)))
        #expect(review.latestProteinG == 160)  // from the complete day, not the partial 40
        #expect(review.proteinFloorMet == true) // 160 >= 155
    }
}
