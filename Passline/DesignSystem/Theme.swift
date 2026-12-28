import PasslineCore
import SwiftUI
import UIKit

// MARK: - Brand Palette & Semantic Surface Tokens

public enum PasslinePalette {
    /// Deep aerospace navy used for brand emblem backdrop & rich dark accents.
    public static let midnight = Color(hex: "#0C1A3B")
    /// Luminous sapphire blue bridging midnight and accent.
    public static let sapphire = Color(hex: "#1B46A8")
    /// Primary brand cobalt matching Assets/AccentColor (#2E75F2).
    public static let cobalt = Color(hex: "#2E75F2")
    /// Crisp sky highlight for timeline rail and subtle specular accents.
    public static let sky = Color(hex: "#38BDF8")
    /// Warm amber accent echoing onsen / sunset pass layer.
    public static let amber = Color(hex: "#F59E0B")
    /// Fresh emerald accent echoing ticket / transit pass layer.
    public static let emerald = Color(hex: "#10B981")
    /// Deep indigo accent echoing hotel stay pass layer.
    public static let indigo = Color(hex: "#6366F1")

    public static var brandGradient: LinearGradient {
        LinearGradient(
            colors: [midnight, sapphire, cobalt],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    public static var railGradient: LinearGradient {
        LinearGradient(
            colors: [cobalt, sky],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (46, 117, 242)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}

extension VoucherCategory {
    var color: Color {
        Color(hex: accentHex)
    }

    /// Adaptive subtle tint surface for category pills and highlights.
    func subtleTint(for colorScheme: ColorScheme) -> Color {
        color.opacity(colorScheme == .dark ? 0.18 : 0.11)
    }
}

// MARK: - Tactile Haptics

enum Haptics {
    @MainActor
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @MainActor
    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    @MainActor
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    @MainActor
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - Maps Deep-Linking

enum MapNavigationProvider: String, CaseIterable, Equatable, Sendable {
    case appleMaps
    case amap
    case googleMaps
}

enum MapsNavigator {
    static func availableProviders(
        isChinaMainland: Bool = StorefrontCompliance.isChinaMainland
    ) -> [MapNavigationProvider] {
        isChinaMainland ? [.appleMaps, .amap] : [.appleMaps, .googleMaps]
    }

    @MainActor
    static var hasGoogleMaps: Bool {
        guard let url = URL(string: "comgooglemaps://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    @MainActor
    static var hasAmap: Bool {
        guard let url = URL(string: "iosamap://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    static func appleMapsURL(name: String, address: String, latitude: Double?, longitude: Double?) -> URL? {
        let query = [name, address].filter { !$0.isEmpty }.joined(separator: " ")
        var components = URLComponents(string: "https://maps.apple.com/")!
        var items: [URLQueryItem] = []
        if let lat = latitude, let lon = longitude {
            items.append(.init(name: "ll", value: "\(lat),\(lon)"))
            if !name.isEmpty {
                items.append(.init(name: "q", value: name))
            }
        } else {
            items.append(.init(name: "q", value: query))
        }
        components.queryItems = items
        return components.url
    }

    static func amapAppURL(name: String, address: String, latitude: Double?, longitude: Double?) -> URL? {
        if let lat = latitude, let lon = longitude {
            let poiName = !name.isEmpty ? name : address
            var components = URLComponents()
            components.scheme = "iosamap"
            components.host = "viewMap"
            components.queryItems = [
                .init(name: "sourceApplication", value: "Passline"),
                .init(name: "poiname", value: poiName),
                .init(name: "lat", value: String(lat)),
                .init(name: "lon", value: String(lon)),
                .init(name: "dev", value: "0")
            ]
            return components.url
        } else {
            let query = [name, address].filter { !$0.isEmpty }.joined(separator: " ")
            var components = URLComponents()
            components.scheme = "iosamap"
            components.host = "poi"
            components.queryItems = [
                .init(name: "sourceApplication", value: "Passline"),
                .init(name: "name", value: query)
            ]
            return components.url
        }
    }

    static func amapWebURL(name: String, address: String, latitude: Double?, longitude: Double?) -> URL? {
        if let lat = latitude, let lon = longitude {
            let poiName = !name.isEmpty ? name : address
            var components = URLComponents(string: "https://uri.amap.com/marker")!
            components.queryItems = [
                .init(name: "position", value: "\(lon),\(lat)"),
                .init(name: "name", value: poiName)
            ]
            return components.url
        } else {
            let query = [name, address].filter { !$0.isEmpty }.joined(separator: " ")
            var components = URLComponents(string: "https://uri.amap.com/search")!
            components.queryItems = [
                .init(name: "keyword", value: query)
            ]
            return components.url
        }
    }

    static func amapURL(
        name: String,
        address: String,
        latitude: Double?,
        longitude: Double?,
        isAmapInstalled: Bool
    ) -> URL? {
        if isAmapInstalled {
            return amapAppURL(name: name, address: address, latitude: latitude, longitude: longitude)
        }
        return amapWebURL(name: name, address: address, latitude: latitude, longitude: longitude)
    }

    @MainActor
    static func openAppleMaps(name: String, address: String, latitude: Double?, longitude: Double?) {
        if let url = appleMapsURL(name: name, address: address, latitude: latitude, longitude: longitude) {
            UIApplication.shared.open(url)
        }
    }

    @MainActor
    static func openAmap(name: String, address: String, latitude: Double?, longitude: Double?) {
        if let url = amapURL(
            name: name,
            address: address,
            latitude: latitude,
            longitude: longitude,
            isAmapInstalled: hasAmap
        ) {
            UIApplication.shared.open(url)
        }
    }

    @MainActor
    static func openGoogleMaps(name: String, address: String, latitude: Double?, longitude: Double?) {
        let query = [name, address].filter { !$0.isEmpty }.joined(separator: " ")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if hasGoogleMaps {
            let urlString: String
            if let lat = latitude, let lon = longitude {
                urlString = "comgooglemaps://?q=\(lat),\(lon)&center=\(lat),\(lon)"
            } else {
                urlString = "comgooglemaps://?q=\(encoded)"
            }
            if let url = URL(string: urlString) {
                UIApplication.shared.open(url)
                return
            }
        }
        if let webURL = URL(string: "https://www.google.com/maps/search/?api=1&query=\(encoded)") {
            UIApplication.shared.open(webURL)
        }
    }
}

// MARK: - Refined Adaptive Card Surface (Light & Dark Mode Balanced)

struct PasslineCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    var cornerRadius: CGFloat = 18
    var tint: Color? = nil
    var elevated: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .background {
                ZStack {
                    shape.fill(Color(.secondarySystemGroupedBackground))
                    if let tint {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    tint.opacity(colorScheme == .dark ? 0.14 : 0.065),
                                    tint.opacity(colorScheme == .dark ? 0.04 : 0.015)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .overlay {
                shape.strokeBorder(borderStyle, lineWidth: colorScheme == .dark ? 0.75 : 0.6)
            }
            .shadow(
                color: shadowColor,
                radius: elevated ? (colorScheme == .dark ? 16 : 14) : (colorScheme == .dark ? 8 : 6),
                x: 0,
                y: elevated ? 6 : 2
            )
    }

    private var borderStyle: AnyShapeStyle {
        if let tint {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        tint.opacity(colorScheme == .dark ? 0.38 : 0.24),
                        tint.opacity(colorScheme == .dark ? 0.14 : 0.09)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }

        if colorScheme == .dark {
            // Subtle top-lit specular edge characteristic of Apple Wallet / Flighty dark cards
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.13),
                        Color.white.opacity(0.03)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        } else {
            return AnyShapeStyle(Color.black.opacity(0.055))
        }
    }

    private var shadowColor: Color {
        if colorScheme == .dark {
            return Color.black.opacity(elevated ? 0.42 : 0.24)
        } else {
            return Color.black.opacity(elevated ? 0.08 : 0.04)
        }
    }
}

extension View {
    func passlineCard(
        cornerRadius: CGFloat = 18,
        tint: Color? = nil,
        elevated: Bool = false
    ) -> some View {
        modifier(PasslineCardModifier(cornerRadius: cornerRadius, tint: tint, elevated: elevated))
    }
}
