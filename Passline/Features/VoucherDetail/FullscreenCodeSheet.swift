import PassKit
import PasslineCore
import PDFKit
import SwiftData
import SwiftUI
import UIKit

/// High-contrast fullscreen code presentation:
/// - Automatically boosts screen brightness to 1.0 and prevents screen sleep
/// - Keeps barcode canvas pure white even in Dark Mode for optical gate scanners
/// - Supports swiping AND 1-tap pill switching between multiple barcodes
/// - 1-tap toggle to view original PDF/Image or hand `.pkpass` to Apple Wallet
struct FullscreenCodeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext

    @Bindable var voucher: Voucher

    @State private var savedBrightness: CGFloat?
    @State private var selectedBarcodeIndex = 0
    @State private var showingOriginalViewer = false
    @State private var pkPassToAdd: PKPass?
    @State private var copiedToast: String?
    @State private var isLiveActivityActive = false
    @State private var liveActivityAlertMessage: String?
    @State private var liveActivityAlertCanOpenSettings = false

    private var barcodes: [VoucherBarcode] {
        voucher.sortedBarcodes
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                // Top Header Bar
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Label(voucher.category.displayName, systemImage: voucher.category.symbolName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(voucher.category.color)

                            Label("Brightness Boosted", systemImage: "sun.max.fill")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(.tertiarySystemFill)))
                        }
                        Text(voucher.title)
                            .font(.title3.weight(.bold))
                            .lineLimit(2)
                        Text(VoucherSnapshot(voucher: voucher).formattedWallClockBadge)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)

                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Close Fullscreen Code")
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)

                // Quick Multi-Barcode Pill Selector (tap OR swipe!)
                if barcodes.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(barcodes.enumerated()), id: \.element.id) { idx, bc in
                                let isSelected = idx == selectedBarcodeIndex
                                Button {
                                    Haptics.light()
                                    withAnimation(.snappy) {
                                        selectedBarcodeIndex = idx
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        if bc.isUsed {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.caption2)
                                                .foregroundStyle(isSelected ? .white : .green)
                                        }
                                        Text(bc.label.isEmpty ? String(localized: "Code \(idx + 1)") : bc.label)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(isSelected ? .white : .primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(
                                        Capsule().fill(
                                            isSelected ? voucher.category.color : Color(.secondarySystemGroupedBackground)
                                        )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }

                // Pure-White High-Contrast Scan Area (forced light surface for scanners!)
                codePresentationArea
                    .padding(.horizontal, 20)

                // Key Fields Strip (Seat / Confirmation / PIN)
                if hasKeyInfoStrip {
                    keyInfoStrip
                        .padding(.horizontal, 20)
                }

                Spacer(minLength: 0)

                // Bottom Gate Action Bar
                bottomActionBar
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)
            }

            if let copiedToast {
                VStack {
                    Spacer()
                    Label(copiedToast, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(.black.opacity(0.86)))
                        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
                        .padding(.bottom, 104)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onAppear {
            boostBrightnessAndKeepAwake()
            isLiveActivityActive = WidgetSyncCoordinator.isPinnedToLiveActivity(voucherID: voucher.id)
        }
        .onDisappear {
            restoreBrightnessAndIdleTimer()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                restoreBrightnessAndIdleTimer()
            } else {
                boostBrightnessAndKeepAwake()
            }
        }
        .sheet(isPresented: $showingOriginalViewer) {
            OriginalAttachmentsViewerSheet(voucher: voucher)
        }
        .sheet(item: Binding(
            get: { pkPassToAdd.map { PKPassWrapper(pass: $0) } },
            set: { if $0 == nil { pkPassToAdd = nil } }
        )) { wrapper in
            AddPassToWalletView(pass: wrapper.pass)
        }
        .alert(
            "Unable to Start Live Activity",
            isPresented: Binding(
                get: { liveActivityAlertMessage != nil },
                set: { if !$0 { liveActivityAlertMessage = nil } }
            )
        ) {
            if liveActivityAlertCanOpenSettings, let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") {
                    UIApplication.shared.open(settingsURL)
                    liveActivityAlertMessage = nil
                }
            }
            Button("OK", role: .cancel) { liveActivityAlertMessage = nil }
        } message: {
            Text(liveActivityAlertMessage ?? "")
        }
    }

    private var hasKeyInfoStrip: Bool {
        if barcodes.isEmpty {
            return !voucher.seatOrRoomInfo.isEmpty
        }
        return !voucher.confirmationCode.isEmpty || !voucher.accessPin.isEmpty || !voucher.seatOrRoomInfo.isEmpty
    }

    // MARK: - Barcode / Confirmation Canvas

    @ViewBuilder
    private var codePresentationArea: some View {
        if !barcodes.isEmpty {
            VStack(spacing: 8) {
                TabView(selection: $selectedBarcodeIndex) {
                    ForEach(Array(barcodes.enumerated()), id: \.element.id) { index, bc in
                        barcodeCard(bc, index: index, total: barcodes.count)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: 356)

                if barcodes.count > 1 {
                    Text("Swipe or tap tabs above · \(selectedBarcodeIndex + 1) / \(barcodes.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            // No barcode: large high-contrast confirmation code / PIN card for hotel reception
            VStack(spacing: 18) {
                Image(systemName: voucher.category.symbolName)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(voucher.category.color)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(voucher.category.color.opacity(0.12)))

                if !voucher.confirmationCode.isEmpty {
                    Button {
                        copyText(voucher.confirmationCode, label: String(localized: "Confirmation Number"))
                    } label: {
                        VStack(spacing: 6) {
                            Text("Confirmation Number · Tap to Copy")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.gray)
                            Text(voucher.confirmationCode)
                                .font(.system(size: 32, weight: .bold, design: .monospaced))
                                .foregroundStyle(.black)
                                .multilineTextAlignment(.center)
                                .minimumScaleFactor(0.7)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.black.opacity(0.035))
                        )
                    }
                    .buttonStyle(.plain)
                }

                if !voucher.accessPin.isEmpty {
                    Button {
                        copyText(voucher.accessPin, label: String(localized: "Door PIN"))
                    } label: {
                        VStack(spacing: 6) {
                            Text("Door PIN / Check-in Code · Tap to Copy")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.gray)
                            Text(voucher.accessPin)
                                .font(.system(size: 32, weight: .bold, design: .monospaced))
                                .foregroundStyle(.black)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(voucher.category.color.opacity(0.08))
                        )
                    }
                    .buttonStyle(.plain)
                }

                if voucher.confirmationCode.isEmpty && voucher.accessPin.isEmpty {
                    Text("This voucher has no barcode. Tap \"Originals\" below to show the full PDF or email.")
                        .font(.subheadline)
                        .foregroundStyle(.gray)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 300)
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
            )
            .environment(\.colorScheme, .light)
        }
    }

    private func barcodeCard(_ bc: VoucherBarcode, index: Int, total: Int) -> some View {
        let rendered = BarcodeRenderer.renderCGImage(
            payload: bc.payload,
            symbology: bc.symbology,
            fallbackImageData: bc.croppedImageData
        )

        return VStack(spacing: 12) {
            HStack {
                Text(bc.label.isEmpty ? (total > 1 ? String(localized: "Code \(index + 1)") : String(localized: "Scan to Redeem")) : bc.label)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.black)

                Spacer()

                Button {
                    bc.isUsed.toggle()
                    try? modelContext.save()
                    Haptics.light()
                } label: {
                    Label(bc.isUsed ? "Scanned" : "Mark Scanned", systemImage: bc.isUsed ? "checkmark.circle.fill" : "circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(bc.isUsed ? Color.green : Color.gray)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(bc.isUsed ? Color.green.opacity(0.12) : Color.black.opacity(0.05))
                        )
                }
                .buttonStyle(.plain)
            }

            // Subtle ticket-stub perforation divider
            Rectangle()
                .fill(Color.clear)
                .frame(height: 1)
                .overlay(
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 0.5))
                        path.addLine(to: CGPoint(x: 500, y: 0.5))
                    }
                    .stroke(Color.black.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                )
                .clipped()

            Spacer(minLength: 4)

            if let rendered {
                Image(decorative: rendered, scale: 1.0)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 236, maxHeight: bc.symbology.isRectangular ? 128 : 220)
                    .padding(10)
                    .background(Color.white)
                    .opacity(bc.isUsed ? 0.3 : 1.0)
                    .overlay {
                        if bc.isUsed {
                            Text("Redeemed")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(.green))
                        }
                    }
            } else {
                Text(bc.payload)
                    .font(.title3.monospaced().bold())
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.center)
            }

            Spacer(minLength: 4)

            if !bc.payload.isEmpty {
                Text(bc.payload)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.gray)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white)
                .shadow(color: .black.opacity(0.08), radius: 14, y: 4)
        )
        .environment(\.colorScheme, .light)
        .padding(.vertical, 4)
    }

    // MARK: - Key Info Strip

    private var keyInfoStrip: some View {
        HStack(spacing: 10) {
            if !barcodes.isEmpty && !voucher.confirmationCode.isEmpty {
                Button {
                    copyText(voucher.confirmationCode, label: String(localized: "Confirmation Number"))
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Confirmation", systemImage: "doc.on.doc")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(voucher.confirmationCode)
                            .font(.subheadline.monospaced().weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .passlineCard(cornerRadius: 14)
                }
                .buttonStyle(.plain)
            }

            if !barcodes.isEmpty && !voucher.accessPin.isEmpty {
                Button {
                    copyText(voucher.accessPin, label: String(localized: "Door PIN"))
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Door PIN", systemImage: "key.fill")
                            .font(.caption2)
                            .foregroundStyle(voucher.category.color)
                        Text(voucher.accessPin)
                            .font(.subheadline.monospaced().weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .passlineCard(cornerRadius: 14)
                }
                .buttonStyle(.plain)
            }

            if !voucher.seatOrRoomInfo.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Seat / Room")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(voucher.seatOrRoomInfo)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .passlineCard(cornerRadius: 14)
            }
        }
    }

    // MARK: - Bottom Action Bar

    private var bottomActionBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                if !voucher.sortedAttachments.isEmpty {
                    Button {
                        showingOriginalViewer = true
                    } label: {
                        Label("Originals (\(voucher.sortedAttachments.count))", systemImage: "doc.text.magnifyingglass")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                Button {
                    Haptics.success()
                    voucher.isUsed.toggle()
                    voucher.usedAt = voucher.isUsed ? Date() : nil
                    try? modelContext.save()
                    if voucher.isUsed {
                        WidgetSyncCoordinator.endLiveActivity(for: voucher.id)
                        isLiveActivityActive = false
                    }
                } label: {
                    Label(
                        voucher.isUsed ? "Mark Unused" : "Mark Used",
                        systemImage: voucher.isUsed ? "arrow.uturn.backward" : "checkmark.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(voucher.isUsed ? .gray : voucher.category.color)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Button {
                        if isLiveActivityActive {
                            WidgetSyncCoordinator.endLiveActivity(for: voucher.id)
                            isLiveActivityActive = false
                            showToast(String(localized: "Unpinned from Live Activity"))
                        } else {
                            switch WidgetSyncCoordinator.requestLiveActivity(for: voucher) {
                            case .started:
                                isLiveActivityActive = true
                                showToast(String(localized: "Pinned to Dynamic Island & Lock Screen"))
                            case .disabledInSettings:
                                isLiveActivityActive = false
                                liveActivityAlertCanOpenSettings = true
                                liveActivityAlertMessage = String(localized: "Enable Live Activities in Settings → Passline → Live Activities to pin vouchers to Dynamic Island and Lock Screen.")
                            case .failed(let reason):
                                isLiveActivityActive = false
                                liveActivityAlertCanOpenSettings = false
                                liveActivityAlertMessage = String(localized: "Could not pin to Live Activity: \(reason)")
                            }
                        }
                    } label: {
                        Label(
                            isLiveActivityActive ? "Unpin" : "Pin to Live Activity",
                            systemImage: isLiveActivityActive ? "pin.slash.fill" : "pin.fill"
                        )
                        .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .clipShape(Capsule())

                    if let pk = voucher.pkpassAttachment, let data = pk.fileData, let pass = try? PKPass(data: data) {
                        Button {
                            pkPassToAdd = pass
                        } label: {
                            Label("Add to Apple Wallet", systemImage: "wallet.pass.fill")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .clipShape(Capsule())
                    }

                    if !voucher.address.isEmpty || !voucher.locationName.isEmpty {
                        Button {
                            MapsNavigator.openAppleMaps(
                                name: voucher.locationName,
                                address: voucher.address,
                                latitude: voucher.latitude,
                                longitude: voucher.longitude
                            )
                        } label: {
                            Label("Directions", systemImage: "map.fill")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .clipShape(Capsule())
                    }
                }
            }
        }
    }

    // MARK: - Brightness & Clipboard Helpers

    private func currentWindowScreen() -> UIScreen? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .screen
    }

    private func boostBrightnessAndKeepAwake() {
        if savedBrightness == nil, let screen = currentWindowScreen() {
            savedBrightness = screen.brightness
            screen.brightness = 1.0
        }
        UIApplication.shared.isIdleTimerDisabled = true
    }

    private func restoreBrightnessAndIdleTimer() {
        if let saved = savedBrightness, let screen = currentWindowScreen() {
            screen.brightness = saved
            savedBrightness = nil
        }
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func copyText(_ text: String, label: String) {
        UIPasteboard.general.string = text
        Haptics.success()
        showToast(String(localized: "Copied \(label)"))
    }

    private func showToast(_ text: String) {
        withAnimation(.snappy) { copiedToast = text }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) { copiedToast = nil }
            }
        }
    }
}

