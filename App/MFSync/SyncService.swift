import Foundation
import MFSyncKit

/// Writes one `YYYY-MM-DD.json` per day into the iCLoud `MF-Sync/` folder, in the
/// exact P0 schema (`p0/sample-day.json`) so the `mfsync` CLI / the agent read it
/// back unchanged. The JSON encoding is pure + tested; the file write is thin I/O.
struct SyncService {
    let directory: URL

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else if let ubiquity = FileManager.default.url(forUbiquityContainerIdentifier: nil) {
            // TODO(device): needs the iCloud container entitlement to be non-nil.
            self.directory = ubiquity.appendingPathComponent("Documents/MF-Sync", isDirectory: true)
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.directory = docs.appendingPathComponent("MF-Sync", isDirectory: true)
        }
    }

    private static func dayFormatter(_ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        return formatter
    }

    /// The exact P0 day-file JSON for one record. Only present fields are emitted.
    static func json(
        for record: DailyRecord,
        statsTimeZone: TimeZone = DayFileDecoder.defaultStatsTimeZone
    ) -> Data {
        let day = dayFormatter(statsTimeZone).string(from: record.date)
        var object: [String: Any] = [
            "date": day,
            "source": "mf-sync-app",
            "tz": statsTimeZone.identifier,
        ]
        if let weightKg = record.weightKg { object["weight_kg"] = weightKg }
        if let kcalIn = record.kcalIn { object["kcal_in"] = kcalIn }
        if let proteinG = record.proteinG { object["protein_g"] = proteinG }
        if let carbG = record.carbG { object["carb_g"] = carbG }
        if let fatG = record.fatG { object["fat_g"] = fatG }
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    /// Write every record as its own day-file (overwriting that day).
    func write(_ records: [DailyRecord], statsTimeZone: TimeZone = DayFileDecoder.defaultStatsTimeZone) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let formatter = Self.dayFormatter(statsTimeZone)
        for record in records {
            let url = directory.appendingPathComponent("\(formatter.string(from: record.date)).json")
            try Self.json(for: record, statsTimeZone: statsTimeZone).write(to: url, options: .atomic)
        }
    }

    /// Read every previously-synced day-file back into engine records. Returns the
    /// records sorted ascending by day; returns `[]` when nothing has been synced
    /// yet (no folder / no files). Lets the dashboard restore its last cut review
    /// on launch without re-reading HealthKit.
    func read(statsTimeZone: TimeZone = DayFileDecoder.defaultStatsTimeZone) -> [DailyRecord] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        ) else { return [] }
        let datas = urls
            .filter { $0.pathExtension == "json" }
            .compactMap { try? Data(contentsOf: $0) }
        return DayFileDecoder.decode(datas, statsTimeZone: statsTimeZone)
    }
}
