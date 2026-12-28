import OSLog
import PasslineCore
import SwiftData
import SwiftUI

@main
struct PasslineApp: App {
    let modelContainer: ModelContainer
    let storageRecoveryNotice: String?

    private static let logger = Logger(subsystem: "cn.mercwhl.Passline", category: "Storage")

    init() {
        do {
            self.modelContainer = try PasslineModelContainerFactory.makeContainer(enableCloudKit: true)
            self.storageRecoveryNotice = nil
        } catch {
            Self.logger.error("Primary ModelContainer initialization failed: \(error.localizedDescription, privacy: .public)")
            if let localContainer = try? PasslineModelContainerFactory.makeContainer(enableCloudKit: false) {
                self.modelContainer = localContainer
                self.storageRecoveryNotice = String(localized: "iCloud sync is temporarily unavailable. Switched to on-device storage.")
            } else if let memoryContainer = try? PasslineModelContainerFactory.makeContainer(enableCloudKit: false, inMemory: true) {
                self.modelContainer = memoryContainer
                self.storageRecoveryNotice = String(localized: "Local storage could not be opened. Passline is running in temporary recovery mode—changes may not persist after closing the app. Try again later or free up device storage.")
            } else {
                // Guaranteed minimal in-memory fallback with empty schema configuration
                let fallbackConfig = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
                self.modelContainer = try! ModelContainer(for: PasslineModelContainerFactory.schema, configurations: [fallbackConfig])
                self.storageRecoveryNotice = String(localized: "Local storage could not be opened. Passline is running in temporary recovery mode.")
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(storageRecoveryNotice: storageRecoveryNotice)
                .task {
                    StorefrontComplianceMonitor.shared.startObserving()
                }
        }
        .modelContainer(modelContainer)
    }
}
