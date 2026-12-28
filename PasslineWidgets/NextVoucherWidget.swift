import PasslineCore
import SwiftUI
import WidgetKit

struct NextVoucherEntry: TimelineEntry {
    let date: Date
    let tripName: String?
    let upcoming: [VoucherSnapshot]
}

struct NextVoucherProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextVoucherEntry {
        NextVoucherEntry(
            date: Date(),
            tripName: String(localized: "Kansai Rail & Onsen Trip"),
            upcoming: [Self.sampleSnapshot]
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (NextVoucherEntry) -> Void) {
        if let payload = PasslineModelContainerFactory.loadWidgetPayload(), !payload.upcoming.isEmpty {
            completion(NextVoucherEntry(date: Date(), tripName: payload.activeTripName, upcoming: payload.upcoming))
        } else {
            completion(placeholder(in: context))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextVoucherEntry>) -> Void) {
        let payload = PasslineModelContainerFactory.loadWidgetPayload()
        let entry = NextVoucherEntry(
            date: Date(),
            tripName: payload?.activeTripName,
            upcoming: payload?.upcoming ?? []
        )
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private static var sampleSnapshot: VoucherSnapshot {
        VoucherSnapshot(
            id: UUID(),
            tripName: String(localized: "Kansai Rail & Onsen Trip"),
            title: String(localized: "Arashiyama Private Open-Air Onsen"),
            subtitle: String(localized: "60-min Private Bath"),
            category: .onsen,
            timeMode: .exact,
            startDateString: "2026-05-02",
            startTimeString: "17:30",
            endDateString: "2026-05-02",
            endTimeString: "19:30",
            timeZoneIdentifier: "Asia/Tokyo",
            confirmationCode: "ONS-7731092",
            accessPin: "",
            seatOrRoomInfo: String(localized: "Private Bath #3"),
            locationName: String(localized: "South of Togetsukyo Bridge"),
            barcodeCount: 2,
            isUsed: false
        )
    }
}

struct NextVoucherWidget: Widget {
    let kind = "NextVoucherWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NextVoucherProvider()) { entry in
            NextVoucherWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Up Next Travel Voucher")
        .description("See your next ticket, rail pass, or hotel confirmation at a glance and tap straight to its QR code.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryRectangular,
            .accessoryCircular
        ])
    }
}

private struct NextVoucherWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextVoucherEntry

    private var primary: VoucherSnapshot? { entry.upcoming.first }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                accessoryCircularView
            case .accessoryRectangular:
                accessoryRectangularView
            case .systemMedium:
                mediumWidgetView
            default:
                smallWidgetView
            }
        }
        .widgetURL(primary?.deepLinkURL)
    }

    private var smallWidgetView: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let item = primary {
                HStack {
                    Image(systemName: item.category.symbolName)
                        .font(.caption.bold())
                        .foregroundStyle(widgetColor(item.category.accentHex))
                    Spacer()
                    Image(systemName: item.barcodeCount > 0 ? "qrcode" : "number.square")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                Text(item.title)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(2)

                Text(item.formattedWallClockBadge)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(widgetColor(item.category.accentHex))

                if !item.seatOrRoomInfo.isEmpty {
                    Text(item.seatOrRoomInfo)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Image(systemName: "ticket.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("No Upcoming Vouchers")
                    .font(.subheadline.weight(.semibold))
                Text("Open Passline to import")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var mediumWidgetView: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let item = primary {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Image(systemName: item.category.symbolName)
                                .foregroundStyle(widgetColor(item.category.accentHex))
                            Text(entry.tripName ?? item.tripName)
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption2.weight(.semibold))

                        Text(item.title)
                            .font(.headline)
                            .lineLimit(1)

                        HStack(spacing: 8) {
                            Text(item.formattedWallClockBadge)
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(widgetColor(item.category.accentHex))
                            if !item.locationName.isEmpty {
                                Text("· \(item.locationName)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer()

                    VStack(spacing: 3) {
                        Image(systemName: item.barcodeCount > 0 ? "qrcode" : "number.square.fill")
                            .font(.title3.weight(.semibold))
                        Text("Show QR")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(widgetColor(item.category.accentHex).gradient)
                    )
                }

                if entry.upcoming.count > 1 {
                    Divider()
                    let next = entry.upcoming[1]
                    HStack(spacing: 6) {
                        Text("Next")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(next.title)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Spacer()
                        Text(next.formattedWallClockBadge)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "ticket.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Passline")
                            .font(.headline)
                        Text("Import tickets, rail passes, or hotel confirmations to see your next voucher here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var accessoryRectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let item = primary {
                HStack(spacing: 4) {
                    Image(systemName: item.category.symbolName)
                    Text(item.formattedWallClockBadge)
                        .monospacedDigit()
                }
                .font(.caption2.weight(.bold))
                Text(item.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                if !item.confirmationCode.isEmpty {
                    Text("#\(item.confirmationCode)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Text("Passline")
                    .font(.caption.bold())
                Text("No upcoming passes")
                    .font(.caption2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accessoryCircularView: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let item = primary {
                VStack(spacing: 1) {
                    Image(systemName: item.category.symbolName)
                        .font(.caption.bold())
                    Text(item.startTimeString ?? item.category.shortName)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                }
            } else {
                Image(systemName: "qrcode")
                    .font(.title3)
            }
        }
    }

    private func widgetColor(_ hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        return Color(
            red: Double((int >> 16) & 0xFF) / 255.0,
            green: Double((int >> 8) & 0xFF) / 255.0,
            blue: Double(int & 0xFF) / 255.0
        )
    }
}
