import Foundation
import Testing
@testable import MFSyncKit

@Suite("TrendWeight EWMA")
struct TrendWeightTests {
    // Deterministic, timezone-free day builder: day 0 = epoch, +n days.
    private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(n) * 86_400) }
    private func rec(_ n: Int, _ weightKg: Double?) -> DailyRecord {
        DailyRecord(date: day(n), weightKg: weightKg)
    }
    private func isClose(_ a: Double, _ b: Double, tol: Double = 1e-9) -> Bool { abs(a - b) <= tol }

    @Test("empty input yields no trend")
    func empty() {
        #expect(TrendWeight.series([]).isEmpty)
        #expect(TrendWeight.latest([]) == nil)
    }

    @Test("first measured day seeds the trend at its own weight")
    func seed() {
        let records = [rec(0, 70.0)]
        let s = TrendWeight.series(records)
        #expect(s.count == 1)
        #expect(s.first?.trendKg == 70.0)
        #expect(TrendWeight.latest(records) == 70.0)
    }

    @Test("two days apply the EWMA recurrence with alpha 0.1")
    func twoDays() {
        let s = TrendWeight.series([rec(0, 70.0), rec(1, 71.0)])
        #expect(s.count == 2)
        #expect(isClose(s[0].trendKg, 70.0))
        #expect(isClose(s[1].trendKg, 70.1)) // 70 + 0.1*(71-70)
    }

    @Test("three days compound the recurrence")
    func threeDays() {
        let s = TrendWeight.series([rec(0, 70.0), rec(1, 71.0), rec(2, 69.0)])
        #expect(isClose(s[2].trendKg, 69.99)) // 70.1 + 0.1*(69-70.1)
    }

    @Test("missing-weight days are skipped, not carried forward")
    func skipsMissingDays() {
        let withGap = TrendWeight.series([rec(0, 70.0), rec(1, nil), rec(2, 71.0)])
        #expect(withGap.count == 2)
        #expect(withGap.map(\.date) == [day(0), day(2)])
        // Identical to the same measured days with no gap row at all:
        let dense = TrendWeight.series([rec(0, 70.0), rec(2, 71.0)])
        #expect(isClose(withGap[1].trendKg, dense[1].trendKg))
        #expect(isClose(withGap[1].trendKg, 70.1))
    }

    @Test("input is sorted by date before smoothing")
    func sortsByDate() {
        let unsorted = TrendWeight.series([rec(2, 69.0), rec(0, 70.0), rec(1, 71.0)])
        let sorted = TrendWeight.series([rec(0, 70.0), rec(1, 71.0), rec(2, 69.0)])
        #expect(unsorted.map(\.date) == [day(0), day(1), day(2)])
        #expect(zip(unsorted, sorted).allSatisfy { isClose($0.trendKg, $1.trendKg) })
    }

    @Test("constant weight keeps the trend flat")
    func constantWeight() {
        let s = TrendWeight.series((0..<10).map { rec($0, 65.0) })
        #expect(s.allSatisfy { isClose($0.trendKg, 65.0) })
    }

    @Test("trend lags a step change and converges toward the new level")
    func lagsAndConverges() {
        var records = [rec(0, 70.0)]
        records += (1...60).map { rec($0, 72.0) }
        let s = TrendWeight.series(records)
        #expect(s[1].trendKg > 70.0)        // started moving
        #expect(s.last!.trendKg < 72.0)     // never overshoots
        #expect(isClose(s.last!.trendKg, 72.0, tol: 0.01)) // converged
        let tail = s.dropFirst().map(\.trendKg)
        #expect(zip(tail, tail.dropFirst()).allSatisfy { $0 <= $1 + 1e-12 }) // monotone up
    }

    @Test("alpha is configurable")
    func customAlpha() {
        let s = TrendWeight.series([rec(0, 70.0), rec(1, 80.0)], alpha: 0.5)
        #expect(isClose(s[1].trendKg, 75.0)) // 70 + 0.5*(80-70)
    }

    @Test("a non-finite weight is treated as missing")
    func skipsNonFiniteWeight() {
        let s = TrendWeight.series([rec(0, 70.0), rec(1, .nan), rec(2, 71.0)])
        #expect(s.count == 2)
        #expect(s.allSatisfy { $0.trendKg.isFinite })
        #expect(isClose(s[1].trendKg, 70.1))
    }
}
