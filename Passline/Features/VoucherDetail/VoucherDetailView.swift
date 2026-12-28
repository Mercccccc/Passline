import PassKit
import PasslineCore
import SwiftData
import SwiftUI

struct VoucherDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Bindable var voucher: Voucher
    let allTrips: [Trip]
    var onPresentFullscreenCode: () -> Void

    private let compliance = StorefrontComplianceMonitor.shared

    @State private var showingOriginalViewer = false
    @State private var showingEditSheet = false
    @State private var exportItem: ExportItem?
    @State private var copiedMessage: String?
    @State private var recentlyCopiedKey: String?
    @State private var isLiveActivityPinned = false
    @State private var pkPassToAdd: PKPass?
    @State private var liveActivityAlertMessage: String?
    @State private var liveActivityAlertCanOpenSettings = false
    @State private var exportErrorMessage: String?

    private struct ExportItem: Identifiable {
        let id = UUID()
        let url: URL
    }

    private struct PKPassItem: Identifiable {
        let id = UUID()
        let pass: PKPass
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Hero Header Card + Big Show Code CTA
                headerCard

                // Copyable Confirmation & PIN
                if !voucher.confirmationCode.isEmpty || !voucher.accessPin.isEmpty {
                    VStack(spacing: 10) {
                        if !voucher.confirmationCode.isEmpty {
                            copyableRow(key: "confirmation", title: String(localized: "Confirmation / Booking No."), value: voucher.confirmationCode)
                        }
                        if !voucher.accessPin.isEmpty {
                            copyableRow(key: "pin", title: String(localized: "Door PIN / Check-in Code"), value: voucher.accessPin)
                        }
                    }
                }

                // Structured Time & Trip Info
                VStack(alignment: .leading, spacing: 12) {
                    infoRow(icon: "clock.fill", label: "Local Time", value: formattedFullTime)
                    if let trip = voucher.trip {
                        let tzAbbr = voucher.effectiveTimeZone.abbreviation() ?? voucher.effectiveTimeZoneIdentifier
                        infoRow(icon: "suitcase.fill", label: "Trip", value: "\(trip.name) · \(tzAbbr)")
                    } else {
                        infoRow(icon: "tray.fill", label: "Trip", value: String(localized: "Unfiled Inbox"))
                    }
                    if !voucher.providerName.isEmpty {
                        infoRow(icon: "building.2.fill", label: "Issuer", value: voucher.providerName)
                    }
                    if !voucher.seatOrRoomInfo.isEmpty {
                        infoRow(icon: "chair.lounge.fill", label: "Seat / Room", value: voucher.seatOrRoomInfo)
                    }
                }
                .padding(16)
                .passlineCard(cornerRadius: 18)

                // Location & Maps Navigation
                if !voucher.locationName.isEmpty || !voucher.address.isEmpty {
                    locationCard
                }

                // Notes & URL
                if !voucher.notes.isEmpty || !voucher.sourceURL.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        if !voucher.notes.isEmpty {
                            Text("Entry Instructions / Notes")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(voucher.notes)
                                .font(.subheadline)
                                .textSelection(.enabled)
                        }
                        if let url = URL(string: voucher.sourceURL), !voucher.sourceURL.isEmpty {
                            Link(destination: url) {
                                Label("Open Booking Page", systemImage: "safari")
                                    .font(.subheadline.weight(.medium))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .passlineCard(cornerRadius: 18)
                }

                // Unified Grouped Quick Actions Card
                groupedActionsCard
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Voucher Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showingEditSheet = true
                    } label: {
                        Label("Edit Details", systemImage: "pencil")
                    }
                    Button {
                        exportSingleVoucher()
                    } label: {
                        Label("Share with Companions (.travelpack)", systemImage: "square.and.arrow.up")
                    }
                    Divider()
                    Button(role: .destructive) {
                        WidgetSyncCoordinator.endLiveActivity(for: voucher.id)
                        modelContext.delete(voucher)
                        try? modelContext.save()
                        dismiss()
                    } label: {
                        Label("Delete Voucher", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let copiedMessage {
                Label(copiedMessage, systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(.black.opacity(0.86)))
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onAppear {
            isLiveActivityPinned = WidgetSyncCoordinator.isPinnedToLiveActivity(voucherID: voucher.id)
        }
        .sheet(isPresented: $showingOriginalViewer) {
            OriginalAttachmentsViewerSheet(voucher: voucher)
        }
        .sheet(isPresented: $showingEditSheet) {
            VoucherQuickEditSheet(voucher: voucher, allTrips: allTrips)
        }
        .sheet(item: $exportItem) { item in
            ActivityShareView(items: [item.url])
        }
        .sheet(item: Binding(
            get: { pkPassToAdd.map { PKPassItem(pass: $0) } },
            set: { if $0 == nil { pkPassToAdd = nil } }
        )) { item in
            DetailAddPassToWalletView(pass: item.pass)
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
        .alert(
            "Export Failed",
            isPresented: Binding(
                get: { exportErrorMessage != nil },
                set: { if !$0 { exportErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { exportErrorMessage = nil }
        } message: {
            Text(exportErrorMessage ?? "")
        }
    }

    // MARK: - Header Card

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(voucher.category.displayName, systemImage: voucher.category.symbolName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(voucher.category.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(voucher.category.color.opacity(0.14)))

                Spacer()

                Text(DestinationClock.relativeCountdownText(for: voucher))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(voucher.isUsed ? .secondary : voucher.category.color)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(
                            voucher.isUsed ? Color(.tertiarySystemFill) : voucher.category.color.opacity(0.12)
                        )
                    )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(voucher.title)
                    .font(.title2.bold())
                if !voucher.subtitle.isEmpty {
                    Text(voucher.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            // Mini preview of attached barcode labels
            if !voucher.sortedBarcodes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(voucher.sortedBarcodes.enumerated()), id: \.element.id) { idx, bc in
                            HStack(spacing: 4) {
                                Image(systemName: bc.isUsed ? "checkmark.circle.fill" : "qrcode")
                                    .font(.caption2)
                                    .foregroundStyle(bc.isUsed ? .green : voucher.category.color)
                                Text(bc.label.isEmpty ? String(localized: "Code \(idx + 1)") : bc.label)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(bc.isUsed ? .secondary : .primary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color(.tertiarySystemFill)))
                        }
                    }
                }
            }

            Button {
                Haptics.medium()
                onPresentFullscreenCode()
            } label: {
                Label(
                    voucher.sortedBarcodes.isEmpty
                        ? String(localized: "Show Confirmation Code Fullscreen")
                        : String(localized: "Show Fullscreen QR (\(voucher.sortedBarcodes.count))"),
                    systemImage: voucher.sortedBarcodes.isEmpty ? "number.square.fill" : "qrcode"
                )
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
            }
            .buttonStyle(.borderedProminent)
            .tint(voucher.category.color)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(18)
        .passlineCard(cornerRadius: 22, tint: voucher.category.color, elevated: true)
    }

    // MARK: - Location Card

    private var locationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(voucher.category.color)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    if !voucher.locationName.isEmpty {
                        Text(voucher.locationName)
                            .font(.subheadline.weight(.semibold))
                    }
                    if !voucher.address.isEmpty {
                        Text(voucher.address)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 4)

                if !voucher.address.isEmpty {
                    Button {
                        copyValue(voucher.address, key: "address", label: String(localized: "Address"))
                    } label: {
                        Image(systemName: recentlyCopiedKey == "address" ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(recentlyCopiedKey == "address" ? .green : .secondary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color(.tertiarySystemFill)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Copy Address")
                }
            }

            HStack(spacing: 10) {
                ForEach(MapsNavigator.availableProviders(isChinaMainland: compliance.isChinaMainland), id: \.self) { provider in
                    switch provider {
                    case .appleMaps:
                        Button {
                            MapsNavigator.openAppleMaps(
                                name: voucher.locationName,
                                address: voucher.address,
                                latitude: voucher.latitude,
                                longitude: voucher.longitude
                            )
                        } label: {
                            Label("Apple Maps", systemImage: "map.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    case .amap:
                        Button {
                            MapsNavigator.openAmap(
                                name: voucher.locationName,
                                address: voucher.address,
                                latitude: voucher.latitude,
                                longitude: voucher.longitude
                            )
                        } label: {
                            Label("Amap", systemImage: "location.north.circle.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    case .googleMaps:
                        Button {
                            MapsNavigator.openGoogleMaps(
                                name: voucher.locationName,
                                address: voucher.address,
                                latitude: voucher.latitude,
                                longitude: voucher.longitude
                            )
                        } label: {
                            Label("Google Maps", systemImage: "globe.asia.australia.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
        .padding(16)
        .passlineCard(cornerRadius: 18)
    }

    // MARK: - Grouped Quick Actions

    private var groupedActionsCard: some View {
        VStack(spacing: 0) {
            if !voucher.sortedAttachments.isEmpty {
                Button {
                    showingOriginalViewer = true
                } label: {
                    HStack {
                        Label("View Original Attachments", systemImage: "doc.richtext")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("\(voucher.sortedAttachments.count) files")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 48)
            }

            if let pk = voucher.pkpassAttachment, let data = pk.fileData, let pass = try? PKPass(data: data) {
                Button {
                    pkPassToAdd = pass
                } label: {
                    HStack {
                        Label("Add to Apple Wallet", systemImage: "wallet.pass.fill")
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 48)
            }

            Button {
                if isLiveActivityPinned {
                    WidgetSyncCoordinator.endLiveActivity(for: voucher.id)
                    isLiveActivityPinned = false
                    showCopiedToast(String(localized: "Unpinned from Live Activity"))
                } else {
                    switch WidgetSyncCoordinator.requestLiveActivity(for: voucher) {
                    case .started:
                        isLiveActivityPinned = true
                        showCopiedToast(String(localized: "Pinned to Dynamic Island & Lock Screen"))
                    case .disabledInSettings:
                        isLiveActivityPinned = false
                        liveActivityAlertCanOpenSettings = true
                        liveActivityAlertMessage = String(localized: "Enable Live Activities in Settings → Passline → Live Activities to pin vouchers to Dynamic Island and Lock Screen.")
                    case .failed(let reason):
                        isLiveActivityPinned = false
                        liveActivityAlertCanOpenSettings = false
                        liveActivityAlertMessage = String(localized: "Could not pin to Live Activity: \(reason)")
                    }
                }
            } label: {
                HStack {
                    Label(
                        isLiveActivityPinned ? "Unpin Live Activity" : "Pin to Dynamic Island / Lock Screen",
                        systemImage: isLiveActivityPinned ? "pin.slash.fill" : "pin.fill"
                    )
                    .foregroundStyle(.primary)
                    Spacer()
                    Text(isLiveActivityPinned ? String(localized: "Pinned") : "")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().padding(.leading, 48)

            Button {
                voucher.isUsed.toggle()
                voucher.usedAt = voucher.isUsed ? Date() : nil
                try? modelContext.save()
                Haptics.success()
                if voucher.isUsed {
                    WidgetSyncCoordinator.endLiveActivity(for: voucher.id)
                    isLiveActivityPinned = false
                }
            } label: {
                HStack {
                    Label(
                        voucher.isUsed ? "Mark as Unused" : "Mark as Used",
                        systemImage: voucher.isUsed ? "arrow.uturn.backward.circle" : "checkmark.circle.fill"
                    )
                    .foregroundStyle(voucher.isUsed ? Color.primary : Color.green)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .passlineCard(cornerRadius: 18)
    }

    // MARK: - Formatting & Helpers

    private var formattedFullTime: String {
        switch voucher.timeMode {
        case .exact:
            let start = [voucher.startDateString, voucher.startTimeString].compactMap { $0 }.joined(separator: " ")
            if let endT = voucher.endTimeString {
                return "\(start) → \(endT)"
            }
            return start.isEmpty ? String(localized: "No Time Set") : start
        case .singleDay:
            let dateText = voucher.startDateString ?? String(localized: "No Date Set")
            return String(localized: "\(dateText) · Valid All Day")
        case .multiDaySpan:
            let s = [voucher.startDateString, voucher.startTimeString].compactMap { $0 }.joined(separator: " ")
            let e = [voucher.endDateString, voucher.endTimeString].compactMap { $0 }.joined(separator: " ")
            return e.isEmpty ? s : "\(s) → \(e)"
        case .flexiblePass:
            if let e = voucher.endDateString {
                return String(localized: "Pass · Valid until \(e)")
            }
            return VoucherTimeMode.flexiblePass.displayName
        }
    }

    private func infoRow(icon: String, label: LocalizedStringKey, value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .padding(.top, 2)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            Text(value)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.primary)
            Spacer()
        }
    }

    private func copyableRow(key: String, title: String, value: String) -> some View {
        let isCopied = recentlyCopiedKey == key
        return Button {
            copyValue(value, key: key, label: title)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.headline.monospaced())
                        .foregroundStyle(.primary)
                }
                Spacer()
                Label(isCopied ? "Copied" : "Copy", systemImage: isCopied ? "checkmark" : "doc.on.doc")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isCopied ? Color.green : voucher.category.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill((isCopied ? Color.green : voucher.category.color).opacity(0.12))
                    )
            }
            .padding(14)
            .passlineCard(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }

    private func copyValue(_ value: String, key: String, label: String) {
        UIPasteboard.general.string = value
        Haptics.success()
        withAnimation(.snappy) {
            recentlyCopiedKey = key
        }
        showCopiedToast(String(localized: "Copied \(label)"))
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) {
                    if recentlyCopiedKey == key {
                        recentlyCopiedKey = nil
                    }
                }
            }
        }
    }

    private func showCopiedToast(_ text: String) {
        withAnimation(.snappy) { copiedMessage = text }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) {
                    if copiedMessage == text {
                        copiedMessage = nil
                    }
                }
            }
        }
    }

    private func exportSingleVoucher() {
        do {
            let data = try TravelPackCodec.exportVoucher(voucher)
            let url = try TravelPackCodec.writeTemporaryPack(data: data, suggestedName: voucher.title)
            exportItem = ExportItem(url: url)
        } catch {
            exportErrorMessage = error.localizedDescription
        }
    }
}

private struct DetailAddPassToWalletView: UIViewControllerRepresentable {
    let pass: PKPass

    func makeUIViewController(context: Context) -> UIViewController {
        PKAddPassesViewController(pass: pass) ?? UIViewController()
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

// MARK: - Edit Existing Voucher Sheet (Native Wall-Clock Pickers)

struct VoucherQuickEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Bindable var voucher: Voucher
    let allTrips: [Trip]

    @State private var selectedTripID: UUID?

    var body: some View {
        NavigationStack {
            Form {
                Section("Basic Info") {
                    TextField("Title", text: $voucher.title)
                        .font(.body.weight(.medium))
                    TextField("Subtitle (guests / room type / train no.)", text: $voucher.subtitle)
                    TextField("Issuer (e.g. Rail Express / Hotel Direct)", text: $voucher.providerName)
                    Picker("Category", selection: Binding(
                        get: { voucher.category },
                        set: { voucher.category = $0 }
                    )) {
                        ForEach(VoucherCategory.allCases) { cat in
                            Label(cat.displayName, systemImage: cat.symbolName).tag(cat)
                        }
                    }
                    Picker("Trip", selection: $selectedTripID) {
                        Text("Unfiled Inbox").tag(UUID?.none)
                        ForEach(allTrips) { trip in
                            Text(trip.name).tag(Optional(trip.id))
                        }
                    }
                }

                Section {
                    Picker("Time Mode", selection: Binding(
                        get: { voucher.timeMode },
                        set: { voucher.timeMode = $0 }
                    )) {
                        ForEach(VoucherTimeMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    if voucher.timeMode != .flexiblePass {
                        WallClockDatePickerRow(
                            title: voucher.timeMode == .multiDaySpan ? String(localized: "Check-in Date") : String(localized: "Date"),
                            dateString: $voucher.startDateString
                        )
                    }

                    if voucher.timeMode == .exact || voucher.timeMode == .multiDaySpan {
                        WallClockTimePickerRow(
                            title: voucher.timeMode == .multiDaySpan ? String(localized: "Check-in Time") : String(localized: "Start Time"),
                            timeString: $voucher.startTimeString,
                            defaultHour: voucher.timeMode == .multiDaySpan ? 15 : 10
                        )
                    }

                    if voucher.timeMode == .multiDaySpan || voucher.timeMode == .flexiblePass {
                        WallClockDatePickerRow(
                            title: voucher.timeMode == .multiDaySpan ? String(localized: "Check-out Date") : String(localized: "Valid Until"),
                            dateString: $voucher.endDateString,
                            defaultFallbackDate: WallClockDate.parse(voucher.startDateString)?.addingDays(1) ?? WallClockDate.today(in: .current).addingDays(2)
                        )
                    }

                    if voucher.timeMode == .exact || voucher.timeMode == .multiDaySpan {
                        WallClockTimePickerRow(
                            title: voucher.timeMode == .multiDaySpan ? String(localized: "Check-out Time") : String(localized: "End Time"),
                            timeString: $voucher.endTimeString,
                            defaultHour: voucher.timeMode == .multiDaySpan ? 11 : 12
                        )
                    }
                } header: {
                    Text("Printed Local Time")
                } footer: {
                    Text("Enter the local time printed on your ticket—Passline never shifts times across time zones.")
                }

                Section("Confirmation, Location & Notes") {
                    TextField("Confirmation / Booking Number", text: $voucher.confirmationCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Door PIN / Check-in Code", text: $voucher.accessPin)
                        .autocorrectionDisabled()
                    TextField("Seat / Room", text: $voucher.seatOrRoomInfo)
                    TextField("Venue / Location Name", text: $voucher.locationName)
                    TextField("Full Address", text: $voucher.address)
                    TextField("Booking URL", text: $voucher.sourceURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Notes", text: $voucher.notes, axis: .vertical)
                        .lineLimit(2...5)
                }

                if !voucher.sortedBarcodes.isEmpty {
                    Section("Barcode Labels") {
                        ForEach(voucher.sortedBarcodes) { bc in
                            TextField("Label (e.g. Adult 1)", text: Binding(
                                get: { bc.label },
                                set: { bc.label = $0 }
                            ))
                        }
                    }
                }
            }
            .navigationTitle("Edit Voucher")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        voucher.trip = allTrips.first { $0.id == selectedTripID }
                        voucher.updatedAt = Date()
                        try? modelContext.save()
                        Haptics.success()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                selectedTripID = voucher.trip?.id
            }
        }
    }
}
