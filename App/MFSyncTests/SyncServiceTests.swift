import Foundation
import Testing
import MFSyncKit
@testable import MFSync

@Suite("SyncService — day-file schema contract")
struct SyncServiceTests {
    private func tokyoDate(_ y: Int, _ m: Int, _ d: Int) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = DayFileDecoder.defaultStatsTimeZone
        return try #require(calendar.date(from: DateComponents(year: y, month: m, day: d)))
    }

    @Test("json(for:) emits the expected keys")
    func emitsKeys() throws {
        let record = DailyRecord(date: try tokyoDate(2026, 6, 16), weightKg: 70.0, kcalIn: 2180, proteinG: 162)
        let data = SyncService.json(for: record)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["date"] as? String == "2026-06-16")
        #expect(object["source"] as? String == "mf-sync-app")
        #expect(object["tz"] as? String == "Asia/Tokyo")
        #expect(object["weight_kg"] as? Double == 70.0)
        #expect(object["kcal_in"] as? Double == 2180)
        #expect(object["protein_g"] as? Double == 162)
    }

    @Test("json(for:) round-trips back through DayFileDecoder unchanged")
    func roundTripsThroughDecoder() throws {
        let date = try tokyoDate(2026, 6, 16)
        let record = DailyRecord(date: date, weightKg: 70.0, kcalIn: 2180, proteinG: 162)
        let decoded = DayFileDecoder.decode([SyncService.json(for: record)])
        #expect(decoded == [record])
    }

    @Test("missing fields are omitted from the JSON")
    func omitsMissingFields() throws {
        let record = DailyRecord(date: try tokyoDate(2026, 6, 16), weightKg: 70.0)
        let object = try #require(try JSONSerialization.jsonObject(with: SyncService.json(for: record)) as? [String: Any])
        #expect(object["weight_kg"] as? Double == 70.0)
        #expect(object["kcal_in"] == nil)
        #expect(object["protein_g"] == nil)
    }
}
