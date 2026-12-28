import PasslineCore
import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @Query(sort: \Trip.updatedAt, order: .reverse) private var trips: [Trip]
    @Query(sort: \Voucher.createdAt, order: .reverse) private var allVouchers: [Voucher]

    var storageRecoveryNotice: String? = nil

    @State private var selectedTab: RootTab = .timeline
    @State private var activeTripID: UUID?
    @State private var showingImportHub = false
    @State private var presentingFullscreenVoucher: Voucher?
    @State private var pendingDraftToConfirm: (draft: ParsedVoucherDraft, bundle: ExtractedInputBundle)?
    @State private var bannerMessage: String?
    @State private var activeStorageAlertMessage: String?

    enum RootTab: Hashable {
        case timeline
        case trips
        case settings
    }

    private var activeTrip: Trip? {
        if let activeTripID, let found = trips.first(where: { $0.id == activeTripID }) {
            return found
        }
        return TimelineEngine.primaryTrip(from: trips)
    }

    private var unfiledVouchers: [Voucher] {
        allVouchers.filter { $0.trip == nil }
    }

    private var inboxCount: Int {
        unfiledVouchers.count
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Timeline", systemImage: "calendar.day.timeline.left", value: RootTab.timeline) {
                TripTimelineView(
                    activeTrip: activeTrip,
                    allTrips: trips,
                    unfiledVouchers: unfiledVouchers,
                    onSelectTrip: { trip in
                        activeTripID = trip.id
                    },
                    onTapImport: {
                        showingImportHub = true
                    },
                    onPresentFullscreenCode: { voucher in
                        presentingFullscreenVoucher = voucher
                    },
                    onDroppedFileURL: { url in
                        handleIncomingURL(url)
                    }
                )
            }

            Tab("Trips", systemImage: "suitcase.fill", value: RootTab.trips) {
                InboxAndTripsView(
                    trips: trips,
                    allVouchers: allVouchers,
                    onOpenTrip: { trip in
                        activeTripID = trip.id
                        selectedTab = .timeline
                    },
                    onTapImport: {
                        showingImportHub = true
                    },
                    onPresentFullscreenCode: { voucher in
                        presentingFullscreenVoucher = voucher
                    }
                )
            }
            .badge(inboxCount > 0 ? inboxCount : 0)

            Tab("Settings", systemImage: "gearshape", value: RootTab.settings) {
                SettingsView(
                    trips: trips,
                    onImportedTravelPack: { message in
                        showBanner(message)
                        syncSystemSurfaces()
                    }
                )
            }
        }
        .sheet(isPresented: $showingImportHub) {
            ImportFlowSheet(
                defaultTrip: activeTrip,
                allTrips: trips,
                onSaved: { savedVoucher in
                    if let trip = savedVoucher.trip {
                        activeTripID = trip.id
                    }
                    syncSystemSurfaces()
                }
            )
        }
        .sheet(item: Binding(
            get: { pendingDraftToConfirm.map { ConfirmItem(draft: $0.draft, bundle: $0.bundle) } },
            set: { if $0 == nil { pendingDraftToConfirm = nil } }
        )) { item in
            VoucherConfirmSheet(
                initialDraft: item.draft,
                extractedBundle: item.bundle,
                defaultTrip: activeTrip,
                allTrips: trips,
                onSaved: { saved in
                    if let trip = saved.trip {
                        activeTripID = trip.id
                    }
                    pendingDraftToConfirm = nil
                    syncSystemSurfaces()
                }
            )
        }
        .fullScreenCover(item: $presentingFullscreenVoucher) { voucher in
            FullscreenCodeSheet(voucher: voucher)
        }
        .overlay(alignment: .top) {
            if let bannerMessage {
                Label(bannerMessage, systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(.black.opacity(0.86)))
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onOpenURL { url in
            handleIncomingURL(url)
        }
        .onAppear {
            syncSystemSurfaces()
            if let notice = storageRecoveryNotice, activeStorageAlertMessage == nil {
                activeStorageAlertMessage = notice
            }
        }
        .alert(
            "Storage Notice",
            isPresented: Binding(
                get: { activeStorageAlertMessage != nil },
                set: { if !$0 { activeStorageAlertMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                activeStorageAlertMessage = nil
            }
        } message: {
            Text(activeStorageAlertMessage ?? "")
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                syncSystemSurfaces()
                Task {
                    await StorefrontComplianceMonitor.shared.refreshNow()
                }
            }
        }
        .onChange(of: allVouchers.count) { _, _ in
            syncSystemSurfaces()
        }
    }

    private struct ConfirmItem: Identifiable {
        let id = UUID()
        let draft: ParsedVoucherDraft
        let bundle: ExtractedInputBundle
    }

    private func syncSystemSurfaces() {
        WidgetSyncCoordinator.syncWidgets(trips: trips, allVouchers: allVouchers)
        WidgetSyncCoordinator.autoPinImminentVoucherIfNeeded(from: allVouchers)
    }

    private func showBanner(_ text: String) {
        withAnimation(.spring(duration: 0.3)) {
            bannerMessage = text
        }
        Task {
            try? await Task.sleep(for: .seconds(2.8))
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.25)) {
                    bannerMessage = nil
                }
            }
        }
    }

    private func handleIncomingURL(_ url: URL) {
        // 1. Deep Link from Widget / Live Activity: passline://voucher/<uuid>?present=code
        if url.scheme == PasslineConstants.urlScheme {
            if url.host == "voucher",
               let idString = url.pathComponents.dropFirst().first,
               let uuid = UUID(uuidString: idString),
               let voucher = allVouchers.first(where: { $0.id == uuid }) {
                if let trip = voucher.trip {
                    activeTripID = trip.id
                }
                selectedTab = .timeline
                presentingFullscreenVoucher = voucher
            }
            return
        }

        // 2. `.travelpack` companion share file
        if url.pathExtension.lowercased() == PasslineConstants.travelPackExtension {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let summary = try TravelPackCodec.importPack(from: data, into: modelContext)
                let title = summary.tripName ?? String(localized: "Travel Pack")
                let added = summary.importedCount
                let updated = summary.updatedCount
                showBanner(String(localized: "Imported \"\(title)\": \(added) added, \(updated) updated"))
                syncSystemSurfaces()
            } catch {
                let reason = error.localizedDescription
                showBanner(String(localized: "Failed to import Travel Pack: \(reason)"))
            }
            return
        }

        // 3. PDF / .pkpass / Image opened via "Open in Passline" or Drag & Drop
        Task {
            do {
                let bundle = try await DocumentExtractor.extract(fromFileURL: url)
                let draft = await VoucherParsingOrchestrator.parse(bundle: bundle)
                await MainActor.run {
                    pendingDraftToConfirm = (draft, bundle)
                }
            } catch {
                let reason = error.localizedDescription
                await MainActor.run {
                    showBanner(String(localized: "Could not read file: \(reason)"))
                }
            }
        }
    }
}
