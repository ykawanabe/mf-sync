import Foundation
import Testing
@testable import MFSyncKit

@Suite("DayFile decoding")
struct DayFileDecoderTests {
    private func data(_ s: String) -> Data { Data(s.utf8) }

    @Test("decodes the P0 sample-day schema into a DailyRecord")
    func decodesSample() throws {
        let json = #"""
        {"date":"2026-06-16","kcal_in":2180,"protein_g":162,"carb_g":205,"fat_g":60,"weight_kg":70.0,"source":"test","tz":"Asia/Tokyo"}
        """#
        let records = DayFileDecoder.decode([data(json)])
        #expect(records.count == 1)
        let record = try #require(records.first)
        #expect(record.weightKg == 70.0)
        #expect(record.kcalIn == 2180)
        #expect(record.proteinG == 162)
        #expect(record.carbG == 205)
        #expect(record.fatG == 60)
    }

    @Test("buckets the date at midnight in the stats timezone")
    func bucketsDate() throws {
        let records = DayFileDecoder.decode([data(#"{"date":"2026-06-16","weight_kg":66.0}"#)])
        let record = try #require(records.first)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = DayFileDecoder.defaultStatsTimeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: record.date)
        #expect(parts.year == 2026 && parts.month == 6 && parts.day == 16)
        #expect(parts.hour == 0 && parts.minute == 0)
    }

    @Test("sorts by date and drops unparseable rows")
    func sortsAndDrops() {
        let records = DayFileDecoder.decode([
            data(#"{"date":"2026-06-17","weight_kg":66.1}"#),
            data(#"{"date":"not-a-date","weight_kg":1}"#),
            data(#"{"date":"2026-06-15","weight_kg":66.3}"#),
        ])
        #expect(records.count == 2)
        #expect(records.map(\.weightKg) == [66.3, 66.1]) // ascending by date
    }

    @Test("dedupes a repeated day, last file wins")
    func dedupesByDay() throws {
        let records = DayFileDecoder.decode([
            data(#"{"date":"2026-06-16","weight_kg":66.0,"kcal_in":2000}"#),
            data(#"{"date":"2026-06-16","weight_kg":66.5,"kcal_in":2200}"#),
        ])
        #expect(records.count == 1)
        #expect(records.first?.weightKg == 66.5)
    }

    @Test("missing fields decode as nil")
    func missingFields() throws {
        let records = DayFileDecoder.decode([data(#"{"date":"2026-06-16"}"#)])
        let record = try #require(records.first)
        #expect(record.weightKg == nil)
        #expect(record.kcalIn == nil)
        #expect(record.proteinG == nil)
    }

    @Test("garbage JSON is dropped, not fatal")
    func dropsGarbage() {
        let records = DayFileDecoder.decode([data("not json at all"), data(#"{"date":"2026-06-16","weight_kg":66.0}"#)])
        #expect(records.count == 1)
    }
}
