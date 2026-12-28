import PasslineCore
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

struct ImportFlowSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let defaultTrip: Trip?
    let allTrips: [Trip]
    var onSaved: (Voucher) -> Void

    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showingFileImporter = false
    @State private var showingTextPasteSheet = false
    @State private var showingCameraScanner = false
    @State private var pastedText = ""

    @State private var isProcessing = false
    @State private var processingHint = String(localized: "Extracting QR codes and voucher details…")
    @State private var errorMessage: String?

    @State private var confirmPayload: ConfirmPayload?

    private struct ConfirmPayload: Identifiable {
        let id = UUID()
        let draft: ParsedVoucherDraft
        let bundle: ExtractedInputBundle?
    }

    var body: some View {
        NavigationStack {
            List {
                if let trip = defaultTrip, !trip.isArchived {
                    Section {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(Color(hex: trip.accentHex))
                                .frame(width: 8, height: 8)
                            Text("Saving to \"\(trip.name)\"")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("Editable next")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section {
                    PhotosPicker(
                        selection: $selectedPhotoItems,
                        maxSelectionCount: 6,
                        matching: .images
                    ) {
                        ImportRowView(
                            icon: "photo.on.rectangle.angled",
                            color: Color(hex: "#0EA5E9"),
                            title: "Photos & Screenshots",
                            subtitle: "Multi-select supported—extracts barcodes and ticket details automatically"
                        )
                    }

                    Button {
                        showingFileImporter = true
                    } label: {
                        ImportRowView(
                            icon: "doc.fill",
                            color: Color(hex: "#F59E0B"),
                            title: "PDF / .pkpass / Travel Pack",
                            subtitle: "Multi-page PDF barcode detection & native Apple Wallet import"
                        )
                    }

                    Button {
                        pastedText = ""
                        showingTextPasteSheet = true
                    } label: {
                        ImportRowView(
                            icon: "doc.on.clipboard.fill",
                            color: Color(hex: "#6366F1"),
                            title: "Confirmation Email / Text / Link",
                            subtitle: "Extracts dates, confirmation numbers, and door PINs from plain text"
                        )
                    }

                    if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                        Button {
                            showingCameraScanner = true
                        } label: {
                            ImportRowView(
                                icon: "qrcode.viewfinder",
                                color: Color(hex: "#10B981"),
                                title: "Scan with Camera",
                                subtitle: "Scan QR codes or barcodes directly from paper tickets or screens"
                            )
                        }
                    }
                } header: {
                    Text("Smart Import")
                } footer: {
                    Text("Tip: In Mail, Safari, or Messages, tap Share → Save to Passline without switching apps.")
                }

                Section("Manual") {
                    Button {
                        confirmPayload = ConfirmPayload(
                            draft: ParsedVoucherDraft(parseSource: .manual),
                            bundle: nil
                        )
                    } label: {
                        ImportRowView(
                            icon: "square.and.pencil",
                            color: Color(hex: "#64748B"),
                            title: "Blank Voucher",
                            subtitle: "Enter title, dates, and confirmation number manually"
                        )
                    }
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Import Voucher")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .overlay {
                if isProcessing {
                    ZStack {
                        Color.black.opacity(0.24).ignoresSafeArea()
                        VStack(spacing: 14) {
                            ProgressView()
                                .controlSize(.large)
                            Text(processingHint)
                                .font(.subheadline.weight(.medium))
                                .multilineTextAlignment(.center)
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
                    }
                    .transition(.opacity)
                }
            }
            .onChange(of: selectedPhotoItems) { _, items in
                guard !items.isEmpty else { return }
                processSelectedPhotos(items)
            }
            .fileImporter(
                isPresented: $showingFileImporter,
                allowedContentTypes: [
                    .pdf,
                    .image,
                    UTType(filenameExtension: "pkpass") ?? .data,
                    UTType(exportedAs: PasslineConstants.travelPackUTType),
                    .plainText
                ]
            ) { result in
                switch result {
                case .success(let url):
                    processFileURL(url)
                case .failure(let error):
                    let reason = error.localizedDescription
                    errorMessage = String(localized: "Could not select file: \(reason)")
                }
            }
            .sheet(isPresented: $showingTextPasteSheet) {
                NavigationStack {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Paste hotel confirmation email, SMS, or booking link")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            PasteButton(payloadType: String.self) { strings in
                                if let first = strings.first {
                                    pastedText = first
                                    Haptics.light()
                                }
                            }
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                        }

                        ZStack(alignment: .topLeading) {
                            TextEditor(text: $pastedText)
                                .font(.body)
                                .scrollContentBackground(.hidden)
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Color(.secondarySystemGroupedBackground))
                                )
                                .frame(minHeight: 240)

                            if pastedText.isEmpty {
                                Text("e.g. hotel confirmation email, rail booking receipt, or self check-in guide…")
                                    .font(.body)
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 15)
                                    .padding(.vertical, 18)
                                    .allowsHitTesting(false)
                            }
                        }

                        Spacer()
                    }
                    .padding()
                    .background(Color(.systemGroupedBackground))
                    .navigationTitle("Paste Text Voucher")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showingTextPasteSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Extract") {
                                showingTextPasteSheet = false
                                processPlainText(pastedText)
                            }
                            .disabled(pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .fontWeight(.semibold)
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingCameraScanner) {
                BarcodeCameraScannerView { payload, symbology in
                    showingCameraScanner = false
                    let draft = ParsedVoucherDraft(
                        title: String(localized: "Scanned Voucher"),
                        barcodes: [DraftBarcode(label: String(localized: "Primary QR Code"), payload: payload, symbology: symbology)],
                        parseSource: .manual
                    )
                    confirmPayload = ConfirmPayload(draft: draft, bundle: nil)
                }
            }
            .sheet(item: $confirmPayload) { payload in
                VoucherConfirmSheet(
                    initialDraft: payload.draft,
                    extractedBundle: payload.bundle,
                    defaultTrip: defaultTrip,
                    allTrips: allTrips,
                    onSaved: { saved in
                        onSaved(saved)
                        dismiss()
                    }
                )
            }
        }
    }

    // MARK: - Pipeline Runners

    private func processSelectedPhotos(_ items: [PhotosPickerItem]) {
        isProcessing = true
        processingHint = String(localized: "Detecting barcodes and recognizing text…")
        errorMessage = nil
        Task {
            var loaded: [(Data, String)] = []
            for (idx, item) in items.enumerated() {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    loaded.append((data, "screenshot_\(idx + 1).jpg"))
                }
            }
            guard !loaded.isEmpty else {
                await MainActor.run {
                    isProcessing = false
                    selectedPhotoItems = []
                    errorMessage = String(localized: "Could not read selected images.")
                }
                return
            }
            let bundle = await DocumentExtractor.extractImages(loaded)
            await MainActor.run {
                processingHint = String(localized: "Extracting structured voucher details…")
            }
            let draft = await VoucherParsingOrchestrator.parse(bundle: bundle)
            await MainActor.run {
                isProcessing = false
                selectedPhotoItems = []
                confirmPayload = ConfirmPayload(draft: draft, bundle: bundle)
            }
        }
    }

    private func processFileURL(_ url: URL) {
        if url.pathExtension.lowercased() == PasslineConstants.travelPackExtension {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                _ = try TravelPackCodec.importPack(from: data, into: modelContext)
                Haptics.success()
                dismiss()
            } catch {
                let reason = error.localizedDescription
                errorMessage = String(localized: "Failed to import .travelpack: \(reason)")
            }
            return
        }

        isProcessing = true
        processingHint = String(localized: "Reading file and detecting barcodes…")
        errorMessage = nil
        Task {
            do {
                let bundle = try await DocumentExtractor.extract(fromFileURL: url)
                await MainActor.run {
                    processingHint = String(localized: "Extracting structured voucher details…")
                }
                let draft = await VoucherParsingOrchestrator.parse(bundle: bundle)
                await MainActor.run {
                    isProcessing = false
                    confirmPayload = ConfirmPayload(draft: draft, bundle: bundle)
                }
            } catch {
                let reason = error.localizedDescription
                await MainActor.run {
                    isProcessing = false
                    errorMessage = String(localized: "Could not read file: \(reason)")
                }
            }
        }
    }

    private func processPlainText(_ text: String) {
        isProcessing = true
        processingHint = String(localized: "Extracting dates, confirmation codes, and address…")
        errorMessage = nil
        Task {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let isURL = trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://")
            let bundle = DocumentExtractor.extractPlainText(trimmed, sourceURL: isURL ? trimmed : "")
            let draft = await VoucherParsingOrchestrator.parse(bundle: bundle)
            await MainActor.run {
                isProcessing = false
                confirmPayload = ConfirmPayload(draft: draft, bundle: bundle)
            }
        }
    }
}

