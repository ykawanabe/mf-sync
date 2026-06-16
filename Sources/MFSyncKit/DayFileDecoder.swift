import Foundation

/// Decodes the P0 producer's per-day JSON files (one `YYYY-MM-DD.json` per day,
/// matching `p0/sample-day.json`) into engine records. This is the data-contract
/// boundary: the day key is bucketed to midnight in a fixed stats timezone here
/// (CLAUDE.md dev rule #6), so the pure engine never has to reason about
/// timezones. Decoding is pure (Data in, records out); the file I/O lives in the
/// `mfsync` CLI. (Stub: implementation comes after the tests fail.)
public enum DayFileDecoder {
    /// Default stats timezone for day-bucketing (decision #5: Asia/Tokyo).
    public static let defaultStatsTimeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt

    /// One day's record as written by the producer. Unknown keys (carb_g, fat_g,
    /// source, …) are ignored.
    public struct DayFile: Decodable, Equatable, Sendable {
        public let date: String
        public let weightKg: Double?
        public let kcalIn: Double?
        public let proteinG: Double?
        public let carbG: Double?
        public let fatG: Double?

        enum CodingKeys: String, CodingKey {
            case date
            case weightKg = "weight_kg"
            case kcalIn = "kcal_in"
            case proteinG = "protein_g"
            case carbG = "carb_g"
            case fatG = "fat_g"
        }
    }

    /// Decode + map day-files into engine records, dropping unparseable rows,
    /// deduping by day (last wins), and sorting ascending by date.
    public static func decode(
        _ jsonDatas: [Data],
        statsTimeZone: TimeZone = defaultStatsTimeZone
    ) -> [DailyRecord] {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = statsTimeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)

        let decoder = JSONDecoder()
        var byDay: [Date: DailyRecord] = [:]
        for json in jsonDatas {
            guard let file = try? decoder.decode(DayFile.self, from: json),
                  let date = formatter.date(from: file.date) else { continue }
            byDay[date] = DailyRecord(
                date: date,
                weightKg: file.weightKg,
                kcalIn: file.kcalIn,
                proteinG: file.proteinG,
                carbG: file.carbG,
                fatG: file.fatG
            )
        }
        return byDay.values.sorted { $0.date < $1.date }
    }
}