// MARK: - Original PDF / Image / Raw Text Viewer

struct OriginalAttachmentsViewerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let voucher: Voucher
    @State private var selectedIndex = 0

    private var attachments: [VoucherAttachment] {
        voucher.sortedAttachments
    }

    var body: some View {
        NavigationStack {
            Group {
                if attachments.isEmpty {
                    ContentUnavailableView("No Original Attachments", systemImage: "doc")
                } else {
                    VStack(spacing: 0) {
                        if attachments.count > 1 {
                            Picker("Select Attachment", selection: $selectedIndex) {
                                ForEach(Array(attachments.enumerated()), id: \.element.id) { idx, att in
                                    Text(att.originalFilename.isEmpty ? String(localized: "Attachment \(idx + 1)") : att.originalFilename)
                                        .tag(idx)
                                }
                            }
                            .pickerStyle(.segmented)
                            .padding()
                        }

                        let current = attachments[min(selectedIndex, attachments.count - 1)]
                        attachmentPreview(current)
                    }
                }
            }
            .navigationTitle("Original Voucher")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func attachmentPreview(_ att: VoucherAttachment) -> some View {
        switch att.kind {
        case .pdf:
            if let data = att.fileData {
                PDFKitViewer(data: data)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                ContentUnavailableView("PDF Data Unavailable", systemImage: "doc.richtext")
            }
        case .image:
            if let data = att.fileData, let uiImage = UIImage(data: data) {
                ZoomableImageView(image: uiImage)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                ContentUnavailableView("Image Data Unavailable", systemImage: "photo")
            }
        case .pkpass, .rawText:
            ScrollView {
                Text(att.rawText.isEmpty ? String(localized: "(No text content)") : att.rawText)
                    .font(.body.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding()
            }
        }
    }
}

private struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 5.0
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delegate = context.coordinator
        scrollView.backgroundColor = .systemBackground

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(imageView)

        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
            imageView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor)
        ])

        context.coordinator.imageView = imageView
        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {}

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
    }
}

struct PDFKitViewer: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = PDFDocument(data: data)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}
}

private struct PKPassWrapper: Identifiable {
    let id = UUID()
    let pass: PKPass
}

private struct AddPassToWalletView: UIViewControllerRepresentable {
    let pass: PKPass

    func makeUIViewController(context: Context) -> UIViewController {
        if let vc = PKAddPassesViewController(pass: pass) {
            return vc
        }
        return UIViewController()
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}
