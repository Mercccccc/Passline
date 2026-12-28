import ActivityKit
import PasslineCore
import SwiftUI
import WidgetKit

struct VoucherLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PasslineVoucherActivityAttributes.self) { context in
            // Lock Screen / Banner Live Activity
            HStack(spacing: 14) {
                Image(systemName: context.attributes.category.symbolName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(accentColor(context.attributes.category.accentHex).gradient)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(context.attributes.title)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(1)
                    }
                    HStack(spacing: 8) {
                        Text(context.attributes.wallClockTimeText)
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(accentColor(context.attributes.category.accentHex))
                        if !context.attributes.seatOrRoomInfo.isEmpty {
                            Text("· \(context.attributes.seatOrRoomInfo)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    if !context.attributes.locationName.isEmpty {
                        Text(context.attributes.locationName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                VStack(alignment: .trailing, spacing: 4) {
                    Text(context.state.statusText)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(accentColor(context.attributes.category.accentHex)))

                    Label("Tap for QR", systemImage: "qrcode")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .widgetURL(context.attributes.deepLinkURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: context.attributes.category.symbolName)
                            .foregroundStyle(accentColor(context.attributes.category.accentHex))
                        Text(context.attributes.category.shortName)
                            .font(.caption.weight(.semibold))
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.attributes.wallClockTimeText)
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(accentColor(context.attributes.category.accentHex))
                }

                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(context.attributes.title)
                                .font(.subheadline.weight(.bold))
                                .lineLimit(1)
                            Text([context.attributes.seatOrRoomInfo, context.attributes.confirmationCode].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Label("Show QR", systemImage: "qrcode")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(accentColor(context.attributes.category.accentHex)))
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: context.attributes.category.symbolName)
                    .foregroundStyle(accentColor(context.attributes.category.accentHex))
            } compactTrailing: {
                Text(context.attributes.wallClockTimeText)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .lineLimit(1)
            } minimal: {
                Image(systemName: context.attributes.category.symbolName)
                    .foregroundStyle(accentColor(context.attributes.category.accentHex))
            }
            .widgetURL(context.attributes.deepLinkURL)
        }
    }

    private func accentColor(_ hex: String) -> Color {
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
