import Foundation
import MFSyncKit

// mfsync — read the P0 producer's per-day JSON files (one YYYY-MM-DD.json per
// day, dropped to iCloud Drive) and print the weekly cut review. No network:
// just local file read → MFSyncKit → stdout.
//
//   swift run mfsync [dir] [--target <kg>] [--protein-floor <g>]
//                          [--expenditure <kcal>] [--window <days>]
//
// `dir` defaults to the iCloud MF-Sync folder (see p0/READ.md). `--expenditure`
// supplies MacroFactor's own number for the deficit (the trend-first fallback).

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
    let targetKg = flagValue("--target").flatMap(Double.init)
    let proteinFloor = flagValue("--protein-floor").flatMap(Double.init)
    let manualExpenditure = flagValue("--expenditure").flatMap(Double.init)
    let window = flagValue("--window").flatMap(Int.init) ?? Expenditure.defaultWindow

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

    let config = MetricsEngine.Config(
        targetKg: targetKg,
        proteinFloorG: proteinFloor,
        manualExpenditureKcal: manualExpenditure,
        window: window
    )
    guard let review = MetricsEngine.cutReview(records, config: config) else {
        print("mfsync: \(records.count) day(s) loaded, but none had a weigh-in")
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
            "trend_kg": review.trendKg,
        ]
        if let rate = review.rate {
            obj["rate_kg_per_week"] = rate.kgPerWeek
            obj["rate_pct_per_week"] = rate.percentPerWeek
        }
        if let estimate = review.expenditure {
            obj["expenditure_kcal"] = estimate.kcalPerDay
            obj["expenditure_band_95_kcal"] = 1.96 * estimate.stdError
            obj["expenditure_sample_days"] = estimate.sampleDays
            obj["expenditure_span_days"] = estimate.calendarSpanDays
        }
        if let manual = review.manualExpenditureKcal { obj["manual_expenditure_kcal"] = manual }
        if let deficit = review.deficitKcal { obj["deficit_kcal"] = deficit }
        if let projection = review.projection {
            obj["projection_days_to_target"] = projection.daysToTarget
            obj["projection_eta"] = dateFmt.string(from: review.date.addingTimeInterval(projection.daysToTarget * 86_400))
        }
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

    print("MF Sync — cut review (as of \(dateFmt.string(from: review.date)), \(records.count) days)")

    if let rate = review.rate {
        print("  Trend weight   \(num(review.trendKg, 2)) kg   (\(num(rate.kgPerWeek, 2)) kg/wk, \(num(rate.percentPerWeek, 2))%/wk)")
    } else {
        print("  Trend weight   \(num(review.trendKg, 2)) kg   (rate: need \u{2265}3 weigh-ins in the window)")
    }

    if let manual = review.manualExpenditureKcal {
        print("  Expenditure    \(num(manual, 0)) kcal/day   (manual, from MacroFactor)")
    } else if let estimate = review.expenditure {
        let band = num(1.96 * estimate.stdError, 0)
        print("  Expenditure    \(num(estimate.kcalPerDay, 0)) kcal/day   \u{00B1}\(band) (95%, line-fit only) [\(estimate.sampleDays) pts / \(num(estimate.calendarSpanDays, 0)) d]")
    } else {
        print("  Expenditure    (insufficient data \u{2014} needs \u{2265}3 weigh-ins + intake in the window)")
    }

    if let deficit = review.deficitKcal {
        let tag = deficit > 0 ? "  (in a deficit)" : deficit < 0 ? "  (in a surplus)" : ""
        print("  Deficit        \(num(deficit, 0)) kcal/day\(tag)")
    }

    if let projection = review.projection {
        let eta = dateFmt.string(from: review.date.addingTimeInterval(projection.daysToTarget * 86_400))
        print("  Projection     \(num(projection.daysToTarget, 0)) d to target (\u{2248} \(eta))")
    }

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
