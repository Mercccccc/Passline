import PasslineCore
import SwiftData
import SwiftUI

struct InboxAndTripsView: View {
    @Environment(\.modelContext) private var modelContext

    let trips: [Trip]
    let allVouchers: [Voucher]
    var onOpenTrip: (Trip) -> Void
    var onTapImport: () -> Void
    var onPresentFullscreenCode: (Voucher) -> Void

    @State private var showingNewTripSheet = false
    @State private var editingTrip: Trip?
    @State private var selectedVoucher: Voucher?
    @State private var pendingAssignVoucher: Voucher?
    @State private var tripPendingDeletion: Trip?
    @State private var exportItem: ExportTripItem?
    @State private var exportErrorMessage: String?

    private struct ExportTripItem: Identifiable {
        let id = UUID()
        let url: URL
    }

    private var inboxVouchers: [Voucher] {
        allVouchers.filter { $0.trip == nil }
    }

    private var activeTrips: [Trip] {
        trips.filter { !$0.isArchived }
    }

    private var archivedTrips: [Trip] {
        trips.filter { $0.isArchived }
    }

    var body: some View {
        NavigationStack {
            Group {
                if trips.isEmpty && inboxVouchers.isEmpty {
                    emptyTripsState
                } else {
                    tripsListContent
                }
            }
            .navigationTitle("Trips")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        showingNewTripSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel("New Trip")
                }
            }
            .sheet(isPresented: $showingNewTripSheet) {
                TripEditorSheet { newTrip in
                    if let voucher = pendingAssignVoucher {
                        voucher.trip = newTrip
                        voucher.updatedAt = Date()
                        try? modelContext.save()
                        pendingAssignVoucher = nil
                    }
                    onOpenTrip(newTrip)
                }
            }
            .sheet(item: $editingTrip) { trip in
                TripEditorSheet(existingTrip: trip)
            }
            .sheet(item: $exportItem) { item in
                ActivityShareView(items: [item.url])
            }
            .navigationDestination(item: $selectedVoucher) { voucher in
                VoucherDetailView(
                    voucher: voucher,
                    allTrips: trips,
                    onPresentFullscreenCode: { onPresentFullscreenCode(voucher) }
                )
            }
            .confirmationDialog(
                "Delete \"\(tripPendingDeletion?.name ?? "")\"?",
                isPresented: Binding(
                    get: { tripPendingDeletion != nil },
                    set: { if !$0 { tripPendingDeletion = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete Trip (Keep Vouchers in Inbox)", role: .destructive) {
                    if let trip = tripPendingDeletion {
                        modelContext.delete(trip)
                        try? modelContext.save()
                        Haptics.light()
                    }
                    tripPendingDeletion = nil
                }
                Button("Cancel", role: .cancel) {
                    tripPendingDeletion = nil
                }
            } message: {
                Text("Vouchers in this trip won't be deleted—they will be moved to your Unfiled Inbox.")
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

    // MARK: - Populated List (Smart Section Priority)

    private var tripsListContent: some View {
        List {
            // Show Inbox at the very top ONLY when there are unfiled vouchers needing triage
            if !inboxVouchers.isEmpty {
                Section {
                    ForEach(inboxVouchers) { voucher in
                        inboxRow(voucher)
                    }
                } header: {
                    HStack {
                        Text("Unfiled Inbox")
                        Spacer()
                        Text("\(inboxVouchers.count) unfiled")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Assign vouchers to a trip to build a destination-timezone timeline and share with companions.")
                }
            }

            // Active Trips
            Section("Active & Upcoming") {
                if activeTrips.isEmpty {
                    Button {
                        showingNewTripSheet = true
                    } label: {
                        Label("Create a New Trip", systemImage: "plus.circle.fill")
                    }
                } else {
                    ForEach(activeTrips) { trip in
                        tripRow(trip)
                    }
                }
            }

            // Archived Trips
            if !archivedTrips.isEmpty {
                Section("Archived Trips") {
                    ForEach(archivedTrips) { trip in
                        tripRow(trip)
                    }
                }
            }

            // Subtle Inbox Status Footer when Inbox is clean
            if inboxVouchers.isEmpty {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "tray")
                            .foregroundStyle(.secondary)
                        Text("No unfiled vouchers in Inbox")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Import") {
                            Haptics.light()
                            onTapImport()
                        }
                        .font(.footnote.weight(.semibold))
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - Empty State

    private var emptyTripsState: some View {
        VStack(spacing: 20) {
            Spacer()

            PasslineBrandMark(size: 56)

            VStack(spacing: 6) {
                Text("No Trips Yet")
                    .font(.title3.weight(.bold))
                Text("Each trip organizes vouchers in your destination time zone, or import a ticket from Home to create one automatically.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
            }

            VStack(spacing: 12) {
                Button {
                    Haptics.light()
                    showingNewTripSheet = true
                } label: {
                    Text("New Trip")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                }
                .buttonStyle(.borderedProminent)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                Button {
                    Haptics.success()
                    let demo = SampleDataSeeder.createDemoTrip(in: modelContext)
                    onOpenTrip(demo)
                } label: {
                    Text("Load \"Kansai Rail & Onsen\" Sample Trip")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 40)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Rows

    private func inboxRow(_ voucher: Voucher) -> some View {
        HStack(spacing: 12) {
            Image(systemName: voucher.category.symbolName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(voucher.category.color)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(voucher.category.color.opacity(0.14)))

            VStack(alignment: .leading, spacing: 3) {
                Text(voucher.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(VoucherSnapshot(voucher: voucher).formattedWallClockBadge)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            if !activeTrips.isEmpty {
                Menu {
                    ForEach(activeTrips) { trip in
                        Button(trip.name) {
                            voucher.trip = trip
                            voucher.updatedAt = Date()
                            try? modelContext.save()
                            Haptics.success()
                        }
                    }
                    Divider()
                    Button {
                        pendingAssignVoucher = voucher
                        showingNewTripSheet = true
                    } label: {
                        Label("New Trip & Assign…", systemImage: "plus")
                    }
                } label: {
                    Text("Assign")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Button("New Trip") {
                    pendingAssignVoucher = voucher
                    showingNewTripSheet = true
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Button {
                Haptics.light()
                onPresentFullscreenCode(voucher)
            } label: {
                Image(systemName: voucher.sortedBarcodes.isEmpty ? "number.square" : "qrcode")
                    .font(.body)
                    .foregroundStyle(voucher.category.color)
                    .padding(6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show Fullscreen Code")
        }
        .contentShape(Rectangle())
        .onTapGesture {
            selectedVoucher = voucher
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                modelContext.delete(voucher)
                try? modelContext.save()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func tripRow(_ trip: Trip) -> some View {
        let bounds = trip.inferredDateBounds
        let totalCount = trip.safeVouchers.count
        let remainingCount = trip.safeVouchers.filter { !$0.isUsed && !DestinationClock.isExpired($0) }.count
        let tzAbbr = trip.effectiveTimeZone.abbreviation() ?? ""

        return Button {
            Haptics.light()
            onOpenTrip(trip)
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(hex: trip.accentHex).gradient)
                    .frame(width: 6, height: 42)

                VStack(alignment: .leading, spacing: 4) {
                    Text(trip.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        if !trip.destinationName.isEmpty {
                            Text(trip.destinationName)
                        }
                        if let start = bounds.start {
                            let rangeText = bounds.end.map {
                                $0 == start
                                    ? WallClockDate.shortMonthDay(start)
                                    : "\(WallClockDate.shortMonthDay(start)) – \(WallClockDate.shortMonthDay($0))"
                            } ?? WallClockDate.shortMonthDay(start)
                            if !trip.destinationName.isEmpty {
                                Text("·")
                            }
                            Text(rangeText)
                                .monospacedDigit()
                        }
                        if !tzAbbr.isEmpty {
                            Text("· \(tzAbbr)")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(totalCount) passes")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.primary)
                    if remainingCount > 0 && remainingCount < totalCount {
                        Text("\(remainingCount) left")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(.tertiarySystemFill)))
            }
            .padding(.vertical, 2)
        }
        .contextMenu {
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
            Button {
                trip.isArchived.toggle()
                try? modelContext.save()
            } label: {
                Label(trip.isArchived ? "Unarchive Trip" : "Archive Trip", systemImage: "archivebox")
            }
            Divider()
            Button(role: .destructive) {
                if trip.safeVouchers.isEmpty {
                    modelContext.delete(trip)
                    try? modelContext.save()
                } else {
                    tripPendingDeletion = trip
                }
            } label: {
                Label("Delete Trip", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                if trip.safeVouchers.isEmpty {
                    modelContext.delete(trip)
                    try? modelContext.save()
                } else {
                    tripPendingDeletion = trip
                }
            } label: {
                Label("Delete", systemImage: "trash")
            }
            Button {
                trip.isArchived.toggle()
                try? modelContext.save()
            } label: {
                Label(trip.isArchived ? "Restore" : "Archive", systemImage: "archivebox")
            }
            .tint(.indigo)
        }
    }

    private func exportTripPack(_ trip: Trip) {
        do {
            let data = try TravelPackCodec.exportTrip(trip)
            let url = try TravelPackCodec.writeTemporaryPack(data: data, suggestedName: trip.name)
            exportItem = ExportTripItem(url: url)
        } catch {
            exportErrorMessage = error.localizedDescription
        }
    }
}
