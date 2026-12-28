import SwiftUI

// MARK: - Precision Notched Travel Pass Shape

/// A geometric boarding-pass / voucher silhouette with precision semicircular perforation notches
/// along the left and right edges.
public struct PassTicketShape: InsettableShape {
    public var cornerRadius: CGFloat
    public var notchRadius: CGFloat
    /// Vertical ratio (0...1) from the top edge where the side notches sit.
    public var notchPosition: CGFloat
    private var insetAmount: CGFloat = 0

    public init(
        cornerRadius: CGFloat = 12,
        notchRadius: CGFloat = 5,
        notchPosition: CGFloat = 0.64
    ) {
        self.cornerRadius = cornerRadius
        self.notchRadius = notchRadius
        self.notchPosition = notchPosition
    }

    public func inset(by amount: CGFloat) -> some InsettableShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rawRect: CGRect) -> Path {
        let rect = rawRect.insetBy(dx: insetAmount, dy: insetAmount)
        guard rect.width > 0, rect.height > 0 else { return Path() }
        let r = max(0, min(cornerRadius - insetAmount, min(rect.width, rect.height) * 0.35))
        let nY = rect.minY + rect.height * notchPosition
        let maxNotch = min((nY - rect.minY - r) * 0.85, (rect.maxY - nY - r) * 0.85)
        let nr = max(0, min(notchRadius + insetAmount, maxNotch))

        var path = Path()
        // Top-left corner start
        path.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        // Top edge
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        // Top-right corner
        path.addArc(
            center: CGPoint(x: rect.maxX - r, y: rect.minY + r),
            radius: r,
            startAngle: .degrees(-90),
            endAngle: .degrees(0),
            clockwise: false
        )
        // Right edge down to notch
        path.addLine(to: CGPoint(x: rect.maxX, y: nY - nr))
        // Right inward semicircular perforation notch
        if nr > 0 {
            path.addArc(
                center: CGPoint(x: rect.maxX, y: nY),
                radius: nr,
                startAngle: .degrees(-90),
                endAngle: .degrees(90),
                clockwise: true
            )
        }
        // Right edge to bottom-right corner
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addArc(
            center: CGPoint(x: rect.maxX - r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        // Bottom edge
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        // Bottom-left corner
        path.addArc(
            center: CGPoint(x: rect.minX + r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        // Left edge up to notch
        path.addLine(to: CGPoint(x: rect.minX, y: nY + nr))
        // Left inward semicircular perforation notch
        if nr > 0 {
            path.addArc(
                center: CGPoint(x: rect.minX, y: nY),
                radius: nr,
                startAngle: .degrees(90),
                endAngle: .degrees(-90),
                clockwise: true
            )
        }
        // Left edge to top-left corner
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addArc(
            center: CGPoint(x: rect.minX + r, y: rect.minY + r),
            radius: r,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}

// MARK: - Bespoke Passline Brand Mark

/// Passline's bespoke geometric emblem: layered travel passes (amber + emerald peeking behind
/// a crisp notched porcelain boarding pass) anchored by Passline's signature vertical timeline rail
/// and minimalist barcode stub, framed inside an aerospace sapphire squircle.
public struct PasslineBrandMark: View {
    public let size: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    public init(size: CGFloat = 64) {
        self.size = size
    }

    public var body: some View {
        let squircle = RoundedRectangle(cornerRadius: size * 0.235, style: .continuous)

        ZStack {
            // 1. Deep aerospace sapphire backdrop
            squircle
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: "#091533"),
                            Color(hex: "#163B8E"),
                            Color(hex: "#286BF0")
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // 2. Subtle top-left specular bloom + bottom-right azure bounce
            squircle
                .fill(
                    RadialGradient(
                        colors: [
                            Color(hex: "#60A5FA").opacity(0.34),
                            Color(hex: "#38BDF8").opacity(0.08),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.20, y: 0.12),
                        startRadius: 0,
                        endRadius: size * 0.72
                    )
                )

            squircle
                .fill(
                    RadialGradient(
                        colors: [
                            Color(hex: "#38BDF8").opacity(0.18),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.88, y: 0.90),
                        startRadius: 0,
                        endRadius: size * 0.56
                    )
                )

            // 3. Layered stacked travel passes + front notched pass
            brandPassComposition

            // 4. Precision glass inner rim highlight
            squircle
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.34),
                            Color.white.opacity(0.08),
                            Color.white.opacity(0.03)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: max(0.75, size * 0.016)
                )
        }
        .frame(width: size, height: size)
        .shadow(
            color: Color(hex: "#0C2154").opacity(colorScheme == .dark ? 0.50 : 0.24),
            radius: size * 0.14,
            x: 0,
            y: size * 0.06
        )
        .accessibilityLabel("Passline")
    }

    private var brandPassComposition: some View {
        let inner = size * 0.72
        let passWidth = inner * 0.96
        let passHeight = inner * 0.72
        let notchRatio: CGFloat = 0.63
        let amberPeek = passHeight * 0.22
        let emeraldPeek = passHeight * 0.115
        let totalHeight = passHeight + amberPeek

        return ZStack(alignment: .bottom) {
            // Back layer: Warm Amber pass peek (Onsen / Experience)
            RoundedRectangle(cornerRadius: inner * 0.085, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#FCD34D"), Color(hex: "#F59E0B")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: inner * 0.085, style: .continuous)
                        .strokeBorder(Color(hex: "#FEF3C7").opacity(0.45), lineWidth: max(0.5, size * 0.0025))
                }
                .frame(width: passWidth * 0.76, height: passHeight * 0.44)
                .offset(y: -(passHeight + amberPeek - passHeight * 0.44))
                .shadow(color: Color(hex: "#040B1D").opacity(0.32), radius: size * 0.028, y: size * 0.015)

            // Middle layer: Emerald pass peek (Ticket / Sightseeing)
            RoundedRectangle(cornerRadius: inner * 0.09, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#34D399"), Color(hex: "#059669")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: inner * 0.09, style: .continuous)
                        .strokeBorder(Color(hex: "#A7F3D0").opacity(0.42), lineWidth: max(0.5, size * 0.0025))
                }
                .frame(width: passWidth * 0.88, height: passHeight * 0.46)
                .offset(y: -(passHeight + emeraldPeek - passHeight * 0.46))
                .shadow(color: Color(hex: "#040B1D").opacity(0.36), radius: size * 0.034, y: size * 0.018)

            // Front hero pass: Notched porcelain boarding pass
            PassTicketShape(
                cornerRadius: inner * 0.098,
                notchRadius: inner * 0.064,
                notchPosition: notchRatio
            )
            .fill(
                LinearGradient(
                    colors: [Color.white, Color(hex: "#EDF4FF")],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                passInteriorDetails(width: passWidth, height: passHeight, notchRatio: notchRatio)
            }
            .frame(width: passWidth, height: passHeight)
            .shadow(color: Color(hex: "#030816").opacity(0.40), radius: size * 0.056, x: 0, y: size * 0.03)
        }
        .frame(width: passWidth, height: totalHeight, alignment: .bottom)
        .offset(y: size * 0.008)
    }

    private func passInteriorDetails(width: CGFloat, height: CGFloat, notchRatio: CGFloat) -> some View {
        let upperHeight = height * notchRatio
        let lowerHeight = height * (1 - notchRatio)
        let padX = width * 0.13

        return VStack(spacing: 0) {
            // Upper pass zone: Vertical timeline rail + typographic rhythm bars
            HStack(spacing: width * 0.085) {
                // Signature Passline vertical timeline rail
                ZStack {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "#2563EB"), Color(hex: "#0EA5E9")],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: max(1.3, width * 0.040), height: upperHeight * 0.44)

                    VStack {
                        // Primary active node with soft halo + crisp white core
                        ZStack {
                            Circle()
                                .fill(Color(hex: "#2563EB").opacity(0.16))
                                .frame(width: width * 0.176, height: width * 0.176)
                            Circle()
                                .fill(Color(hex: "#2563EB"))
                                .frame(width: width * 0.116, height: width * 0.116)
                                .overlay {
                                    Circle()
                                        .fill(Color.white)
                                        .frame(width: width * 0.044, height: width * 0.044)
                                }
                        }
                        Spacer(minLength: 0)
                        // Next stop node
                        Circle()
                            .fill(Color(hex: "#0EA5E9"))
                            .frame(width: width * 0.088, height: width * 0.088)
                    }
                    .frame(height: upperHeight * 0.62)
                }
                .frame(width: width * 0.176)

                // Minimalist pass text lines aligned to timeline nodes
                VStack(alignment: .leading, spacing: upperHeight * 0.19) {
                    Capsule()
                        .fill(Color(hex: "#0F172A").opacity(0.88))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(2.0, upperHeight * 0.155))
                    Capsule()
                        .fill(Color(hex: "#475569").opacity(0.34))
                        .frame(width: width * 0.34, height: max(1.5, upperHeight * 0.11))
                }
            }
            .padding(.horizontal, padX)
            .frame(height: upperHeight)

            // Crisp perforation line between left and right notches
            PerforationLine()
                .stroke(
                    Color(hex: "#94A3B8").opacity(0.45),
                    style: StrokeStyle(
                        lineWidth: max(0.65, width * 0.015),
                        lineCap: .round,
                        dash: [max(1.4, width * 0.044), max(1.4, width * 0.048)]
                    )
                )
                .frame(height: 1)
                .padding(.horizontal, width * 0.115)

            // Lower stub zone: crisp geometric scan barcode bars
            HStack(spacing: max(1.0, width * 0.028)) {
                let pattern: [CGFloat] = [1.05, 0.52, 1.28, 0.48, 0.90, 1.22, 0.50, 0.94, 0.54, 1.10]
                ForEach(Array(pattern.enumerated()), id: \.offset) { index, weight in
                    RoundedRectangle(cornerRadius: max(0.5, width * 0.011), style: .continuous)
                        .fill(
                            index == 0 || index == 5
                                ? Color(hex: "#2563EB").opacity(0.88)
                                : Color(hex: "#0F172A").opacity(0.78)
                        )
                        .frame(
                            width: max(1.0, width * 0.036 * weight),
                            height: lowerHeight * 0.44
                        )
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: lowerHeight - 1)
        }
    }
}

