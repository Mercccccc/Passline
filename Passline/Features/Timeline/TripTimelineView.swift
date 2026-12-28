import PasslineCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct TripTimelineView: View {
    @Environment(\.modelContext) private var modelContext

    let activeTrip: Trip?
    let allTrips: [Trip]
    let unfiledVouchers: [Voucher]
    var onSelectTrip: (Trip) -> Void
    var onTapImport: () -> Void
    var onPresentFullscreenCode: (Voucher) -> Void
    var onDroppedFileURL: (URL) -> Void

    @State private var showingNewTripSheet = false
    @State private var editingTrip: Trip?
    @State private var selectedVoucherForDetail: Voucher?
    @State private var showUsedSection = false
    @State private var exportURLItem: ExportURLItem?
    @State private var isDropTargeted = false
    @State private var toastMessage: String?
    @State private var liveActivityAlertMessage: String?
    @State private var liveActivityAlertCanOpenSettings = false
    @State private var exportErrorMessage: String?

    private struct ExportURLItem: Identifiable {
        let id = UUID()
        let url: URL
    }

    private var isCompletelyEmpty: Bool {
        activeTrip == nil && unfiledVouchers.isEmpty
    }

    private var activeTrips: [Trip] {
        allTrips.filter { !$0.isArchived }
    }

    private var archivedTrips: [Trip] {
        allTrips.filter { $0.isArchived }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let trip = activeTrip {
                    tripTimelineContent(for: trip)
                } else if !unfiledVouchers.isEmpty {
                    unfiledTimelineContent
                } else {
                    emptyWelcomeCanvas
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarVisibility(isCompletelyEmpty ? .hidden : .visible, for: .navigationBar)
            .toolbar {
                if let trip = activeTrip {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Button {
                                editingTrip = trip
                            } label: {
                                Label("Edit Trip & Time Zone", systemImage: "pencil")
                            }
                            Button {
                                exportTripPack(trip)
                            } label: {
                                Label("Share with Companions", systemImage: "square.and.arrow.up")
                            }
                            Divider()
                            Button {
                                trip.isArchived.toggle()
                                try? modelContext.save()
                                showToast(trip.isArchived ? String(localized: "Trip archived") : String(localized: "Trip restored"))
                            } label: {
                                Label(trip.isArchived ? "Unarchive Trip" : "Archive Trip", systemImage: "archivebox")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("Trip Actions")
                    }

                    ToolbarItem(placement: .principal) {
                        tripSwitcherHeader(for: trip)
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            Haptics.light()
                            onTapImport()
                        } label: {
                            Image(systemName: "plus")
                                .fontWeight(.semibold)
                        }
                        .accessibilityLabel("Import Voucher")
                    }
                } else if !unfiledVouchers.isEmpty {
                    ToolbarItem(placement: .principal) {
                        Text("Imported Vouchers")
                            .font(.headline)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            Haptics.light()
                            onTapImport()
                        } label: {
                            Image(systemName: "plus")
                                .fontWeight(.semibold)
                        }
                        .accessibilityLabel("Import Voucher")
                    }
                }
            }
            .sheet(isPresented: $showingNewTripSheet) {
                TripEditorSheet { newTrip in
                    // If user created their first trip from the unfiled ticket timeline, adopt unfiled tickets automatically
                    if activeTrip == nil && !unfiledVouchers.isEmpty {
                        for voucher in unfiledVouchers {
                            voucher.trip = newTrip
                            voucher.updatedAt = Date()
                        }
                        try? modelContext.save()
                    }
                    onSelectTrip(newTrip)
                }
            }
            .sheet(item: $editingTrip) { trip in
                TripEditorSheet(existingTrip: trip)
            }
            .navigationDestination(item: $selectedVoucherForDetail) { voucher in
                VoucherDetailView(
                    voucher: voucher,
                    allTrips: allTrips,
                    onPresentFullscreenCode: { onPresentFullscreenCode(voucher) }
                )
            }
            .sheet(item: $exportURLItem) { item in
                ActivityShareView(items: [item.url])
            }
            .onDrop(of: [.fileURL, .pdf, .image], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers)
            }
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                        .background(Color.accentColor.opacity(0.08).clipShape(RoundedRectangle(cornerRadius: 24)))
                        .overlay {
                            VStack(spacing: 8) {
                                Image(systemName: "arrow.down.doc.fill")
                                    .font(.largeTitle)
                                    .foregroundStyle(Color.accentColor)
                                Text("Drop to import PDF / Image / .pkpass")
                                    .font(.headline)
                            }
                        }
                        .padding()
                }
            }
            .overlay(alignment: .bottom) {
                if let toastMessage {
                    Label(toastMessage, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(.black.opacity(0.86)))
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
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
    }

    // MARK: - Crystal-Clear Trip Switcher Header (Only When 1+ Trips Exist)

    private func tripSwitcherHeader(for trip: Trip) -> some View {
        Menu {
            if !activeTrips.isEmpty {
                Section("Switch Trip") {
                    ForEach(activeTrips) { item in
                        Button {
                            Haptics.light()
                            onSelectTrip(item)
                        } label: {
                            Label {
                                Text("\(item.name) (\(item.safeVouchers.count))")
                            } icon: {
                                if item.id == trip.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }

            if !archivedTrips.isEmpty {
                Section("Archived") {
                    ForEach(archivedTrips) { item in
                        Button {
                            Haptics.light()
                            onSelectTrip(item)
                        } label: {
                            Label {
                                Text(item.name)
                            } icon: {
                                if item.id == trip.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }

            Divider()

            Button {
                showingNewTripSheet = true
            } label: {
                Label("New Trip", systemImage: "plus")
            }
        } label: {
            VStack(spacing: 1) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(hex: trip.accentHex))
                        .frame(width: 7, height: 7)
                    Text(trip.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }

                if !trip.destinationName.isEmpty {
                    Text(trip.destinationName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Current trip: \(trip.name). Tap to switch or create a trip.")
    }

    // MARK: - Main Trip Timeline Content

    private func tripTimelineContent(for trip: Trip) -> some View {
        let layout = TimelineEngine.buildLayout(
            vouchers: trip.safeVouchers,
            tripTimeZone: trip.effectiveTimeZone
        )

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                tripContextStrip(trip: trip, layout: layout)

                if let upNext = layout.upNextVoucher {
                    upNextHeroCard(voucher: upNext)
                }

                if !layout.flexiblePasses.isEmpty {
                    flexiblePassesSection(passes: layout.flexiblePasses)
                }

                if layout.daySections.isEmpty && layout.flexiblePasses.isEmpty && layout.unscheduledVouchers.isEmpty {
                    emptyTripVouchersCard
                } else {
                    ForEach(layout.daySections) { section in
                        daySectionView(section)
                    }
                }

                if !layout.unscheduledVouchers.isEmpty {
                    unscheduledSection(layout.unscheduledVouchers)
                }

                if !layout.usedOrExpiredVouchers.isEmpty {
                    usedOrExpiredSection(layout.usedOrExpiredVouchers)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Ticket-First Unfiled Timeline (0 trips, 1+ vouchers)

    private var unfiledTimelineContent: some View {
        let layout = TimelineEngine.buildLayout(
            vouchers: unfiledVouchers,
            tripTimeZone: .current
        )

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                // Gentle 1-tap prompt to wrap unfiled vouchers into a real Trip
                HStack(spacing: 12) {
                    Image(systemName: "suitcase.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.accentColor.opacity(0.12)))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Organize into a Trip")
                            .font(.subheadline.weight(.semibold))
                        Text("Set your destination time zone for accurate countdowns and companion sharing")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)

                    Button("New Trip") {
                        Haptics.light()
                        showingNewTripSheet = true
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(14)
                .passlineCard(cornerRadius: 16)

                if let upNext = layout.upNextVoucher {
                    upNextHeroCard(voucher: upNext)
                }

                if !layout.flexiblePasses.isEmpty {
                    flexiblePassesSection(passes: layout.flexiblePasses)
                }

                ForEach(layout.daySections) { section in
                    daySectionView(section)
                }

                if !layout.unscheduledVouchers.isEmpty {
                    unscheduledSection(layout.unscheduledVouchers)
                }

                if !layout.usedOrExpiredVouchers.isEmpty {
                    usedOrExpiredSection(layout.usedOrExpiredVouchers)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Trip Context Strip

    private func tripContextStrip(trip: Trip, layout: TripTimelineLayout) -> some View {
        let bounds = trip.inferredDateBounds
        let tzAbbr = trip.effectiveTimeZone.abbreviation() ?? trip.timeZoneIdentifier
        let activeCount = trip.safeVouchers.count - layout.usedOrExpiredVouchers.count

        return HStack(spacing: 8) {
            if let start = bounds.start {
                let dateText = bounds.end.map {
                    $0 == start
                        ? WallClockDate.shortMonthDay(start)
                        : "\(WallClockDate.shortMonthDay(start)) – \(WallClockDate.shortMonthDay($0))"
                } ?? WallClockDate.shortMonthDay(start)

                Label(dateText, systemImage: "calendar")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
            }

            if activeCount > 0 {
                if bounds.start != nil {
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Text("\(activeCount) upcoming")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Label("Local \(tzAbbr)", systemImage: "clock")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color(.tertiarySystemFill)))
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Hero Up Next Card (Flighty / Apple Wallet Craft)

    private func upNextHeroCard(voucher: Voucher) -> some View {
        let countdown = DestinationClock.relativeCountdownText(for: voucher)
        let snapshot = VoucherSnapshot(voucher: voucher)
        let isPinned = WidgetSyncCoordinator.isPinnedToLiveActivity(voucherID: voucher.id)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: voucher.category.symbolName)
                        .font(.caption.bold())
                    Text("Up Next · \(voucher.category.shortName)")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(voucher.category.color)

                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(voucher.category.color)
                }

                Spacer()

                Text(countdown)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(voucher.category.color.gradient))
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(voucher.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        Text(snapshot.formattedWallClockBadge)
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.primary.opacity(0.8))
                        if !voucher.seatOrRoomInfo.isEmpty {
                            Text("· \(voucher.seatOrRoomInfo)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    if !voucher.locationName.isEmpty {
                        Label(voucher.locationName, systemImage: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                Button {
                    Haptics.medium()
                    onPresentFullscreenCode(voucher)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: voucher.sortedBarcodes.isEmpty ? "number.square.fill" : "qrcode")
                            .font(.title2.weight(.semibold))
                        Text(voucher.sortedBarcodes.isEmpty ? "Code" : "Show QR")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 68, height: 68)
                    .background(
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .fill(voucher.category.color.gradient)
                            .shadow(color: voucher.category.color.opacity(0.28), radius: 8, y: 4)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show Fullscreen Code")
            }

            // Optional quick-copy strip for confirmation code or access PIN right from the hero card
            if !voucher.accessPin.isEmpty || !voucher.confirmationCode.isEmpty {
                HStack(spacing: 8) {
                    if !voucher.accessPin.isEmpty {
                        Button {
                            let pin = voucher.accessPin
                            copyInline(pin, toast: String(localized: "Copied Door PIN \(pin)"))
                        } label: {
                            Label("PIN \(voucher.accessPin)", systemImage: "doc.on.doc")
                                .font(.caption.monospaced().weight(.semibold))
                                .foregroundStyle(voucher.category.color)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(voucher.category.color.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                    }

                    if !voucher.confirmationCode.isEmpty {
                        Button {
                            copyInline(voucher.confirmationCode, toast: String(localized: "Copied confirmation number"))
                        } label: {
                            Label(voucher.confirmationCode, systemImage: "doc.on.doc")
                                .font(.caption.monospaced().weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color(.tertiarySystemFill)))
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 0)
                }
            }
        }
        .padding(16)
        .passlineCard(cornerRadius: 22, tint: voucher.category.color, elevated: true)
        .contentShape(Rectangle())
        .onTapGesture {
            selectedVoucherForDetail = voucher
        }
        .contextMenu {
            voucherContextMenu(for: voucher)
        }
    }

    // MARK: - Top Flexible Passes Rail

    private func flexiblePassesSection(passes: [Voucher]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Anytime · Passes")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(passes.count) passes")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(passes) { pass in
                        VStack(alignment: .leading, spacing: 0) {
                            // Subtle top color edge like an Apple Wallet pass
                            Rectangle()
                                .fill(pass.category.color.gradient)
                                .frame(height: 3.5)

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(systemName: pass.category.symbolName)
                                        .font(.caption.bold())
                                        .foregroundStyle(pass.category.color)
                                    Text(pass.category.shortName)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(pass.category.color)
                                    Spacer()
                                    Button {
                                        Haptics.light()
                                        onPresentFullscreenCode(pass)
                                    } label: {
                                        Image(systemName: pass.sortedBarcodes.isEmpty ? "number.square" : "qrcode")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(pass.category.color)
                                            .padding(6)
                                            .background(Circle().fill(pass.category.color.opacity(0.14)))
                                    }
                                    .buttonStyle(.plain)
                                }

                                Text(pass.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)

                                Text(DestinationClock.relativeCountdownText(for: pass))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(12)
                        }
                        .frame(width: 196, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .passlineCard(cornerRadius: 16)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedVoucherForDetail = pass
                        }
                        .contextMenu {
                            voucherContextMenu(for: pass)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Daily Section View

    private func daySectionView(_ section: TimelineDaySection) -> some View {
        let dayVouchers = section.allDayVouchers + section.timedVouchers

        return VStack(alignment: .leading, spacing: 10) {
            // Day Header
            HStack(spacing: 8) {
                Text("Day \(section.dayNumber)")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(section.isToday ? .white : .secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule().fill(section.isToday ? Color.accentColor : Color(.tertiarySystemFill))
                    )

                Text(section.date.displayMonthDayWeekday)
                    .font(.headline)
                    .foregroundStyle(.primary)

                if section.isToday {
                    Text("Today")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }

                Spacer()

                if !dayVouchers.isEmpty {
                    Text("\(dayVouchers.count) items")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.top, 4)
            .padding(.horizontal, 4)

            // Actionable Pinned Hotel Stays Banner (1-tap copy PIN or confirmation code!)
            ForEach(section.pinnedStays) { stay in
                pinnedHotelBanner(stay: stay)
            }

            // Timeline Vouchers with clean continuous rail alignment
            VStack(spacing: 0) {
                ForEach(Array(dayVouchers.enumerated()), id: \.element.id) { index, voucher in
                    let isLast = index == dayVouchers.count - 1
                    VoucherTimelineCard(
                        voucher: voucher,
                        showTimeColumn: true,
                        isLastInSection: isLast,
                        onTapCard: { selectedVoucherForDetail = voucher },
                        onTapShowCode: { onPresentFullscreenCode(voucher) }
                    )
                    .padding(.bottom, isLast ? 0 : 10)
                    .contextMenu {
                        voucherContextMenu(for: voucher)
                    }
                }
            }
        }
    }

    private func pinnedHotelBanner(stay: Voucher) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "bed.double.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(VoucherCategory.hotel.color)
                .frame(width: 28, height: 28)
                .background(Circle().fill(VoucherCategory.hotel.color.opacity(0.14)))

            VStack(alignment: .leading, spacing: 2) {
                Text(stay.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                let meta = [
                    stay.seatOrRoomInfo.isEmpty ? nil : stay.seatOrRoomInfo,
                    stay.address.isEmpty ? (stay.confirmationCode.isEmpty ? nil : String(localized: "Ref \(stay.confirmationCode)")) : stay.address
                ].compactMap { $0 }.joined(separator: " · ")

                if !meta.isEmpty {
                    Text(meta)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            // 1-tap copy PIN or confirmation right from the timeline!
            if !stay.accessPin.isEmpty {
                Button {
                    let pin = stay.accessPin
                    copyInline(pin, toast: String(localized: "Copied Door PIN \(pin)"))
                } label: {
                    HStack(spacing: 4) {
                        Text(stay.accessPin)
                            .font(.caption2.monospaced().weight(.bold))
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(VoucherCategory.hotel.color)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(VoucherCategory.hotel.color.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy Door PIN \(stay.accessPin)")
            } else if !stay.confirmationCode.isEmpty {
                Button {
                    copyInline(stay.confirmationCode, toast: String(localized: "Copied confirmation number"))
                } label: {
                    HStack(spacing: 4) {
                        Text(stay.confirmationCode)
                            .font(.caption2.monospaced().weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(VoucherCategory.hotel.color)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(VoucherCategory.hotel.color.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy Hotel Confirmation Number")
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(VoucherCategory.hotel.color.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(VoucherCategory.hotel.color.opacity(0.2), lineWidth: 0.75)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selectedVoucherForDetail = stay
        }
        .contextMenu {
            voucherContextMenu(for: stay)
        }
    }

    // MARK: - Unscheduled & Used Sections

    private func unscheduledSection(_ vouchers: [Voucher]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No Date Set")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            ForEach(vouchers) { voucher in
                VoucherTimelineCard(
                    voucher: voucher,
                    showTimeColumn: false,
                    isLastInSection: true,
                    onTapCard: { selectedVoucherForDetail = voucher },
                    onTapShowCode: { onPresentFullscreenCode(voucher) }
                )
                .contextMenu {
                    voucherContextMenu(for: voucher)
                }
            }
        }
    }

    private func usedOrExpiredSection(_ vouchers: [Voucher]) -> some View {
        DisclosureGroup(isExpanded: $showUsedSection) {
            VStack(spacing: 10) {
                ForEach(vouchers) { voucher in
                    VoucherTimelineCard(
                        voucher: voucher,
                        showTimeColumn: false,
                        isLastInSection: true,
                        dimmed: true,
                        onTapCard: { selectedVoucherForDetail = voucher },
                        onTapShowCode: { onPresentFullscreenCode(voucher) }
                    )
                    .contextMenu {
                        voucherContextMenu(for: voucher)
                    }
                }
            }
            .padding(.top, 10)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(.secondary)
                Text("Used / Expired (\(vouchers.count))")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .passlineCard(cornerRadius: 16)
    }

    // MARK: - Context Menu for Quick Actions

    @ViewBuilder
    private func voucherContextMenu(for voucher: Voucher) -> some View {
        Button {
            onPresentFullscreenCode(voucher)
        } label: {
            Label(
                voucher.sortedBarcodes.isEmpty ? "Show Confirmation Code" : "Show Fullscreen QR",
                systemImage: voucher.sortedBarcodes.isEmpty ? "number.square" : "qrcode"
            )
        }

        if !voucher.confirmationCode.isEmpty {
            Button {
                copyInline(voucher.confirmationCode, toast: String(localized: "Copied confirmation number"))
            } label: {
                Label("Copy Confirmation Number", systemImage: "doc.on.doc")
            }
        }

        if !voucher.accessPin.isEmpty {
            Button {
                copyInline(voucher.accessPin, toast: String(localized: "Copied Door PIN"))
            } label: {
                Label("Copy Door PIN", systemImage: "key.fill")
            }
        }

        let isPinned = WidgetSyncCoordinator.isPinnedToLiveActivity(voucherID: voucher.id)
        Button {
            if isPinned {
                WidgetSyncCoordinator.endLiveActivity(for: voucher.id)
                showToast(String(localized: "Unpinned from Live Activity"))
            } else {
                switch WidgetSyncCoordinator.requestLiveActivity(for: voucher) {
                case .started:
                    showToast(String(localized: "Pinned to Dynamic Island & Lock Screen"))
                case .disabledInSettings:
                    liveActivityAlertCanOpenSettings = true
                    liveActivityAlertMessage = String(localized: "Enable Live Activities in Settings → Passline → Live Activities to pin vouchers to Dynamic Island and Lock Screen.")
                case .failed(let reason):
                    liveActivityAlertCanOpenSettings = false
                    liveActivityAlertMessage = String(localized: "Could not pin to Live Activity: \(reason)")
                }
            }
        } label: {
            Label(
                isPinned ? "Unpin Live Activity" : "Pin to Dynamic Island / Lock Screen",
                systemImage: isPinned ? "pin.slash" : "pin"
            )
        }

        Button {
            voucher.isUsed.toggle()
            voucher.usedAt = voucher.isUsed ? Date() : nil
            try? modelContext.save()
            Haptics.success()
            if voucher.isUsed {
                WidgetSyncCoordinator.endLiveActivity(for: voucher.id)
                showToast(String(localized: "Marked as used"))
            } else {
                showToast(String(localized: "Marked as unused"))
            }
        } label: {
            Label(
                voucher.isUsed ? "Mark as Unused" : "Mark as Used",
                systemImage: voucher.isUsed ? "arrow.uturn.backward" : "checkmark.circle"
            )
        }

        Divider()

        Button(role: .destructive) {
            WidgetSyncCoordinator.endLiveActivity(for: voucher.id)
            modelContext.delete(voucher)
            try? modelContext.save()
            Haptics.light()
            showToast(String(localized: "Voucher deleted"))
        } label: {
            Label("Delete Voucher", systemImage: "trash")
        }
    }

    // MARK: - Redesigned Uncluttered Empty Home Canvas (ONE Primary CTA + Bespoke Hero Art)

    private var emptyWelcomeCanvas: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 28)

            PasslineEmptyHeroArt()
                .padding(.bottom, 24)

            VStack(spacing: 10) {
                Text("Travel Passes, Ready in a Tap")
                    .font(.title.bold())
                    .tracking(-0.3)
                    .foregroundStyle(.primary)

                Text("Drop in screenshots, PDFs, Apple Wallet passes, and hotel emails.\nAuto-sorted by local time and ready to scan offline.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.horizontal, 28)
            }

            Spacer(minLength: 32)

            VStack(spacing: 14) {
                // ONE unmistakable ticket-first primary CTA
                Button {
                    Haptics.medium()
                    onTapImport()
                } label: {
                    Label("Import First Voucher", systemImage: "plus")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                }
                .buttonStyle(.borderedProminent)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                // Subtle single secondary action to explore sample trip
                Button {
                    Haptics.success()
                    let demo = SampleDataSeeder.createDemoTrip(in: modelContext)
                    onSelectTrip(demo)
                } label: {
                    HStack(spacing: 4) {
                        Text("Explore \"Kansai Rail & Onsen\" Sample")
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 20)

            Text("Supports Screenshots · PDF · .pkpass · Hotel Confirmations")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyTripVouchersCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.badge.plus")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(.secondary)
            Text("No Vouchers in This Trip Yet")
                .font(.headline)
            Text("Import from Photos, PDF, .pkpass, or confirmation emails—or use the system Share Sheet → Save to Passline.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                Haptics.light()
                onTapImport()
            } label: {
                Label("Import Voucher", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .clipShape(Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .passlineCard(cornerRadius: 20)
    }

    // MARK: - Helpers & Actions

    private func copyInline(_ value: String, toast: String) {
        UIPasteboard.general.string = value
        Haptics.success()
        showToast(toast)
    }

    private func showToast(_ text: String) {
        withAnimation(.snappy) {
            toastMessage = text
        }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) {
                    if toastMessage == text {
                        toastMessage = nil
                    }
                }
            }
        }
    }

    private func exportTripPack(_ trip: Trip) {
        do {
            let data = try TravelPackCodec.exportTrip(trip)
            let url = try TravelPackCodec.writeTemporaryPack(data: data, suggestedName: trip.name)
            exportURLItem = ExportURLItem(url: url)
        } catch {
            exportErrorMessage = error.localizedDescription
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                        Task { @MainActor in onDroppedFileURL(url) }
                    } else if let url = item as? URL {
                        Task { @MainActor in onDroppedFileURL(url) }
                    }
                }
                return true
            }
        }
        return false
    }
}

// MARK: - Single Timeline Card Row

struct VoucherTimelineCard: View {
    let voucher: Voucher
    var showTimeColumn: Bool = true
    var isLastInSection: Bool = false
    var dimmed: Bool = false
    var onTapCard: () -> Void
    var onTapShowCode: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if showTimeColumn {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(timeColumnLabel)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(voucher.timeMode == .exact ? .primary : .secondary)
                        .lineLimit(1)
                        .padding(.top, 14)

                    VStack(spacing: 0) {
                        Circle()
                            .fill(voucher.category.color)
                            .frame(width: 8, height: 8)
                            .overlay(
                                Circle()
                                    .strokeBorder(voucher.category.color.opacity(0.28), lineWidth: 3)
                                    .padding(-2.5)
                            )
                            .frame(width: 14, height: 14)
                            .padding(.top, 6)

                        if !isLastInSection {
                            Rectangle()
                                .fill(Color.primary.opacity(0.1))
                                .frame(width: 1.5)
                                .frame(maxHeight: .infinity)
                                .padding(.top, 3)
                        }
                    }
                    .frame(width: 14)
                }
                .frame(width: 46, alignment: .trailing)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Label(voucher.category.shortName, systemImage: voucher.category.symbolName)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(voucher.category.color)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(voucher.category.color.opacity(0.14)))

                        if voucher.sortedBarcodes.count > 1 {
                            Text("\(voucher.sortedBarcodes.count) codes")
                                .font(.caption2.monospacedDigit().weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(Color(.tertiarySystemFill)))
                        }

                        if voucher.isUsed {
                            Text("Used")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                        } else if !voucher.providerName.isEmpty {
                            Text(voucher.providerName)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }

                    Text(voucher.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    if !voucher.subtitle.isEmpty {
                        Text(voucher.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if !voucher.seatOrRoomInfo.isEmpty || !voucher.confirmationCode.isEmpty {
                        HStack(spacing: 10) {
                            if !voucher.seatOrRoomInfo.isEmpty {
                                Label(voucher.seatOrRoomInfo, systemImage: "chair.lounge")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if !voucher.confirmationCode.isEmpty {
                                Text("#\(voucher.confirmationCode)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                Spacer(minLength: 4)

                Button {
                    Haptics.light()
                    onTapShowCode()
                } label: {
                    Image(systemName: voucher.sortedBarcodes.isEmpty ? "number.square" : "qrcode")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(voucher.category.color)
                        .frame(width: 44, height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(voucher.category.color.opacity(0.12))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show Fullscreen Code")
            }
            .padding(14)
            .passlineCard(cornerRadius: 18)
            .opacity(dimmed ? 0.56 : 1.0)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTapCard)
        }
    }

    private var timeColumnLabel: String {
        switch voucher.timeMode {
        case .exact:
            return voucher.startTimeString ?? VoucherTimeMode.exact.shortLabel
        case .singleDay:
            return String(localized: "All Day")
        case .multiDaySpan:
            return voucher.startTimeString ?? String(localized: "Check-in")
        case .flexiblePass:
            return VoucherTimeMode.flexiblePass.shortLabel
        }
    }
}

struct ActivityShareView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
