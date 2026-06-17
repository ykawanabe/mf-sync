import Foundation
import MFSyncKit

// mfsync — read the per-day JSON files (one YYYY-MM-DD.json per day, dropped to
// iCloud Drive) and print the recent intake review. No network: just local file
// read → MFSyncKit → stdout.
//
//   swift run mfsync [dir] [--protein-floor <g>] [--window <days>]
//
// `dir` defaults to the iCloud MF-Sync folder (see p0/READ.md).

func runMfsync() {
    var args = Array(CommandLine.arguments.dropFirst())

    func flagValue(_ name: String) -> String? {
        guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
        let value = args[index + 1]
        args.removeSubrange(index...(index + 1))
        return value
    }

    func hasFlag(_ name: String) -> Bool {
        guard let index = args.firstIndex(of: name) else { return false }
        args.remove(at: index)
        return true
    }

    let jsonOutput = hasFlag("--json")
    let proteinFloor = flagValue("--protein-floor").flatMap(Double.init)
    let window = flagValue("--window").flatMap(Int.init) ?? MetricsEngine.defaultWindow

    func hasDayFiles(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: nil) else { return false }
        return entries.contains { $0.pathExtension.lowercased() == "json" }
    }

    // Candidate locations, account-agnostic: $MFSYNC_DIR, then any iCloud app
    // container ending in "MFSync" (the MFSync app writes to its own container),
    // then the manual Shortcut's iCloud Drive folder.
    let mobileDocs = NSString(string: "~/Library/Mobile Documents").expandingTildeInPath
    var candidates: [String] = []
    if let env = ProcessInfo.processInfo.environment["MFSYNC_DIR"], !env.isEmpty {
        candidates.append(env)
    }
    if let names = try? FileManager.default.contentsOfDirectory(atPath: mobileDocs) {
        for name in names.sorted() where name.hasPrefix("iCloud~") && name.hasSuffix("MFSync") {
            candidates.append("\(mobileDocs)/\(name)/Documents/MF-Sync")
        }
    }
    candidates.append("\(mobileDocs)/com~apple~CloudDocs/MF-Sync")

    guard let dirPath = args.first ?? candidates.first(where: hasDayFiles) else {
        print("mfsync: no day-files yet. Run the MFSync app (or a producer Shortcut) —")
        print("        it writes YYYY-MM-DD.json to one of:")
        candidates.forEach { print("          \($0)") }
        print("        or set MFSYNC_DIR, or pass a directory.")
        return
    }

    let directory = URL(fileURLWithPath: dirPath, isDirectory: true)
    guard let entries = try? FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: nil) else {
        FileHandle.standardError.write(Data("mfsync: cannot read directory \(dirPath)\n".utf8))
        exit(1)
    }

    let jsonURLs = entries
        .filter { $0.pathExtension.lowercased() == "json" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    let datas = jsonURLs.compactMap { try? Data(contentsOf: $0) }
    let records = DayFileDecoder.decode(datas)

    guard !records.isEmpty else {
        print("mfsync: no day-files found in \(dirPath)")
        return
    }

    let config = MetricsEngine.Config(proteinFloorG: proteinFloor, window: window)
    guard let review = MetricsEngine.intakeReview(records, config: config) else {
        print("mfsync: \(records.count) day(s) loaded, but none had logged intake")
        return
    }

    // ── format ──────────────────────────────────────────────────────────────
    let dateFmt = DateFormatter()
    dateFmt.dateFormat = "yyyy-MM-dd"
    dateFmt.timeZone = DayFileDecoder.defaultStatsTimeZone

    if jsonOutput {
        var obj: [String: Any] = [
            "date": dateFmt.string(from: review.date),
            "days": records.count,
        ]
        if let protein = review.latestProteinG { obj["protein_g"] = protein }
        if let met = review.proteinFloorMet { obj["protein_floor_met"] = met }
        if let kcal = review.meanIntakeKcal { obj["mean_intake_kcal"] = kcal }
        if let p = review.meanProteinG { obj["mean_protein_g"] = p }
        if let c = review.meanCarbG { obj["mean_carb_g"] = c }
        if let f = review.meanFatG { obj["mean_fat_g"] = f }
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .prettyPrinted])) ?? Data()
        print(String(decoding: data, as: UTF8.self))
        return
    }

    func num(_ x: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", x) }

    print("MF Sync — intake review (as of \(dateFmt.string(from: review.date)), \(records.count) days)")

    if let protein = review.latestProteinG {
        let mark = review.proteinFloorMet == true ? "\u{2713} above floor"
            : review.proteinFloorMet == false ? "\u{2717} BELOW floor" : ""
        print("  Protein        \(num(protein, 0)) g   \(mark)")
    }

    if let kcal = review.meanIntakeKcal {
        var line = "  Intake (avg)   \(num(kcal, 0)) kcal/day"
        let macros = [("P", review.meanProteinG), ("C", review.meanCarbG), ("F", review.meanFatG)]
            .compactMap { label, value in value.map { "\(label) \(num($0, 0))g" } }
        if !macros.isEmpty { line += "   (\(macros.joined(separator: " \u{00B7} ")))" }
        print(line)
    }
}

runMfsync()