private struct PerforationLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

// MARK: - Composed Empty-State Hero Visual

/// An Apple-native composed travel voucher hero vignette for Passline's empty state.
/// Showcases layered miniature travel passes (hotel, onsen, rail/ticket) aligned to a subtle
/// vertical timeline rail with realistic Light & Dark mode depth and the PasslineBrandMark medallion.
public struct PasslineEmptyHeroArt: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var appeared = false

    public init() {}

    public var body: some View {
        ZStack {
            // 1. Restrained atmospheric ambient glow
            ambientBackdrop

            // 2. Subtle vertical timeline rail anchoring the composition on the left
            timelineRailAccent
                .offset(x: -116, y: 2)
                .opacity(appeared ? 1 : 0)

            // 3. Back-left card: Indigo Hotel Stay Pass
            miniSecondaryPass(
                accent: PasslinePalette.indigo,
                symbol: "bed.double.fill",
                timeLabel: "15:00",
                lineWidthPrimary: 58,
                lineWidthSecondary: 38
            )
            .frame(width: 158, height: 86)
            .rotationEffect(.degrees(appeared ? -7.5 : -3.0))
            .offset(x: appeared ? -42 : -26, y: appeared ? -44 : -24)
            .opacity(appeared ? 0.94 : 0)

            // 4. Back-right card: Warm Amber Onsen / Experience Pass
            miniSecondaryPass(
                accent: PasslinePalette.amber,
                symbol: "sparkles",
                timeLabel: "18:30",
                lineWidthPrimary: 54,
                lineWidthSecondary: 34
            )
            .frame(width: 156, height: 86)
            .rotationEffect(.degrees(appeared ? 7.0 : 2.5))
            .offset(x: appeared ? 48 : 28, y: appeared ? -36 : -18)
            .opacity(appeared ? 0.96 : 0)

            // 5. Front center hero pass: Notched Rail / Boarding Pass with vector QR stub
            frontHeroPass
                .offset(x: 4, y: appeared ? 22 : 34)
                .scaleEffect(appeared ? 1.0 : 0.96)
                .opacity(appeared ? 1 : 0)

            // 6. PasslineBrandMark signature medallion anchored cleanly on the lower-right corner
            PasslineBrandMark(size: 46)
                .padding(4)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Color(.systemGroupedBackground))
                )
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.48 : 0.14),
                    radius: 12,
                    x: 0,
                    y: 6
                )
                .offset(x: 96, y: appeared ? 74 : 84)
                .scaleEffect(appeared ? 1.0 : 0.88)
                .opacity(appeared ? 1 : 0)
        }
        .frame(width: 288, height: 212)
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.spring(response: 0.62, dampingFraction: 0.82)) {
                    appeared = true
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Passline Travel Voucher Timeline")
    }

    // MARK: - Subcomponents

    private var ambientBackdrop: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            PasslinePalette.cobalt.opacity(colorScheme == .dark ? 0.24 : 0.13),
                            PasslinePalette.sky.opacity(colorScheme == .dark ? 0.08 : 0.05),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 10,
                        endRadius: 125
                    )
                )
                .frame(width: 250, height: 250)
                .offset(x: -10, y: 4)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            PasslinePalette.emerald.opacity(colorScheme == .dark ? 0.16 : 0.09),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 6,
                        endRadius: 90
                    )
                )
                .frame(width: 180, height: 180)
                .offset(x: 56, y: -20)
        }
    }

    private var timelineRailAccent: some View {
        VStack(spacing: 0) {
            // Upper fading rail
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [.clear, PasslinePalette.indigo.opacity(0.45)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 2, height: 24)

            // Node 1 (Hotel)
            Circle()
                .fill(PasslinePalette.indigo)
                .frame(width: 7, height: 7)

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [PasslinePalette.indigo.opacity(0.35), PasslinePalette.cobalt.opacity(0.6)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 2, height: 42)

            // Node 2 (Active Hero Pass — with halo)
            ZStack {
                Circle()
                    .fill(PasslinePalette.cobalt.opacity(colorScheme == .dark ? 0.30 : 0.18))
                    .frame(width: 18, height: 18)
                Circle()
                    .fill(PasslinePalette.cobalt)
                    .frame(width: 9, height: 9)
                    .overlay {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 3.5, height: 3.5)
                    }
            }

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [PasslinePalette.cobalt.opacity(0.5), PasslinePalette.emerald.opacity(0.35)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 2, height: 36)

            // Node 3 (Upcoming)
            Circle()
                .fill(PasslinePalette.emerald.opacity(0.85))
                .frame(width: 6.5, height: 6.5)

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [PasslinePalette.emerald.opacity(0.35), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 2, height: 20)
        }
    }

    private func miniSecondaryPass(
        accent: Color,
        symbol: String,
        timeLabel: String,
        lineWidthPrimary: CGFloat,
        lineWidthSecondary: CGFloat
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(accent.opacity(colorScheme == .dark ? 0.22 : 0.14)))

                Spacer(minLength: 0)

                Text(timeLabel)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(accent.opacity(colorScheme == .dark ? 0.20 : 0.12)))
            }

            VStack(alignment: .leading, spacing: 6) {
                Capsule()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.28 : 0.16))
                    .frame(width: lineWidthPrimary, height: 6)
                Capsule()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08))
                    .frame(width: lineWidthSecondary, height: 4.5)
            }
        }
        .padding(12)
        .background {
            ZStack {
                shape.fill(cardBaseColor(isHero: false))
                shape.fill(
                    LinearGradient(
                        colors: [
                            accent.opacity(colorScheme == .dark ? 0.14 : 0.06),
                            Color.clear
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        }
        .overlay {
            shape.strokeBorder(cardBorderGradient(accent: accent, isHero: false), lineWidth: 0.8)
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.07),
            radius: 10,
            x: 0,
            y: 5
        )
    }

    private var frontHeroPass: some View {
        let passShape = PassTicketShape(cornerRadius: 20, notchRadius: 7.5, notchPosition: 0.62)

        return VStack(spacing: 0) {
            // Upper pass body
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: "tram.fill")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("09:42")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(
                            Capsule().fill(
                                LinearGradient(
                                    colors: [PasslinePalette.cobalt, PasslinePalette.sky],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                        )

                        Capsule()
                            .fill(PasslinePalette.emerald.opacity(colorScheme == .dark ? 0.24 : 0.14))
                            .frame(width: 28, height: 14)
                            .overlay {
                                Circle()
                                    .fill(PasslinePalette.emerald)
                                    .frame(width: 5, height: 5)
                            }
                    }

                    VStack(alignment: .leading, spacing: 5.5) {
                        Capsule()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.78 : 0.72))
                            .frame(width: 98, height: 7.5)
                        Capsule()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.28 : 0.22))
                            .frame(width: 68, height: 5.5)
                    }
                }

                Spacer(minLength: 0)

                // Crisp vector mini QR preview
                miniVectorQRCode
                    .frame(width: 44, height: 44)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .frame(height: 82)

            // Perforation divider connecting side notches
            PerforationLine()
                .stroke(
                    Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.12),
                    style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [3.5, 4])
                )
                .frame(height: 1)
                .padding(.horizontal, 14)

            // Lower stub area: compact code bars + status dot
            HStack(spacing: 10) {
                HStack(spacing: 2.5) {
                    let bars: [CGFloat] = [2.2, 1.2, 3.0, 1.4, 2.0, 2.8, 1.2, 2.2, 1.4, 2.6, 1.2, 2.0]
                    ForEach(Array(bars.enumerated()), id: \.offset) { idx, w in
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(
                                idx == 2 || idx == 9
                                    ? PasslinePalette.cobalt.opacity(0.85)
                                    : Color.primary.opacity(colorScheme == .dark ? 0.42 : 0.36)
                            )
                            .frame(width: w, height: 18)
                    }
                }

                Spacer(minLength: 0)

                // Subtle monospaced stub token
                HStack(spacing: 4) {
                    Circle()
                        .fill(PasslinePalette.emerald)
                        .frame(width: 6, height: 6)
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.24 : 0.16))
                        .frame(width: 34, height: 5)
                }
                .padding(.trailing, 26)
            }
            .padding(.horizontal, 16)
            .frame(height: 49)
        }
        .frame(width: 214, height: 132)
        .background {
            ZStack {
                passShape.fill(cardBaseColor(isHero: true))
                passShape.fill(
                    LinearGradient(
                        colors: [
                            PasslinePalette.cobalt.opacity(colorScheme == .dark ? 0.11 : 0.04),
                            Color.clear
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        }
        .overlay {
            passShape.strokeBorder(cardBorderGradient(accent: PasslinePalette.cobalt, isHero: true), lineWidth: 0.9)
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.48 : 0.11),
            radius: 18,
            x: 0,
            y: 10
        )
        .shadow(
            color: PasslinePalette.cobalt.opacity(colorScheme == .dark ? 0.18 : 0.06),
            radius: 8,
            x: 0,
            y: 3
        )
    }

    private var miniVectorQRCode: some View {
        let fg = colorScheme == .dark ? Color(hex: "#0F172A") : Color(hex: "#0F172A")

        return ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white)
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
                }

            // Precision 3-finder + data module QR micro-glyph
            Canvas { context, size in
                let pad = size.width * 0.16
                let grid = (size.width - pad * 2) / 7.0

                func fillCell(_ col: Int, _ row: Int, w: Int = 1, h: Int = 1, color: Color = fg) {
                    let rect = CGRect(
                        x: pad + CGFloat(col) * grid,
                        y: pad + CGFloat(row) * grid,
                        width: CGFloat(w) * grid - 0.35,
                        height: CGFloat(h) * grid - 0.35
                    )
                    context.fill(Path(roundedRect: rect, cornerRadius: grid * 0.22), with: .color(color))
                }

                func finder(col: Int, row: Int) {
                    let outer = CGRect(
                        x: pad + CGFloat(col) * grid,
                        y: pad + CGFloat(row) * grid,
                        width: grid * 2.6,
                        height: grid * 2.6
                    )
                    context.stroke(
                        Path(roundedRect: outer, cornerRadius: grid * 0.45),
                        with: .color(fg),
                        lineWidth: grid * 0.48
                    )
                    let core = outer.insetBy(dx: grid * 0.78, dy: grid * 0.78)
                    context.fill(Path(roundedRect: core, cornerRadius: grid * 0.22), with: .color(fg))
                }

                finder(col: 0, row: 0)
                finder(col: 4, row: 0)
                finder(col: 0, row: 4)

                // Clean data modules in lower-right quadrant
                fillCell(4, 4, color: PasslinePalette.cobalt)
                fillCell(6, 4)
                fillCell(5, 5)
                fillCell(4, 6)
                fillCell(6, 6, color: PasslinePalette.cobalt)
            }
        }
    }

    // MARK: - Adaptive Surface Helpers

    private func cardBaseColor(isHero: Bool) -> Color {
        if colorScheme == .dark {
            return isHero ? Color(hex: "#1C212C") : Color(hex: "#171B24")
        } else {
            return isHero ? Color.white : Color(hex: "#FAFBFD")
        }
    }

    private func cardBorderGradient(accent: Color, isHero: Bool) -> LinearGradient {
        if colorScheme == .dark {
            return LinearGradient(
                colors: [
                    Color.white.opacity(isHero ? 0.22 : 0.14),
                    accent.opacity(isHero ? 0.18 : 0.08),
                    Color.white.opacity(0.04)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            return LinearGradient(
                colors: [
                    Color.black.opacity(isHero ? 0.075 : 0.06),
                    accent.opacity(isHero ? 0.14 : 0.07)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

#Preview("Light Mode") {
    VStack(spacing: 32) {
        PasslineEmptyHeroArt()
        HStack(spacing: 20) {
            PasslineBrandMark(size: 32)
            PasslineBrandMark(size: 64)
            PasslineBrandMark(size: 88)
        }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(.systemGroupedBackground))
}

#Preview("Dark Mode") {
    VStack(spacing: 32) {
        PasslineEmptyHeroArt()
        HStack(spacing: 20) {
            PasslineBrandMark(size: 32)
            PasslineBrandMark(size: 64)
            PasslineBrandMark(size: 88)
        }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}
