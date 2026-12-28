import PasslineCore
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WidgetKit

@objc(ShareViewController)
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()

        let inputItems = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let rootView = ShareExtensionRootView(
            inputItems: inputItems,
            onDismiss: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil)
            }
        )

        let hosting = UIHostingController(rootView: rootView)
        addChild(hosting)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        hosting.didMove(toParent: self)
    }
}

private struct ShareExtensionRootView: View {
    let inputItems: [NSExtensionItem]
    let onDismiss: () -> Void

    @State private var isLoading = true
    @State private var draft = ParsedVoucherDraft()
    @State private var trips: [Trip] = []
    @State private var selectedTripID: UUID?
    @State private var container: ModelContainer?
    @State private var containerErrorMessage: String?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                            .controlSize(.large)
                        Text("Extracting QR codes and voucher details…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Form {
                        if let containerErrorMessage {
                            Section {
                                Label(containerErrorMessage, systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }

                        if let errorMessage {
                            Section {
                                Text(errorMessage)
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }

                        Section("Quick Review") {
                            TextField("Title", text: $draft.title)
                            Picker("Category", selection: $draft.category) {
                                ForEach(VoucherCategory.allCases) { cat in
                                    Label(cat.displayName, systemImage: cat.symbolName).tag(cat)
                                }
                            }
                            Picker("Trip", selection: $selectedTripID) {
                                Text("Save to Unfiled Inbox").tag(UUID?.none)
                                ForEach(trips) { trip in
                                    Text(trip.name).tag(Optional(trip.id))
                                }
                            }
                        }

                        Section("Printed Local Time") {
                            Picker("Time Mode", selection: $draft.timeMode) {
                                ForEach(VoucherTimeMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }
                            if draft.timeMode != .flexiblePass {
                                TextField("Start Date (YYYY-MM-DD)", text: Binding(
                                    get: { draft.startDateString ?? "" },
                                    set: { draft.startDateString = $0.isEmpty ? nil : $0 }
                                ))
                            }
                            if draft.timeMode == .exact || draft.timeMode == .multiDaySpan {
                                TextField("Start Time (HH:mm)", text: Binding(
                                    get: { draft.startTimeString ?? "" },
                                    set: { draft.startTimeString = $0.isEmpty ? nil : $0 }
                                ))
                            }
                        }

                        if !draft.barcodes.isEmpty {
                            Section("Detected \(draft.barcodes.count) Barcodes") {
                                ForEach(draft.barcodes) { bc in
                                    HStack {
                                        Text(bc.label)
                                            .font(.subheadline)
                                        Spacer()
                                        Text(bc.symbology.displayName)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }

                        Section("Confirmation & Notes") {
                            TextField("Confirmation / Booking Number", text: $draft.confirmationCode)
                            TextField("Door PIN", text: $draft.accessPin)
                            TextField("Notes", text: $draft.notes, axis: .vertical)
                                .lineLimit(2...4)
                        }
                    }
                }
            }
            .navigationTitle("Save to Passline")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onDismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveAndFinish()
                    }
                    .fontWeight(.semibold)
                    .disabled(isLoading || container == nil || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .task {
            await loadSharedContent()
        }
    }

    @MainActor
    private func loadSharedContent() async {
        // Initialize shared App Group container (local-only inside extension for fast startup & low RAM)
        do {
            let c = try PasslineModelContainerFactory.makeContainer(enableCloudKit: false)
            container = c
            let fetched = (try? c.mainContext.fetch(FetchDescriptor<Trip>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))) ?? []
            trips = fetched.filter { !$0.isArchived }
            selectedTripID = TimelineEngine.primaryTrip(from: trips)?.id
        } catch {
            containerErrorMessage = String(localized: "Unable to access Passline shared storage. Please open the Passline app once and try again.")
        }

        let providers = inputItems.flatMap { $0.attachments ?? [] }
        guard !providers.isEmpty else {
            isLoading = false
            return
        }

        var imagePayloads: [(Data, String)] = []
        var extractedBundle: ExtractedInputBundle?
        let maxExtensionImages = 6

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier("com.apple.pkpass"),
               let url = await loadURL(from: provider, typeIdentifier: "com.apple.pkpass"),
               let data = readSecurityScopedData(from: url),
               let bundle = try? DocumentExtractor.extractPKPass(data: data, filename: url.lastPathComponent) {
                extractedBundle = bundle
                break
            } else if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier),
                      let url = await loadURL(from: provider, typeIdentifier: UTType.pdf.identifier),
                      let data = readSecurityScopedData(from: url) {
                extractedBundle = await DocumentExtractor.extractPDF(data: data, filename: url.lastPathComponent)
                break
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                guard imagePayloads.count < maxExtensionImages else { continue }
                if let rawData = await loadImageData(from: provider) {
                    let compactData = autoreleasepool { () -> Data in
                        if let cg = DocumentExtractor.decodeCGImage(from: rawData),
                           let jpeg = DocumentExtractor.encodeCompressedJPEG(cg, maxDimension: 1800, quality: 0.82) {
                            return jpeg
                        }
                        return rawData
                    }
                    imagePayloads.append((compactData, "shared_\(imagePayloads.count + 1).jpg"))
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                      let url = await loadURL(from: provider, typeIdentifier: UTType.url.identifier) {
                if url.isFileURL, let bundle = try? await DocumentExtractor.extract(fromFileURL: url) {
                    extractedBundle = bundle
                    break
                } else {
                    extractedBundle = DocumentExtractor.extractPlainText(url.absoluteString, sourceURL: url.absoluteString, filename: "link.txt")
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                      let text = await loadText(from: provider) {
                extractedBundle = DocumentExtractor.extractPlainText(text, filename: "shared_text.txt")
            }
        }

        if extractedBundle == nil && !imagePayloads.isEmpty {
            extractedBundle = await DocumentExtractor.extractImages(imagePayloads)
        }

        if let bundle = extractedBundle {
            // Fast & low-memory extraction in Share Extension: deterministic + local heuristic
            // (Users can also refine with AI inside main app if needed)
            draft = LocalHeuristicParser.parse(bundle: bundle)
        } else {
            errorMessage = String(localized: "No supported attachment detected. You can still enter details manually and save.")
        }

        isLoading = false
    }

    @MainActor
    private func saveAndFinish() {
        guard let container else {
            containerErrorMessage = String(localized: "Unable to save: could not connect to Passline shared storage.")
            return
        }
        let ctx = container.mainContext
        let targetTrip = trips.first { $0.id == selectedTripID }

        let voucher = Voucher(
            trip: targetTrip,
            category: draft.category,
            title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            subtitle: draft.subtitle,
            providerName: draft.providerName,
            timeMode: draft.timeMode,
            startDateString: WallClockDate.parse(draft.startDateString)?.isoString ?? draft.startDateString,
            startTimeString: WallClockTime.parse(draft.startTimeString)?.formatted ?? draft.startTimeString,
            endDateString: WallClockDate.parse(draft.endDateString)?.isoString ?? draft.endDateString,
            endTimeString: WallClockTime.parse(draft.endTimeString)?.formatted ?? draft.endTimeString,
            confirmationCode: draft.confirmationCode,
            accessPin: draft.accessPin,
            seatOrRoomInfo: draft.seatOrRoomInfo,
            locationName: draft.locationName,
            address: draft.address,
            latitude: draft.latitude,
            longitude: draft.longitude,
            sourceURL: draft.sourceURL,
            notes: draft.notes
        )
        ctx.insert(voucher)

        for (idx, bc) in draft.barcodes.enumerated() {
            ctx.insert(VoucherBarcode(
                voucher: voucher,
                sortOrder: idx,
                label: bc.label,
                payload: bc.payload,
                symbology: bc.symbology,
                croppedImageData: bc.croppedImageData
            ))
        }

        for (idx, att) in draft.attachments.enumerated() {
            ctx.insert(VoucherAttachment(
                voucher: voucher,
                sortOrder: idx,
                kind: att.kind,
                originalFilename: att.originalFilename,
                fileData: att.fileData,
                rawText: att.rawText
            ))
        }

        targetTrip?.updatedAt = Date()
        try? ctx.save()

        // Refresh shared widget snapshot
        let allVouchers = (try? ctx.fetch(FetchDescriptor<Voucher>())) ?? []
        let allTrips = (try? ctx.fetch(FetchDescriptor<Trip>())) ?? []
        let primaryTrip = TimelineEngine.primaryTrip(from: allTrips)
        let upcoming = (primaryTrip?.safeVouchers ?? allVouchers)
            .filter { !$0.isUsed && !DestinationClock.isExpired($0) }
            .prefix(5)
            .map { VoucherSnapshot(voucher: $0) }
        PasslineModelContainerFactory.saveWidgetPayload(
            WidgetTimelinePayload(activeTripName: primaryTrip?.name, upcoming: upcoming)
        )
        WidgetCenter.shared.reloadAllTimelines()

        onDismiss()
    }

    // MARK: - NSItemProvider Async Loaders

    private func loadURL(from provider: NSItemProvider, typeIdentifier: String) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func readSecurityScopedData(from url: URL) -> Data? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: url)
    }

    private func loadImageData(from provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    continuation.resume(returning: try? Data(contentsOf: url))
                } else if let image = item as? UIImage {
                    continuation.resume(returning: autoreleasepool { image.jpegData(compressionQuality: 0.85) })
                } else if let data = item as? Data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func loadText(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                if let str = item as? String {
                    continuation.resume(returning: str)
                } else if let data = item as? Data, let str = String(data: data, encoding: .utf8) {
                    continuation.resume(returning: str)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
