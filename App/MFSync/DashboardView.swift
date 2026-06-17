import SwiftUI
import MFSyncKit

@MainActor
final class DashboardViewModel: ObservableObject {
    enum Phase: Equatable { case idle, loading, ready, failed(String) }

    @Published var phase: Phase = .idle
    @Published var records: [DailyRecord] = []

    private let health = HealthKitService()
    private let sync = SyncService()

    /// Restore the synced day-files on launch, so the list isn't blank after a
    /// relaunch (data persists in iCloud even when the user doesn't press "Enable
    /// Sync" again). No-op while a sync is running, and stays on `.idle` (the
    /// Enable Sync prompt) when nothing is synced yet.
    func loadCached() {
        guard phase == .idle else { return }
        let cached = sync.read()
        guard !cached.isEmpty else { return }
        records = cached
        phase = .ready
    }

    func enableSync() async {
        phase = .loading
        do {
            try await health.requestAuthorization()
            let read = try await health.readRecords()
            try sync.write(read)
            records = read
            guard !read.isEmpty else {
                phase = .failed("No food logged yet — log meals in MacroFactor, then sync again.")
                return
            }
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Populate with a sample history for previews / `--demo` screenshots.
    func loadDemo() {
        records = Self.demoRecords()
        phase = .ready
    }

    private static func demoRecords() -> [DailyRecord] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = DayFileDecoder.defaultStatsTimeZone
        let today = calendar.startOfDay(for: Date())
        return (0..<75).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let logged = offset % 3 != 2
            return DailyRecord(
                date: day,
                kcalIn: logged ? 1850 + Double(offset % 7) * 60 : nil,
                proteinG: logged ? 150 + Double(offset % 5) * 4 : nil,
                carbG: logged ? 190 + Double(offset % 6) * 8 : nil,
                fatG: logged ? 52 + Double(offset % 4) * 3 : nil
            )
        }
    }
}

enum Theme {
    static let accent = Color(red: 0.20, green: 0.83, blue: 0.69)
    static let bgTop = Color(red: 0.043, green: 0.071, blue: 0.125)
    static let bgBottom = Color(red: 0.055, green: 0.227, blue: 0.208)
    static let card = Color.white.opacity(0.06)
    static let stroke = Color.white.opacity(0.09)
}

struct DashboardView: View {
    @StateObject private var model = DashboardViewModel()

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Theme.bgTop, Theme.bgBottom],
                               startPoint: .top, endPoint: .bottomTrailing)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    header.padding(.horizontal, 20).padding(.top, 8)
                    content
                    syncButton.padding(.horizontal, 20).padding(.bottom, 8)
                }
            }
            .preferredColorScheme(.dark)
            .toolbar(.hidden, for: .navigationBar)
            .task {
                if CommandLine.arguments.contains("--demo") { model.loadDemo() }
                else { model.loadCached() }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("MF Sync").font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(.white)
            if model.phase == .ready {
                Text("\(model.records.count) days from Apple Health")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 8)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .idle:
            prompt("Enable Sync to pull your MacroFactor food log from Apple Health.", icon: "fork.knife")
        case .loading:
            VStack(spacing: 12) {
                ProgressView().tint(Theme.accent)
                Text("Reading Apple Health…").foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            prompt(message, icon: "exclamationmark.triangle")
        case .ready:
            DailyList(records: model.records)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.horizontal, 24)
    }
}

#Preview {
    let model = DashboardViewModel()
    model.loadDemo()
    return DashboardView()
}
