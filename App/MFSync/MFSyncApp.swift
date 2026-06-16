import SwiftUI

@main
struct MFSyncApp: App {
    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    var body: some Scene {
        WindowGroup {
            DashboardView()
        }
    }
}

#if canImport(UIKit)
import UIKit

/// Registers HealthKit background delivery at every launch (including the silent
/// background launches HealthKit triggers when new samples arrive), so new
/// MacroFactor/Withings data auto-syncs to the iCloud `MF-Sync/` folder without
/// the user opening the app. Runtime is device-only (HealthKit returns no data
/// on the simulator); it compiles + links on the simulator.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    private let health = HealthKitService()
    private let sync = SyncService()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        Task { @MainActor [health, sync] in
            try? await health.enableBackgroundDelivery()
            health.startObserving {
                guard let records = try? await health.readRecords(daysBack: 30) else { return }
                try? sync.write(records)
            }
        }
        return true
    }
}
#endif