// MARK: - Standalone Import Row View

private struct ImportRowView: View {
    let icon: String
    let color: Color
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title3.weight(.medium))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(color.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 3)
    }
}

// MARK: - VisionKit Camera Barcode Scanner

struct BarcodeCameraScannerView: UIViewControllerRepresentable {
    var onDetected: (String, BarcodeSymbology) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onDetected: onDetected) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr, .aztec, .pdf417, .code128, .ean13, .dataMatrix])],
            qualityLevel: .accurate,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onDetected: (String, BarcodeSymbology) -> Void
        private var didFire = false

        init(onDetected: @escaping (String, BarcodeSymbology) -> Void) {
            self.onDetected = onDetected
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !didFire else { return }
            for item in addedItems {
                if case .barcode(let bc) = item, let payload = bc.payloadStringValue, !payload.isEmpty {
                    didFire = true
                    dataScanner.stopScanning()
                    let sym: BarcodeSymbology
                    switch bc.observation.symbology {
                    case .qr: sym = .qr
                    case .aztec: sym = .aztec
                    case .pdf417: sym = .pdf417
                    case .code128: sym = .code128
                    case .ean13: sym = .ean13
                    case .dataMatrix: sym = .dataMatrix
                    default: sym = .qr
                    }
                    onDetected(payload, sym)
                    break
                }
            }
        }
    }
}
