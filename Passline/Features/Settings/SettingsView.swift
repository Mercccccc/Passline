import PasslineCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    let trips: [Trip]
    var onImportedTravelPack: (String) -> Void

    private let compliance = StorefrontComplianceMonitor.shared

    @State private var config = AIConfiguration.load()
    @State private var openAIKey = KeychainStore.load(account: AIConfiguration.openAIKeyAccount)
    @State private var geminiKey = KeychainStore.load(account: AIConfiguration.geminiKeyAccount)
    @State private var refreshNonce = 0
    @State private var lastCheckedAt: Date?
    @State private var isDiagnosticExpanded = !AppleFoundationModelsParser.availabilityStatus().isAvailable
    @State private var showingPackImporter = false
    @State private var savedToast = false
    @State private var refreshedFeedback = false
    @State private var showingCloudConsentAlert = false
    @State private var importErrorMessage: String?

    private var allowCloudAI: Bool {
        compliance.isCloudBYOKAllowed
    }

    private var effectiveStrategy: AIParsingStrategy {
        if !allowCloudAI && config.strategy == .cloudFirst {
            return .onDeviceFirst
        }
        return config.strategy
    }

    private var strategyPickerBinding: Binding<AIParsingStrategy> {
        Binding(
            get: { effectiveStrategy },
            set: { newValue in
                config.strategy = (!allowCloudAI && newValue == .cloudFirst) ? .onDeviceFirst : newValue
            }
        )
    }

    /// Reactive status evaluated directly in `body`.
    /// Because `SystemLanguageModel.default` conforms to `Observation.Observable`,
    /// SwiftUI automatically re-renders this view whenever system availability changes.
    private var liveOnDeviceStatus: OnDeviceAIStatus {
        _ = refreshNonce
        return AppleFoundationModelsParser.availabilityStatus(allowCloudAI: allowCloudAI)
    }

    private var isICloudSignedIn: Bool {
        _ = refreshNonce
        return FileManager.default.ubiquityIdentityToken != nil
    }

    private var appVersionText: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        return short
    }

    private var hasConfiguredActiveKey: Bool {
        switch config.cloudProvider {
        case .openAICompatible:
            return !openAIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .geminiNative:
            return !geminiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var body: some View {
        let status = liveOnDeviceStatus

        NavigationStack {
            Form {
                onDeviceAISection(status: status)

                if allowCloudAI && config.strategy != .offlineOnly {
                    cloudBYOKSection
                }

                syncAndShareSection
                aboutSection
            }
            .navigationTitle("Settings")
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    refreshNonce += 1
                    Task {
                        await compliance.refreshNow()
                    }
                }
            }
            .onChange(of: config.strategy) { _, _ in config.save() }
            .onChange(of: config.cloudProvider) { _, _ in config.save() }
            .onChange(of: config.sendOCRTextOnlyToCloud) { _, _ in config.save() }
            .onChange(of: config.hasConsentedToCloudAIDataSharing) { _, _ in config.save() }
            .fileImporter(
                isPresented: $showingPackImporter,
                allowedContentTypes: [
                    UTType(exportedAs: PasslineConstants.travelPackUTType),
                    .zip,
                    .data
                ]
            ) { result in
                switch result {
                case .success(let url):
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let data = try Data(contentsOf: url)
                        let summary = try TravelPackCodec.importPack(from: data, into: modelContext)
                        Haptics.success()
                        let title = summary.tripName ?? String(localized: "Travel Pack")
                        let added = summary.importedCount
                        let updated = summary.updatedCount
                        onImportedTravelPack(String(localized: "Imported \"\(title)\": \(added) added, \(updated) updated"))
                    } catch {
                        importErrorMessage = error.localizedDescription
                    }
                case .failure(let error):
                    importErrorMessage = error.localizedDescription
                }
            }
            .alert("Third-Party Cloud AI Consent", isPresented: $showingCloudConsentAlert) {
                Button("Agree & Save") {
                    config.hasConsentedToCloudAIDataSharing = true
                    persistConfig()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("When Cloud AI is enabled, OCR text from your vouchers (and compressed voucher images if Privacy Mode is off) will be sent directly to your configured \(config.cloudProvider.displayName) provider for structured extraction. Data never passes through Passline servers, and you can revoke consent or clear your API key anytime.")
            }
            .alert(
                "Import Failed",
                isPresented: Binding(
                    get: { importErrorMessage != nil },
                    set: { if !$0 { importErrorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) { importErrorMessage = nil }
            } message: {
                Text(importErrorMessage ?? "")
            }
        }
    }

    // MARK: - On-Device AI & Diagnostics Section

    @ViewBuilder
    private func onDeviceAISection(status: OnDeviceAIStatus) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    statusIconBadge(for: status.stateKind)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("Apple On-Device Model")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)

                            Spacer(minLength: 4)

                            statusBadgePill(for: status.stateKind)
                        }

                        Text(status.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                DisclosureGroup(isExpanded: $isDiagnosticExpanded) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(status.detailGuidance)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.green)
                                .padding(.top, 1)
                            Text("Offline fallback ready: Vision barcode scanning, OCR text extraction, and .pkpass import work 100% offline without an on-device model.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(.tertiarySystemFill))
                        )

                        if let lastCheckedAt {
                            HStack {
                                Spacer()
                                Text("Checked \(lastCheckedAt.formatted(date: .omitted, time: .shortened))")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(status.isAvailable ? "Capabilities & Details" : "Why unavailable? See details & tips")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(.secondary)
            }
            .padding(.vertical, 4)

            Button {
                refreshOnDeviceAvailability()
            } label: {
                HStack {
                    Label(
                        refreshedFeedback ? "Check Complete" : "Check Again",
                        systemImage: refreshedFeedback ? "checkmark.circle.fill" : "arrow.clockwise"
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(refreshedFeedback ? .green : .accentColor)

                    Spacer()

                    if status.isAvailable {
                        Text("Prewarm")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Picker("Parsing Strategy", selection: strategyPickerBinding) {
                ForEach(AIParsingStrategy.availableStrategies(allowCloudAI: allowCloudAI)) { strategy in
                    Text(strategy.displayName).tag(strategy)
                }
            }

            Text(effectiveStrategy.subtitle(allowCloudAI: allowCloudAI))
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("Smart Voucher Parsing")
        } footer: {
            if allowCloudAI {
                Text("Status updates automatically with Apple Intelligence availability. You can optionally enable Cloud AI below if on-device AI is unavailable.")
            } else {
                Text("Status updates automatically with Apple Intelligence availability. Barcode detection, .pkpass import, and OCR text extraction always run 100% offline.")
            }
        }
    }

    // MARK: - Cloud BYOK Section

    private var cloudBYOKSection: some View {
        Section {
            Picker("Cloud AI Provider", selection: $config.cloudProvider) {
                ForEach(CloudAIProviderKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }

            if config.cloudProvider == .geminiNative {
                SecureField("Gemini API Key", text: $geminiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Model Name", text: $config.geminiModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Base URL", text: $config.geminiBaseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } else {
                SecureField("OpenAI / Compatible API Key", text: $openAIKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Model Name (e.g. gpt-4.1-mini)", text: $config.openAIModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Base URL", text: $config.openAIBaseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Toggle("Privacy Mode: Send OCR Text Only", isOn: $config.sendOCRTextOnlyToCloud)

            Toggle("Consent to Sending Voucher Content to Selected Cloud AI", isOn: $config.hasConsentedToCloudAIDataSharing)

            Button {
                if hasConfiguredActiveKey && !config.hasConsentedToCloudAIDataSharing {
                    showingCloudConsentAlert = true
                } else {
                    persistConfig()
                }
            } label: {
                HStack(spacing: 6) {
                    Spacer()
                    if savedToast {
                        Image(systemName: "checkmark.circle.fill")
                    }
                    Text(savedToast ? "Saved Securely to Keychain" : "Save AI Configuration")
                        .fontWeight(.semibold)
                    Spacer()
                }
                .foregroundStyle(savedToast ? .green : .accentColor)
            }
        } header: {
            HStack {
                Text("Optional Cloud AI (BYOK)")
                Spacer()
                if hasConfiguredActiveKey && config.hasConsentedToCloudAIDataSharing {
                    Text("Enabled")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.green)
                        .textCase(nil)
                } else if hasConfiguredActiveKey {
                    Text("Consent Needed")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                        .textCase(nil)
                } else {
                    Text("Not Configured")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                }
            }
        } footer: {
            Text("When authorized with your own API key, voucher OCR text (and compressed images if Privacy Mode is off) is sent directly to your selected provider. Your API key is stored only in your device Keychain and never routed through Passline servers. Passline works 100% offline without it.")
        }
    }

    // MARK: - Sync & About Sections

    private var syncAndShareSection: some View {
        Section {
            Button {
                showingPackImporter = true
            } label: {
                Label("Import Companion Travel Pack (.travelpack)", systemImage: "square.and.arrow.down.on.square")
            }

            HStack {
                Label("Private iCloud Sync", systemImage: isICloudSignedIn ? "icloud.fill" : "icloud.slash")
                Spacer()
                Text(isICloudSignedIn ? "Active" : "iCloud Signed Out")
                    .font(.subheadline)
                    .foregroundStyle(isICloudSignedIn ? .green : .secondary)
            }
        } header: {
            Text("Sync & Companion Sharing")
        } footer: {
            Text(
                isICloudSignedIn
                    ? "Your vouchers sync automatically via your private iCloud database. You can also export a .travelpack from any trip or voucher to share with companions."
                    : "Not signed in to iCloud. Vouchers are stored locally for offline use; sign in to your Apple Account to enable private iCloud sync."
            )
        }
    }

    private var aboutSection: some View {
        Section("About Passline") {
            HStack {
                Text("Version")
                Spacer()
                Text(appVersionText)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text("Architecture")
                Spacer()
                Text("Offline-First + CloudKit")
                    .foregroundStyle(.secondary)
            }
            Link(destination: PasslineConstants.privacyPolicyURL) {
                Label("Privacy Policy", systemImage: "hand.raised.fill")
            }
            Link(destination: PasslineConstants.supportURL) {
                Label("Support & Help", systemImage: "questionmark.circle")
            }
        }
    }

    // MARK: - Visual Helpers

    @ViewBuilder
    private func statusIconBadge(for kind: OnDeviceAIStateKind) -> some View {
        let tint = statusTint(for: kind)
        Image(systemName: statusSymbol(for: kind))
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 34, height: 34)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(tint.opacity(0.14))
            )
    }

    @ViewBuilder
    private func statusBadgePill(for kind: OnDeviceAIStateKind) -> some View {
        let tint = statusTint(for: kind)
        Text(statusPillTitle(for: kind))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(tint.opacity(0.14))
            )
    }

    private func statusSymbol(for kind: OnDeviceAIStateKind) -> String {
        switch kind {
        case .availableMultimodal, .availableTextOnly:
            return "apple.intelligence"
        case .simulatorUnsupported:
            return "laptopcomputer.and.iphone"
        case .modelDownloading:
            return "icloud.and.arrow.down"
        case .notEnabled:
            return "sparkles"
        case .deviceUnsupported:
            return "cpu"
        }
    }

    private func statusTint(for kind: OnDeviceAIStateKind) -> Color {
        switch kind {
        case .availableMultimodal, .availableTextOnly:
            return .blue
        case .simulatorUnsupported:
            return .indigo
        case .modelDownloading, .notEnabled:
            return .orange
        case .deviceUnsupported:
            return .secondary
        }
    }

    private func statusPillTitle(for kind: OnDeviceAIStateKind) -> String {
        switch kind {
        case .availableMultimodal:
            return String(localized: "Multimodal Ready")
        case .availableTextOnly:
            return String(localized: "Text Ready")
        case .simulatorUnsupported:
            return String(localized: "Simulator")
        case .modelDownloading:
            return String(localized: "Preparing")
        case .notEnabled:
            return String(localized: "Off")
        case .deviceUnsupported:
            return String(localized: "Unsupported")
        }
    }

    // MARK: - Actions

    private func refreshOnDeviceAvailability() {
        let latest = AppleFoundationModelsParser.prewarmIfAvailable(allowCloudAI: allowCloudAI)
        withAnimation(.snappy(duration: 0.25)) {
            refreshNonce += 1
            lastCheckedAt = Date()
            if !latest.isAvailable {
                isDiagnosticExpanded = true
            }
            refreshedFeedback = true
        }
        Haptics.light()
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) {
                    refreshedFeedback = false
                }
            }
        }
    }

    private func persistConfig() {
        config.save()
        KeychainStore.save(openAIKey, account: AIConfiguration.openAIKeyAccount)
        KeychainStore.save(geminiKey, account: AIConfiguration.geminiKeyAccount)
        Haptics.success()
        withAnimation {
            savedToast = true
        }
        Task {
            try? await Task.sleep(for: .seconds(2))
            await MainActor.run {
                withAnimation { savedToast = false }
            }
        }
    }
}
