import PasslineCore
import SwiftData
import SwiftUI

/// 3-Second Review & Confirm Sheet before persisting an extracted voucher.
struct VoucherConfirmSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let extractedBundle: ExtractedInputBundle?
    let allTrips: [Trip]
    var onSaved: (Voucher) -> Void

    @State private var draft: ParsedVoucherDraft
    @State private var tripDestinationMode: TripAssignmentMode
    @State private var selectedTripID: UUID?
    @State private var autoTripName: String
    @State private var autoTripDestination: String
    @State private var autoTripTimeZoneID: String
    @State private var isReParsingCloud = false
    @State private var showingNewTripSheet = false
    @State private var showExtraDetails: Bool

    private let aiConfig = AIConfiguration.load()
    private let compliance = StorefrontComplianceMonitor.shared

    enum TripAssignmentMode: Hashable {
        case existingTrip
        case createNewTrip
        case inbox
    }

    init(
        initialDraft: ParsedVoucherDraft,
        extractedBundle: ExtractedInputBundle?,
        defaultTrip: Trip?,
        allTrips: [Trip],
        onSaved: @escaping (Voucher) -> Void
    ) {
        self.extractedBundle = extractedBundle
        self.allTrips = allTrips
        self.onSaved = onSaved
        _draft = State(initialValue: initialDraft)

        let activeTrips = allTrips.filter { !$0.isArchived }
        if let defaultTrip, !defaultTrip.isArchived {
            _tripDestinationMode = State(initialValue: .existingTrip)
            _selectedTripID = State(initialValue: defaultTrip.id)
        } else if let first = activeTrips.first {
            _tripDestinationMode = State(initialValue: .existingTrip)
            _selectedTripID = State(initialValue: first.id)
        } else {
            // Ticket-first onboarding: when user has 0 trips yet, default to auto-creating a trip in 1 tap!
            _tripDestinationMode = State(initialValue: .createNewTrip)
            _selectedTripID = State(initialValue: nil)
        }

        let suggestion = TripSmartSuggester.suggest(from: initialDraft)
        _autoTripName = State(initialValue: suggestion.tripName)
        _autoTripDestination = State(initialValue: suggestion.destination)
        _autoTripTimeZoneID = State(initialValue: suggestion.timeZoneID)

        let hasSecondaryInfo = !initialDraft.confirmationCode.isEmpty
            || !initialDraft.accessPin.isEmpty
            || !initialDraft.seatOrRoomInfo.isEmpty
            || !initialDraft.locationName.isEmpty
            || !initialDraft.address.isEmpty
            || !initialDraft.notes.isEmpty
        _showExtraDetails = State(initialValue: hasSecondaryInfo)
    }

    private var activeTrips: [Trip] {
        allTrips.filter { !$0.isArchived }
    }

    private var canSave: Bool {
        let hasTitle = !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if tripDestinationMode == .createNewTrip {
            return hasTitle && !autoTripName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return hasTitle
    }

    var body: some View {
        NavigationStack {
            Form {
                // Live Compact Preview & Parse Source Banner
                Section {
                    voucherMiniPreview

                    HStack(spacing: 8) {
                        Label(draft.parseSource.displayName, systemImage: "sparkles")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if extractedBundle != nil
                            && compliance.isCloudBYOKAllowed
                            && aiConfig.canUseCloudAI(isChinaMainland: compliance.isChinaMainland) {
                            Button {
                                reparseWithCloud()
                            } label: {
                                if isReParsingCloud {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Label("Re-parse via Cloud", systemImage: "arrow.triangle.2.circlepath")
                                        .font(.caption.weight(.semibold))
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(isReParsingCloud)
                        }
                    }

                    if let warning = draft.parseWarning, !warning.isEmpty {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                // Core Info
                Section("Voucher Details") {
                    TextField("Title (e.g. Arashiyama Onsen / Airport Express)", text: $draft.title)
                        .font(.body.weight(.medium))
                    TextField("Subtitle (guests / train no. / room type, optional)", text: $draft.subtitle)

                    Picker("Category", selection: $draft.category) {
                        ForEach(VoucherCategory.allCases) { cat in
                            Label(cat.displayName, systemImage: cat.symbolName).tag(cat)
                        }
                    }
                    .onChange(of: draft.category) { _, newCat in
                        if newCat == .hotel && draft.timeMode == .exact && draft.endDateString == nil {
                            draft.timeMode = .multiDaySpan
                        }
                    }
                }

                // Zero-friction Trip Assignment
                Section {
                    if activeTrips.isEmpty {
                        Picker("Destination", selection: $tripDestinationMode) {
                            Text("Create New Trip").tag(TripAssignmentMode.createNewTrip)
                            Text("Save to Inbox").tag(TripAssignmentMode.inbox)
                        }
                        .pickerStyle(.segmented)
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))

                        if tripDestinationMode == .createNewTrip {
                            TextField("Trip Name (e.g. Kansai Trip)", text: $autoTripName)
                            TextField("Destination City (optional)", text: $autoTripDestination)
                                .onChange(of: autoTripDestination) { _, newValue in
                                    if let guessed = TripSmartSuggester.guessTimeZone(from: newValue) {
                                        autoTripTimeZoneID = guessed
                                    }
                                }
                            Picker("Destination Time Zone", selection: $autoTripTimeZoneID) {
                                ForEach(PopularTimeZone.presets) { tz in
                                    Text(tz.label).tag(tz.id)
                                }
                                if !PopularTimeZone.presets.contains(where: { $0.id == autoTripTimeZoneID }) {
                                    Text(autoTripTimeZoneID).tag(autoTripTimeZoneID)
                                }
                            }
                        }
                    } else {
                        Picker("Trip", selection: $selectedTripID) {
                            ForEach(activeTrips) { trip in
                                Text(trip.name).tag(Optional(trip.id))
                            }
                            Text("Save to Unfiled Inbox").tag(UUID?.none)
                        }
                        .onChange(of: selectedTripID) { _, newID in
                            tripDestinationMode = newID == nil ? .inbox : .existingTrip
                        }

                        Button {
                            showingNewTripSheet = true
                        } label: {
                            Label("Create New Trip…", systemImage: "plus.circle")
                                .font(.subheadline)
                        }
                    }
                } header: {
                    Text("Trip")
                } footer: {
                    if activeTrips.isEmpty && tripDestinationMode == .createNewTrip {
                        Text("Saving this voucher automatically creates your trip and builds its timeline.")
                    }
                }

                // Native Wall-Clock Date & Time Pickers (Zero manual hyphen/colon typing!)
                Section {
                    Picker("Time Mode", selection: $draft.timeMode) {
                        ForEach(VoucherTimeMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    if draft.timeMode != .flexiblePass {
                        WallClockDatePickerRow(
                            title: draft.timeMode == .multiDaySpan ? String(localized: "Check-in Date") : String(localized: "Date"),
                            dateString: $draft.startDateString,
                            defaultFallbackDate: defaultStartDate
                        )
                    }

                    if draft.timeMode == .exact || draft.timeMode == .multiDaySpan {
                        WallClockTimePickerRow(
                            title: draft.timeMode == .multiDaySpan ? String(localized: "Check-in Time") : String(localized: "Start Time"),
                            timeString: $draft.startTimeString,
                            defaultHour: draft.timeMode == .multiDaySpan ? 15 : 10,
                            defaultMinute: 0
                        )
                    }

                    if draft.timeMode == .multiDaySpan || draft.timeMode == .flexiblePass {
                        WallClockDatePickerRow(
                            title: draft.timeMode == .multiDaySpan ? String(localized: "Check-out Date") : String(localized: "Valid Until"),
                            dateString: $draft.endDateString,
                            defaultFallbackDate: defaultEndDate
                        )
                    }

                    if draft.timeMode == .exact || draft.timeMode == .multiDaySpan {
                        WallClockTimePickerRow(
                            title: draft.timeMode == .multiDaySpan ? String(localized: "Check-out Time") : String(localized: "End Time"),
                            timeString: $draft.endTimeString,
                            defaultHour: draft.timeMode == .multiDaySpan ? 11 : 12,
                            defaultMinute: 0
                        )
                    }
                } header: {
                    Text("Printed Local Time")
                } footer: {
                    Text("Enter the local time printed on your ticket—Passline never shifts times across time zones.")
                }

                // Barcodes Detected
                if !draft.barcodes.isEmpty {
                    Section("Detected \(draft.barcodes.count) Barcodes") {
                        ForEach($draft.barcodes) { $bc in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Label(bc.symbology.displayName, systemImage: "qrcode")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(draft.category.color)
                                    Spacer()
                                    Text(bc.payload)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                TextField("Code label (e.g. Adult 1 / Entry QR)", text: $bc.label)
                                    .font(.subheadline)
                            }
                            .padding(.vertical, 2)
                        }
                        .onDelete { offsets in
                            draft.barcodes.remove(atOffsets: offsets)
                        }
                    }
                }

                // Progressive Disclosure for Confirmation, Location & Notes
                Section {
                    if showExtraDetails {
                        TextField("Confirmation / Booking Number", text: $draft.confirmationCode)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                        TextField("Door PIN / Check-in Code", text: $draft.accessPin)
                            .autocorrectionDisabled()
                        TextField("Seat / Coach / Room", text: $draft.seatOrRoomInfo)
                        TextField("Venue / Location Name", text: $draft.locationName)
                        TextField("Full Address (for Maps navigation)", text: $draft.address)
                        TextField("Entry Instructions / Notes", text: $draft.notes, axis: .vertical)
                            .lineLimit(2...4)
                    } else {
                        Button {
                            withAnimation(.snappy) {
                                showExtraDetails = true
                            }
                        } label: {
                            Label("Add confirmation no., PIN, location, or notes", systemImage: "plus.circle")
                                .font(.subheadline)
                        }
                    }
                } header: {
                    Text("Confirmation, Location & Notes")
                }

                if !draft.attachments.isEmpty {
                    Section("Original Attachments") {
                        ForEach(draft.attachments) { att in
                            Label(
                                att.originalFilename.isEmpty ? att.kind.displayName : att.originalFilename,
                                systemImage: att.kind.symbolName
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Review & Save")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveVoucher()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showingNewTripSheet) {
                TripEditorSheet { trip in
                    selectedTripID = trip.id
                    tripDestinationMode = .existingTrip
                }
            }
        }
    }

    // MARK: - Live Preview Strip

    private var voucherMiniPreview: some View {
        HStack(spacing: 12) {
            Image(systemName: draft.category.symbolName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(draft.category.color.gradient)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? String(localized: "Untitled Voucher") : draft.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(previewTimeBadge)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if !draft.barcodes.isEmpty {
                        Text("· \(draft.barcodes.count) codes")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(draft.category.color)
                    }
                }
            }

            Spacer(minLength: 4)
        }
        .padding(.vertical, 2)
    }

    private var previewTimeBadge: String {
        switch draft.timeMode {
        case .exact:
            let d = draft.startDateString.map { WallClockDate.shortMonthDay($0) }
            let t = draft.startTimeString
            let joined = [d, t].compactMap { $0 }.joined(separator: " ")
            return joined.isEmpty ? VoucherTimeMode.exact.displayName : joined
        case .singleDay:
            if let d = draft.startDateString {
                let shortDate = WallClockDate.shortMonthDay(d)
                return String(localized: "\(shortDate) All Day")
            }
            return VoucherTimeMode.singleDay.displayName
        case .multiDaySpan:
            if let s = draft.startDateString, let e = draft.endDateString {
                return "\(WallClockDate.shortMonthDay(s)) – \(WallClockDate.shortMonthDay(e))"
            }
            return draft.startDateString.map { WallClockDate.shortMonthDay($0) } ?? VoucherTimeMode.multiDaySpan.shortLabel
        case .flexiblePass:
            if let e = draft.endDateString {
                let shortDate = WallClockDate.shortMonthDay(e)
                return String(localized: "Valid until \(shortDate)")
            }
            return VoucherTimeMode.flexiblePass.displayName
        }
    }

    private var defaultStartDate: WallClockDate {
        if let selected = activeTrips.first(where: { $0.id == selectedTripID }),
           let boundStart = WallClockDate.parse(selected.inferredDateBounds.start) {
            return boundStart
        }
        return WallClockDate.today(in: .current)
    }

    private var defaultEndDate: WallClockDate {
        if let start = WallClockDate.parse(draft.startDateString) {
            return start.addingDays(draft.timeMode == .multiDaySpan ? 1 : 3)
        }
        return defaultStartDate.addingDays(2)
    }

    // MARK: - Actions

    private func reparseWithCloud() {
        guard compliance.isCloudBYOKAllowed, let bundle = extractedBundle else { return }
        isReParsingCloud = true
        Task {
            let updated = await VoucherParsingOrchestrator.parse(
                bundle: bundle,
                config: aiConfig,
                forceCloud: true,
                isChinaMainland: compliance.isChinaMainland
            )
            await MainActor.run {
                draft = updated
                isReParsingCloud = false
                if !updated.confirmationCode.isEmpty || !updated.locationName.isEmpty || !updated.accessPin.isEmpty {
                    showExtraDetails = true
                }
            }
        }
    }

    private func saveVoucher() {
        let targetTrip: Trip?
        switch tripDestinationMode {
        case .existingTrip:
            targetTrip = allTrips.first { $0.id == selectedTripID }
        case .createNewTrip:
            let trimmedTripName = autoTripName.trimmingCharacters(in: .whitespacesAndNewlines)
            let newTrip = Trip(
                name: trimmedTripName.isEmpty ? String(localized: "My Trip") : trimmedTripName,
                destinationName: autoTripDestination.trimmingCharacters(in: .whitespacesAndNewlines),
                timeZoneIdentifier: autoTripTimeZoneID,
                accentHex: TripAccent.ocean.rawValue
            )
            modelContext.insert(newTrip)
            targetTrip = newTrip
        case .inbox:
            targetTrip = nil
        }

        let voucher = Voucher(
            trip: targetTrip,
            category: draft.category,
            title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            subtitle: draft.subtitle.trimmingCharacters(in: .whitespacesAndNewlines),
            providerName: draft.providerName.trimmingCharacters(in: .whitespacesAndNewlines),
            timeMode: draft.timeMode,
            startDateString: WallClockDate.parse(draft.startDateString)?.isoString ?? draft.startDateString,
            startTimeString: WallClockTime.parse(draft.startTimeString)?.formatted ?? draft.startTimeString,
            endDateString: WallClockDate.parse(draft.endDateString)?.isoString ?? draft.endDateString,
            endTimeString: WallClockTime.parse(draft.endTimeString)?.formatted ?? draft.endTimeString,
            confirmationCode: draft.confirmationCode.trimmingCharacters(in: .whitespacesAndNewlines),
            accessPin: draft.accessPin.trimmingCharacters(in: .whitespacesAndNewlines),
            seatOrRoomInfo: draft.seatOrRoomInfo.trimmingCharacters(in: .whitespacesAndNewlines),
            locationName: draft.locationName.trimmingCharacters(in: .whitespacesAndNewlines),
            address: draft.address.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: draft.latitude,
            longitude: draft.longitude,
            sourceURL: draft.sourceURL.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        modelContext.insert(voucher)

        for (index, bc) in draft.barcodes.enumerated() {
            let model = VoucherBarcode(
                voucher: voucher,
                sortOrder: index,
                label: bc.label,
                payload: bc.payload,
                symbology: bc.symbology,
                croppedImageData: bc.croppedImageData
            )
            modelContext.insert(model)
        }

        for (index, att) in draft.attachments.enumerated() {
            let model = VoucherAttachment(
                voucher: voucher,
                sortOrder: index,
                kind: att.kind,
                originalFilename: att.originalFilename,
                fileData: att.fileData,
                rawText: att.rawText
            )
            modelContext.insert(model)
        }

        targetTrip?.updatedAt = Date()
        try? modelContext.save()
        Haptics.success()
        onSaved(voucher)
        dismiss()
    }
}

// MARK: - Reusable Native Wall-Clock Date & Time Pickers (Zero TimeZone Drift)

/// Bridges a pure wall-clock `"YYYY-MM-DD"` string to a native iOS `DatePicker` with optional add/clear UX.
struct WallClockDatePickerRow: View {
    let title: String
    @Binding var dateString: String?
    var defaultFallbackDate: WallClockDate = WallClockDate.today(in: .current)

    private var parsedDate: WallClockDate? {
        WallClockDate.parse(dateString)
    }

    var body: some View {
        HStack {
            Text(title)
                .foregroundStyle(.primary)
            Spacer()
            if let current = parsedDate {
                DatePicker(
                    title,
                    selection: Binding(
                        get: { Self.toLocalDate(current) },
                        set: { newDate in
                            dateString = Self.fromLocalDate(newDate).isoString
                        }
                    ),
                    displayedComponents: [.date]
                )
                .labelsHidden()

                Button {
                    Haptics.light()
                    dateString = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear \(title)")
            } else {
                Button {
                    Haptics.light()
                    dateString = defaultFallbackDate.isoString
                } label: {
                    Text("Select Date")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.accentColor.opacity(0.1))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private static func toLocalDate(_ wcd: WallClockDate) -> Date {
        let cal = Calendar.current
        let comps = DateComponents(year: wcd.year, month: wcd.month, day: wcd.day, hour: 12, minute: 0)
        return cal.date(from: comps) ?? Date()
    }

    private static func fromLocalDate(_ date: Date) -> WallClockDate {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return WallClockDate(
            year: comps.year ?? 2026,
            month: comps.month ?? 1,
            day: comps.day ?? 1
        )
    }
}

/// Bridges a pure wall-clock `"HH:mm"` string to a native iOS `.hourAndMinute` `DatePicker` with optional add/clear UX.
struct WallClockTimePickerRow: View {
    let title: String
    @Binding var timeString: String?
    var defaultHour: Int = 10
    var defaultMinute: Int = 0

    private var parsedTime: WallClockTime? {
        WallClockTime.parse(timeString)
    }

    var body: some View {
        HStack {
            Text(title)
                .foregroundStyle(.primary)
            Spacer()
            if let current = parsedTime {
                DatePicker(
                    title,
                    selection: Binding(
                        get: { Self.toLocalTimeDate(current) },
                        set: { newDate in
                            timeString = Self.fromLocalTimeDate(newDate).formatted
                        }
                    ),
                    displayedComponents: [.hourAndMinute]
                )
                .labelsHidden()

                Button {
                    Haptics.light()
                    timeString = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear \(title)")
            } else {
                Button {
                    Haptics.light()
                    timeString = WallClockTime(hour: defaultHour, minute: defaultMinute).formatted
                } label: {
                    Text("Select Time")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.accentColor.opacity(0.1))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private static func toLocalTimeDate(_ wct: WallClockTime) -> Date {
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: Date())
        comps.hour = wct.hour
        comps.minute = wct.minute
        return cal.date(from: comps) ?? Date()
    }

    private static func fromLocalTimeDate(_ date: Date) -> WallClockTime {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return WallClockTime(hour: comps.hour ?? 10, minute: comps.minute ?? 0)
    }
}

// MARK: - Smart Trip & TimeZone Suggester

enum TripSmartSuggester {
    struct Suggestion {
        let tripName: String
        let destination: String
        let timeZoneID: String
    }

    private struct KeywordRule: Sendable {
        let keywords: [String]
        let destination: @Sendable () -> String
        let tripLabel: @Sendable () -> String
        let tz: String
    }

    private static let keywordRules: [KeywordRule] = [
        .init(keywords: ["东京", "東京", "tokyo", "shinjuku", "shibuya", "haneda", "narita"], destination: { String(localized: "Tokyo") }, tripLabel: { String(localized: "Tokyo Trip") }, tz: "Asia/Tokyo"),
        .init(keywords: ["京都", "大阪", "关西", "関西", "奈良", "神户", "kyoto", "osaka", "kansai", "haruka", "岚山"], destination: { String(localized: "Osaka · Kyoto") }, tripLabel: { String(localized: "Kansai Trip") }, tz: "Asia/Tokyo"),
        .init(keywords: ["北海道", "札幌", "冲绳", "福冈", "名古屋", "日本", "japan", "jr ", "shinkansen"], destination: { String(localized: "Japan") }, tripLabel: { String(localized: "Japan Trip") }, tz: "Asia/Tokyo"),
        .init(keywords: ["首尔", "釜山", "济州", "韩国", "seoul", "busan", "korea", "incheon"], destination: { String(localized: "Seoul") }, tripLabel: { String(localized: "South Korea Trip") }, tz: "Asia/Seoul"),
        .init(keywords: ["曼谷", "清迈", "普吉", "泰国", "bangkok", "phuket", "thailand"], destination: { String(localized: "Thailand") }, tripLabel: { String(localized: "Thailand Trip") }, tz: "Asia/Bangkok"),
        .init(keywords: ["新加坡", "吉隆坡", "马来西亚", "singapore", "kuala lumpur"], destination: { String(localized: "Singapore") }, tripLabel: { String(localized: "Singapore & Malaysia Trip") }, tz: "Asia/Singapore"),
        .init(keywords: ["巴黎", "罗马", "米兰", "佛罗伦萨", "瑞士", "苏黎世", "柏林", "慕尼黑", "巴塞罗那", "阿姆斯特丹", "paris", "rome", "zurich", "berlin", "europe"], destination: { String(localized: "Europe") }, tripLabel: { String(localized: "Europe Trip") }, tz: "Europe/Paris"),
        .init(keywords: ["伦敦", "爱丁堡", "英国", "london", "heathrow", "edinburgh"], destination: { String(localized: "London") }, tripLabel: { String(localized: "UK Trip") }, tz: "Europe/London"),
        .init(keywords: ["伊斯坦布尔", "土耳其", "istanbul", "turkey"], destination: { String(localized: "Istanbul") }, tripLabel: { String(localized: "Türkiye Trip") }, tz: "Europe/Istanbul"),
        .init(keywords: ["悉尼", "墨尔本", "澳洲", "澳大利亚", "sydney", "melbourne"], destination: { String(localized: "Australia") }, tripLabel: { String(localized: "Australia Trip") }, tz: "Australia/Sydney"),
        .init(keywords: ["奥克兰", "皇后镇", "新西兰", "auckland", "queenstown"], destination: { String(localized: "New Zealand") }, tripLabel: { String(localized: "New Zealand Trip") }, tz: "Pacific/Auckland"),
        .init(keywords: ["洛杉矶", "旧金山", "西雅图", "加州", "los angeles", "san francisco"], destination: { String(localized: "US West Coast") }, tripLabel: { String(localized: "US West Trip") }, tz: "America/Los_Angeles"),
        .init(keywords: ["纽约", "波士顿", "多伦多", "new york", "toronto"], destination: { String(localized: "US East Coast") }, tripLabel: { String(localized: "US East Trip") }, tz: "America/New_York"),
        .init(keywords: ["冰岛", "雷克雅未克", "iceland", "reykjavik"], destination: { String(localized: "Iceland") }, tripLabel: { String(localized: "Iceland Trip") }, tz: "Atlantic/Reykjavik"),
        .init(keywords: ["香港", "澳门", "台北", "上海", "北京", "成都", "深圳", "hong kong", "taipei"], destination: { String(localized: "China") }, tripLabel: { String(localized: "My Trip") }, tz: "Asia/Shanghai")
    ]

    static func guessTimeZone(from text: String) -> String? {
        let lower = text.lowercased()
        for rule in keywordRules where rule.keywords.contains(where: { lower.contains($0) }) {
            return rule.tz
        }
        return nil
    }

    static func suggest(from draft: ParsedVoucherDraft) -> Suggestion {
        let combined = [draft.title, draft.subtitle, draft.locationName, draft.address, draft.providerName]
            .joined(separator: " ")
            .lowercased()

        for rule in keywordRules where rule.keywords.contains(where: { combined.contains($0) }) {
            return Suggestion(tripName: rule.tripLabel(), destination: rule.destination(), timeZoneID: rule.tz)
        }

        let currentTZ = TimeZone.current.identifier
        let matchedPreset = PopularTimeZone.presets.first { $0.id == currentTZ }?.id ?? "Asia/Tokyo"
        if let start = WallClockDate.parse(draft.startDateString) {
            let month = start.month
            return Suggestion(tripName: String(localized: "Month \(month) Trip"), destination: "", timeZoneID: matchedPreset)
        }
        return Suggestion(tripName: String(localized: "My Trip"), destination: "", timeZoneID: matchedPreset)
    }
}
