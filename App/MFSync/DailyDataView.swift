import SwiftUI
import MFSyncKit

/// Per-day data browser: every synced day, grouped by month, newest first.
/// Backed by a `List` so long histories stay smooth — rows render lazily, so it
/// handles months/years of data without loading everything at once.
struct DailyDataView: View {
    let records: [DailyRecord]

    var body: some View {
        ZStack {
            LinearGradient(colors: [DailyTheme.bgTop, DailyTheme.bgBottom],
                           startPoint: .top, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            content
        }
        .navigationTitle("Daily data")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var content: some View {
        if records.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: "calendar").font(.system(size: 40))
                    .foregroundStyle(DailyTheme.accent.opacity(0.8))
                Text("No days yet — enable sync to pull your Apple Health history.")
                    .multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity).padding(.top, 80).padding(.horizontal, 24)
        } else {
            List {
                ForEach(months) { month in
                    Section {
                        ForEach(month.days, id: \.date) { DailyRow(record: $0) }
                            .listRowBackground(DailyTheme.card)
                            .listRowSeparatorTint(DailyTheme.stroke)
                    } header: {
                        Text(month.title)
                            .font(.caption.weight(.semibold)).tracking(0.6)
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }

    /// Records grouped into months (newest month first; newest day first within).
    private var months: [MonthGroup] {
        let calendar = Self.calendar
        let groups = Dictionary(grouping: records) { record -> Date in
            let comps = calendar.dateComponents([.year, .month], from: record.date)
            return calendar.date(from: comps) ?? record.date
        }
        return groups
            .map { key, recs in
                MonthGroup(key: key, title: Self.monthTitle(key),
                           days: recs.sorted { $0.date > $1.date })
            }
            .sorted { $0.key > $1.key }
    }

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = DayFileDecoder.defaultStatsTimeZone
        return calendar
    }

    private static func monthTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "LLLL yyyy"
        formatter.timeZone = DayFileDecoder.defaultStatsTimeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }
}

private struct MonthGroup: Identifiable {
    let key: Date          // first-of-month anchor, used for sorting
    let title: String      // e.g. "June 2026"
    let days: [DailyRecord]
    var id: Date { key }
}

private struct DailyRow: View {
    let record: DailyRecord

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(Self.dayNumber(record.date))
                    .font(.system(.headline, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                Text(Self.weekday(record.date))
                    .font(.caption2).foregroundStyle(.white.opacity(0.45))
            }
            .frame(width: 38, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                if let weight = record.weightKg {
                    Text("\(num(weight, 1)) kg")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                } else {
                    Text("no weigh-in").font(.subheadline).foregroundStyle(.white.opacity(0.35))
                }
                if let nutrition = nutritionLine {
                    Text(nutrition).font(.caption).foregroundStyle(.white.opacity(0.55))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    /// "1,964 kcal · P 116 · C 265 · F 50", omitting whatever wasn't logged.
    private var nutritionLine: String? {
        var parts: [String] = []
        if let kcal = record.kcalIn { parts.append("\(num(kcal, 0)) kcal") }
        let macros = [("P", record.proteinG), ("C", record.carbG), ("F", record.fatG)]
            .compactMap { label, value in value.map { "\(label) \(num($0, 0))" } }
        parts.append(contentsOf: macros)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func dayNumber(_ date: Date) -> String { formatted(date, "d") }
    private static func weekday(_ date: Date) -> String { formatted(date, "EEE") }

    private static func formatted(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = pattern
        formatter.timeZone = DayFileDecoder.defaultStatsTimeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }
}

private func num(_ x: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", x) }

private enum DailyTheme {
    static let accent = Color(red: 0.20, green: 0.83, blue: 0.69)
    static let bgTop = Color(red: 0.043, green: 0.071, blue: 0.125)
    static let bgBottom = Color(red: 0.055, green: 0.227, blue: 0.208)
    static let card = Color.white.opacity(0.06)
    static let stroke = Color.white.opacity(0.09)
}

#Preview {
    let cal = Calendar(identifier: .gregorian)
    let today = cal.startOfDay(for: Date())
    let sample = (0..<70).map { offset -> DailyRecord in
        let day = cal.date(byAdding: .day, value: -offset, to: today)!
        return DailyRecord(
            date: day,
            weightKg: offset.isMultiple(of: 2) ? 66.0 + Double(offset) * 0.02 : nil,
            kcalIn: offset.isMultiple(of: 3) ? 1900 + Double(offset) : nil,
            proteinG: offset.isMultiple(of: 3) ? 150 : nil,
            carbG: offset.isMultiple(of: 3) ? 200 : nil,
            fatG: offset.isMultiple(of: 3) ? 55 : nil
        )
    }
    return NavigationStack { DailyDataView(records: sample) }
}
