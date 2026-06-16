import Foundation
import Testing
@testable import MFSyncKit

/// Golden check: fed a captured real weight series, the EWMA must reproduce the
/// reference trend recorded alongside it. The series is personal data, so the
/// fixture is gitignored (`Evals/fixtures/*.local.json`). This test runs only
/// where that local golden exists and auto-skips in CI / a fresh clone — the
/// same "skip the eval without a golden" contract as `docs/DEV_LOOP.md` Tier 2.
@Suite("TrendWeight — golden")
struct TrendWeightBaselineTests {
    private static let fixtureURL: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // MFSyncKitTests/
        .deletingLastPathComponent()   // Tests/
        .deletingLastPathComponent()   // repo root
        .appendingPathComponent("Evals/fixtures/withings-weight.local.json")

    static var fixtureExists: Bool {
        FileManager.default.fileExists(atPath: fixtureURL.path)
    }

    private struct Golden: Decodable {
        let alpha: Double
        let expectedTrendKg: Double
        let series: [Row]
        struct Row: Decodable { let date: String; let weightKg: Double }
    }

    @Test(
        "reproduces the captured reference trend on the real weight series",
        .enabled(if: TrendWeightBaselineTests.fixtureExists)
    )
    func reproducesGoldenTrend() throws {
        let golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: Self.fixtureURL))

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.locale = Locale(identifier: "en_US_POSIX")

        var records: [DailyRecord] = []
        for row in golden.series {
            let date = try #require(formatter.date(from: row.date), "unparseable date: \(row.date)")
            records.append(DailyRecord(date: date, weightKg: row.weightKg))
        }

        let trend = try #require(TrendWeight.latest(records, alpha: golden.alpha))
        #expect(abs(trend - golden.expectedTrendKg) < 1e-6) // matches the captured reference
    }
}
