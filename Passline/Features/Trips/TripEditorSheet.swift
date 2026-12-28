import PasslineCore
import SwiftData
import SwiftUI

struct TripEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let existingTrip: Trip?
    var onSaved: ((Trip) -> Void)?

    @State private var name: String = ""
    @State private var destinationName: String = ""
    @State private var timeZoneIdentifier: String = "Asia/Tokyo"
    @State private var didManuallyPickTimeZone = false
    @State private var startDateString: String?
    @State private var endDateString: String?
    @State private var accentHex: String = TripAccent.ocean.rawValue

    init(existingTrip: Trip? = nil, onSaved: ((Trip) -> Void)? = nil) {
        self.existingTrip = existingTrip
        self.onSaved = onSaved
    }

    private var selectedAccentName: String {
        TripAccent(rawValue: accentHex)?.displayName ?? ""
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Trip Details") {
                    TextField("Trip Name (e.g. Kansai Rail & Onsen)", text: $name)
                        .font(.body.weight(.medium))
                    TextField("Destination (e.g. Osaka · Kyoto)", text: $destinationName)
                        .onChange(of: destinationName) { _, newValue in
                            guard !didManuallyPickTimeZone else { return }
                            if let guessed = TripSmartSuggester.guessTimeZone(from: newValue) {
                                timeZoneIdentifier = guessed
                            }
                        }
                }

                Section {
                    Picker("Destination Time Zone", selection: Binding(
                        get: { timeZoneIdentifier },
                        set: { newVal in
                            didManuallyPickTimeZone = true
                            timeZoneIdentifier = newVal
                        }
                    )) {
                        ForEach(PopularTimeZone.presets) { tz in
                            Text(tz.label).tag(tz.id)
                        }
                        if !PopularTimeZone.presets.contains(where: { $0.id == timeZoneIdentifier }) {
                            Text(timeZoneIdentifier).tag(timeZoneIdentifier)
                        }
                    }
                } header: {
                    Text("Destination Time Zone")
                } footer: {
                    Text("Vouchers always display their printed local time. This time zone is used for accurate \"Today\", countdowns, expiration, and Live Activities.")
                }

                Section {
                    WallClockDatePickerRow(
                        title: String(localized: "Start Date"),
                        dateString: $startDateString
                    )
                    WallClockDatePickerRow(
                        title: String(localized: "End Date"),
                        dateString: $endDateString,
                        defaultFallbackDate: WallClockDate.parse(startDateString)?.addingDays(3) ?? WallClockDate.today(in: .current).addingDays(3)
                    )
                } header: {
                    Text("Date Range (Optional)")
                } footer: {
                    Text("Optional—Passline automatically infers your trip dates from imported vouchers.")
                }

                Section {
                    HStack(spacing: 14) {
                        ForEach(TripAccent.allCases) { accent in
                            let isSelected = accentHex == accent.rawValue
                            Button {
                                Haptics.light()
                                accentHex = accent.rawValue
                            } label: {
                                Circle()
                                    .fill(Color(hex: accent.rawValue).gradient)
                                    .frame(width: 32, height: 32)
                                    .overlay {
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .font(.caption.bold())
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .overlay {
                                        if isSelected {
                                            Circle()
                                                .strokeBorder(Color(hex: accent.rawValue).opacity(0.45), lineWidth: 3)
                                                .padding(-4)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(accent.displayName)
                        }
                    }
                    .padding(.vertical, 6)
                } header: {
                    HStack {
                        Text("Accent Color")
                        Spacer()
                        if !selectedAccentName.isEmpty {
                            Text(selectedAccentName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(existingTrip == nil ? "New Trip" : "Edit Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let trip = existingTrip {
                    name = trip.name
                    destinationName = trip.destinationName
                    timeZoneIdentifier = trip.timeZoneIdentifier
                    startDateString = trip.startDateString
                    endDateString = trip.endDateString
                    accentHex = trip.accentHex
                    didManuallyPickTimeZone = true
                }
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let target: Trip
        if let existingTrip {
            existingTrip.name = trimmedName
            existingTrip.destinationName = destinationName.trimmingCharacters(in: .whitespacesAndNewlines)
            existingTrip.timeZoneIdentifier = timeZoneIdentifier
            existingTrip.startDateString = WallClockDate.parse(startDateString)?.isoString
            existingTrip.endDateString = WallClockDate.parse(endDateString)?.isoString
            existingTrip.accentHex = accentHex
            existingTrip.updatedAt = Date()
            target = existingTrip
        } else {
            let newTrip = Trip(
                name: trimmedName,
                destinationName: destinationName.trimmingCharacters(in: .whitespacesAndNewlines),
                timeZoneIdentifier: timeZoneIdentifier,
                startDateString: WallClockDate.parse(startDateString)?.isoString,
                endDateString: WallClockDate.parse(endDateString)?.isoString,
                accentHex: accentHex
            )
            modelContext.insert(newTrip)
            target = newTrip
        }
        try? modelContext.save()
        Haptics.success()
        onSaved?(target)
        dismiss()
    }
}
