import SwiftUI
import MFSyncKit

@MainActor
final class DashboardViewModel: ObservableObject {
    enum Phase: Equatable { case idle, loading, ready, failed(String) }

    @Published var phase: Phase = .idle
    @Published var asOf: String = ""
    @Published var review: CutReview?

    // Default cut config — adjust to your own goal weight + protein floor.
    var config = MetricsEngine.Config(targetKg: 63.5, proteinFloorG: 155)

    private let health = HealthKitService()

    func enableSync() async {
        phase = .loading
        do {
            try await health.requestAuthorization()
            let records = try await health.readRecords()
            try SyncService().write(records)
            guard let review = MetricsEngine.cutReview(records, config: config) else {
                phase = .failed("No weigh-in yet — log a weight in MacroFactor / Withings, then sync again.")
                return
            }
            self.review = review
            asOf = Self.dateString(review.date)
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Populate with a sample review for previews / `--demo` screenshots.
    func loadDemo() {
        review = CutReview(
            date: Date(timeIntervalSince1970: 1_781_568_000),
            trendKg: 70.12,
            rate: CutMetrics.Rate(kgPerWeek: -0.45, percentPerWeek: -0.68),
            expenditure: Expenditure.Estimate(kcalPerDay: 2480, stdError: 60, sampleDays: 14, calendarSpanDays: 13),
            manualExpenditureKcal: nil,
            deficitKcal: 480,
            projection: CutMetrics.Projection(daysToTarget: 38, kgPerWeek: -0.45),
            latestProteinG: 168,
            proteinFloorMet: true,
            meanIntakeKcal: 2010,
            meanProteinG: 168,
            meanCarbG: 195,
            meanFatG: 62
        )
        asOf = "2026-06-16"
        phase = .ready
    }

    nonisolated static func dateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, yyyy"
        formatter.timeZone = DayFileDecoder.defaultStatsTimeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }
}

private enum Theme {
    static let accent = Color(red: 0.20, green: 0.83, blue: 0.69)
    static let warn = Color(red: 0.98, green: 0.62, blue: 0.30)
    static let bgTop = Color(red: 0.043, green: 0.071, blue: 0.125)
    static let bgBottom = Color(red: 0.055, green: 0.227, blue: 0.208)
    static let card = Color.white.opacity(0.06)
    static let stroke = Color.white.opacity(0.09)
}

private func num(_ x: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", x) }

struct DashboardView: View {
    @StateObject private var model = DashboardViewModel()

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.bgTop, Theme.bgBottom],
                           startPoint: .top, endPoint: .bottomTrailing)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView { content.padding(20) }
                syncButton.padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            if CommandLine.arguments.contains("--demo") { model.loadDemo() }
        }
    }

    @ViewBuilder private var content: some View {
        header
        switch model.phase {
        case .idle:
            prompt("Enable Sync to read MacroFactor nutrition + body weight from Apple Health and reconstruct your cut review.", icon: "figure.run")
        case .loading:
            VStack(spacing: 12) {
                ProgressView().tint(Theme.accent)
                Text("Reading Apple Health…").foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity).padding(.top, 60)
        case .failed(let message):
            prompt(message, icon: "exclamationmark.triangle")
        case .ready:
            if let review = model.review { reviewBody(review) }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("MF Sync").font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(.white)
                if model.phase == .ready, !model.asOf.isEmpty {
                    Text("Cut review · \(model.asOf)").font(.subheadline).foregroundStyle(.white.opacity(0.5))
                }
            }
            Spacer()
            Image(systemName: "chart.line.downtrend.xyaxis")
                .font(.title2).foregroundStyle(Theme.accent)
        }
        .padding(.bottom, 8)
    }

    @ViewBuilder private func reviewBody(_ review: CutReview) -> some View {
        // Hero — trend weight + rate
        VStack(alignment: .leading, spacing: 8) {
            Text("TREND WEIGHT").font(.caption).foregroundStyle(.white.opacity(0.5)).tracking(1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(num(review.trendKg, 2)).font(.system(size: 56, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("kg").font(.title3).foregroundStyle(.white.opacity(0.55))
            }
            if let rate = review.rate {
                let losing = rate.kgPerWeek < 0
                HStack(spacing: 6) {
                    Image(systemName: losing ? "arrow.down.right" : "arrow.up.right")
                    Text("\(num(abs(rate.kgPerWeek), 2)) kg/wk · \(num(abs(rate.percentPerWeek), 2))%/wk")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(losing ? Theme.accent : Theme.warn)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background((losing ? Theme.accent : Theme.warn).opacity(0.14), in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)

        // Metric cards
        VStack(spacing: 12) {
            expenditureCard(review)
            if let deficit = review.deficitKcal {
                MetricCard(icon: "flame", title: "Deficit",
                           value: "\(num(deficit, 0)) kcal/day",
                           subtitle: deficit > 0 ? "in a deficit" : "surplus",
                           tint: deficit > 0 ? Theme.accent : Theme.warn)
            }
            if let kcal = review.meanIntakeKcal {
                let pfc = [("P", review.meanProteinG), ("C", review.meanCarbG), ("F", review.meanFatG)]
                    .compactMap { label, value in value.map { "\(label) \(num($0, 0))g" } }
                    .joined(separator: " · ")
                MetricCard(icon: "fork.knife", title: "Intake · avg",
                           value: "\(num(kcal, 0)) kcal/day",
                           subtitle: pfc.isEmpty ? nil : pfc, tint: Theme.accent)
            }
            if let p = review.projection {
                let eta = DashboardViewModel.dateString(review.date.addingTimeInterval(p.daysToTarget * 86_400))
                MetricCard(icon: "target", title: "Projection",
                           value: "\(num(p.daysToTarget, 0)) days to target",
                           subtitle: "≈ \(eta)")
            }
            if let protein = review.latestProteinG {
                let met = review.proteinFloorMet == true
                MetricCard(icon: met ? "checkmark.seal.fill" : "xmark.seal",
                           title: "Protein",
                           value: "\(num(protein, 0)) g",
                           subtitle: met ? "above floor" : "below 155 g floor",
                           tint: met ? Theme.accent : Theme.warn)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder private func expenditureCard(_ review: CutReview) -> some View {
        if let manual = review.manualExpenditureKcal {
            MetricCard(icon: "bolt", title: "Expenditure",
                       value: "\(num(manual, 0)) kcal/day", subtitle: "manual · from MacroFactor", tint: Theme.accent)
        } else if let e = review.expenditure {
            MetricCard(icon: "bolt", title: "Expenditure",
                       value: "\(num(e.kcalPerDay, 0)) ± \(num(1.96 * e.stdError, 0)) kcal/day",
                       subtitle: "\(e.sampleDays) pts / \(num(e.calendarSpanDays, 0)) d · line-fit band", tint: Theme.accent)
        } else {
            MetricCard(icon: "bolt.slash", title: "Expenditure",
                       value: "Insufficient data", subtitle: "needs a fully-logged window", tint: .white.opacity(0.6))
        }
    }

    private var syncButton: some View {
        Button {
            Task { await model.enableSync() }
        } label: {
            Text(model.phase == .ready ? "Refresh" : "Enable Sync")
                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 16)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(Theme.bgTop)
        }
        .disabled(model.phase == .loading)
        .opacity(model.phase == .loading ? 0.6 : 1)
    }

    private func prompt(_ text: String, icon: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(Theme.accent.opacity(0.8))
            Text(text).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity).padding(.top, 60).padding(.horizontal, 8)
    }
}

private struct MetricCard: View {
    let icon: String
    let title: String
    let value: String
    var subtitle: String? = nil
    var tint: Color = .white

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(tint).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(title.uppercased()).font(.caption2).foregroundStyle(.white.opacity(0.45)).tracking(0.6)
                Text(value).font(.headline).foregroundStyle(.white)
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.5)) }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.stroke, lineWidth: 1))
    }
}

#Preview {
    let model = DashboardViewModel()
    model.loadDemo()
    return DashboardView()
}
