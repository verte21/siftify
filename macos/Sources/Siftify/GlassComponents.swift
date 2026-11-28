import AppKit
import SwiftUI

struct GlassWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct BehindWindowBlurView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        v.isEmphasized = true
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
    }
}

struct LivingAuroraBackdrop: View {
    let stage: FlowStage
    var isDropTargeted: Bool = false

    private var isEnergetic: Bool {
        if case .scanning = stage { return true }
        return isDropTargeted
    }

    private var paletteColors: (Color, Color, Color, Color) {
        switch stage {
        case .setupModel:
            return (
                Color(red: 0.34, green: 0.42, blue: 0.96),
                Color(red: 0.14, green: 0.72, blue: 0.88),
                Color(red: 0.56, green: 0.34, blue: 0.92),
                Color(red: 0.16, green: 0.64, blue: 0.60)
            )
        case .pickFolder:
            if isDropTargeted {
                return (
                    Color(red: 0.16, green: 0.78, blue: 0.94),
                    Color(red: 0.38, green: 0.48, blue: 0.98),
                    Color(red: 0.18, green: 0.82, blue: 0.62),
                    Color(red: 0.62, green: 0.40, blue: 0.96)
                )
            }
            return (
                Color(red: 0.28, green: 0.38, blue: 0.92),
                Color(red: 0.12, green: 0.66, blue: 0.84),
                Color(red: 0.50, green: 0.30, blue: 0.86),
                Color(red: 0.12, green: 0.58, blue: 0.62)
            )
        case .scanning:
            return (
                Color(red: 0.14, green: 0.78, blue: 0.92),
                Color(red: 0.44, green: 0.40, blue: 0.98),
                Color(red: 0.16, green: 0.84, blue: 0.64),
                Color(red: 0.76, green: 0.34, blue: 0.88)
            )
        case .review:
            return (
                Color(red: 0.14, green: 0.70, blue: 0.56),
                Color(red: 0.28, green: 0.44, blue: 0.94),
                Color(red: 0.14, green: 0.68, blue: 0.86),
                Color(red: 0.48, green: 0.36, blue: 0.88)
            )
        case .completed:
            return (
                Color(red: 0.13, green: 0.78, blue: 0.54),
                Color(red: 0.16, green: 0.72, blue: 0.78),
                Color(red: 0.32, green: 0.52, blue: 0.95),
                Color(red: 0.24, green: 0.82, blue: 0.62)
            )
        }
    }

    var body: some View {
        let (c1, c2, c3, c4) = paletteColors
        let alphaBoost = isEnergetic ? 0.28 : 0.22

        ZStack {
            BehindWindowBlurView(material: .underWindowBackground)

            Color(red: 0.045, green: 0.06, blue: 0.115)
                .opacity(0.86)

            Canvas { context, size in
                let w = size.width
                let h = size.height
                let radius = max(w, h) * 0.56

                drawGlowOrb(in: &context, center: CGPoint(x: w * 0.24, y: h * 0.26), radius: radius, color: c1, opacity: alphaBoost)
                drawGlowOrb(in: &context, center: CGPoint(x: w * 0.78, y: h * 0.30), radius: radius * 0.92, color: c2, opacity: alphaBoost * 0.92)
                drawGlowOrb(in: &context, center: CGPoint(x: w * 0.64, y: h * 0.78), radius: radius * 0.88, color: c3, opacity: alphaBoost * 0.84)
                drawGlowOrb(in: &context, center: CGPoint(x: w * 0.22, y: h * 0.76), radius: radius * 0.78, color: c4, opacity: alphaBoost * 0.76)
            }
            .animation(.easeInOut(duration: 0.55), value: stage)
            .animation(.easeInOut(duration: 0.30), value: isDropTargeted)

            LinearGradient(
                colors: [
                    Color.white.opacity(0.055),
                    Color.clear,
                    Color.black.opacity(0.24)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }

    private func drawGlowOrb(
        in context: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        color: Color,
        opacity: Double
    ) {
        let gradient = Gradient(stops: [
            .init(color: color.opacity(opacity), location: 0.0),
            .init(color: color.opacity(opacity * 0.42), location: 0.45),
            .init(color: .clear, location: 1.0)
        ])
        let rect = CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        )
        context.fill(
            Path(ellipseIn: rect),
            with: .radialGradient(gradient, center: center, startRadius: 0, endRadius: radius)
        )
    }
}

struct GlassSurfaceModifier: ViewModifier {
    var cornerRadius: CGFloat = 22
    var tint: Color = .white
    var tintOpacity: Double = 0.03
    var borderOpacity: Double = 0.28
    var isHighlighted: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(Color(red: 0.085, green: 0.115, blue: 0.195).opacity(isHighlighted ? 0.74 : 0.64))
                    shape.fill(Color.white.opacity(isHighlighted ? 0.065 : 0.038))
                    shape.fill(tint.opacity(isHighlighted ? tintOpacity * 1.9 : tintOpacity))
                }
                .shadow(color: Color.black.opacity(0.22), radius: 14, x: 0, y: 7)
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isHighlighted ? borderOpacity * 1.45 : borderOpacity),
                            Color.white.opacity(0.06),
                            tint.opacity(isHighlighted ? 0.42 : 0.16)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isHighlighted ? 1.35 : 1.0
                )
            }
    }
}

extension View {
    func glassSurface(
        cornerRadius: CGFloat = 22,
        tint: Color = .white,
        tintOpacity: Double = 0.03,
        borderOpacity: Double = 0.28,
        isHighlighted: Bool = false
    ) -> some View {
        modifier(
            GlassSurfaceModifier(
                cornerRadius: cornerRadius,
                tint: tint,
                tintOpacity: tintOpacity,
                borderOpacity: borderOpacity,
                isHighlighted: isHighlighted
            )
        )
    }
}

struct GlowActionButtonStyle: ButtonStyle {
    var accent: Color = Color(red: 0.24, green: 0.56, blue: 0.98)
    var secondaryAccent: Color = Color(red: 0.14, green: 0.78, blue: 0.72)

    @State private var isHovered: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .foregroundStyle(.white)
            .background {
                ZStack {
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [accent, secondaryAccent],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isHovered ? 0.28 : 0.18),
                                    Color.white.opacity(0.0)
                                ],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                }
                .shadow(color: accent.opacity(isHovered ? 0.50 : 0.34), radius: isHovered ? 20 : 13, x: 0, y: 6)
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.55),
                                Color.white.opacity(0.12)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.0
                    )
            }
            .scaleEffect(pressed ? 0.965 : (isHovered ? 1.022 : 1.0))
            .animation(.spring(response: 0.28, dampingFraction: 0.74), value: pressed)
            .animation(.spring(response: 0.30, dampingFraction: 0.76), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

struct TranslucentGlassButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 999
    @State private var isHovered: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        configuration.label
            .foregroundStyle(.white.opacity(0.92))
            .background {
                ZStack {
                    shape.fill(Color(red: 0.10, green: 0.13, blue: 0.22).opacity(0.72))
                    shape.fill(Color.white.opacity(isHovered ? 0.12 : 0.065))
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isHovered ? 0.42 : 0.25),
                            Color.white.opacity(0.07)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
            }
            .scaleEffect(pressed ? 0.97 : (isHovered ? 1.018 : 1.0))
            .animation(.spring(response: 0.26, dampingFraction: 0.76), value: pressed)
            .animation(.spring(response: 0.28, dampingFraction: 0.78), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

struct ScanningLightSweep: View {
    var accent: Color = Color(red: 0.20, green: 0.82, blue: 0.96)

    var body: some View {
        LinearGradient(
            colors: [
                accent.opacity(0.10),
                Color.white.opacity(0.06),
                .clear
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .allowsHitTesting(false)
    }
}

struct StackedFileIconsView: View {
    let paths: [String]
    var iconSize: CGFloat = 30

    var body: some View {
        let slice = Array(paths.prefix(4))
        HStack(spacing: -iconSize * 0.34) {
            ForEach(Array(slice.enumerated()), id: \.offset) { idx, path in
                let angle = Double(idx - (slice.count - 1) / 2) * 5.0
                Image(nsImage: FileIconCache.shared.icon(forPath: path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: iconSize, height: iconSize)
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
                            )
                    )
                    .rotationEffect(.degrees(angle))
                    .shadow(color: .black.opacity(0.28), radius: 4, x: 0, y: 2)
                    .zIndex(Double(slice.count - idx))
            }
        }
    }
}

struct FolderBackPlateShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let tabH: CGFloat = 10
        let tabW: CGFloat = w * 0.40
        let r: CGFloat = 14

        var p = Path()
        p.move(to: CGPoint(x: 0, y: tabH + r))
        p.addQuadCurve(to: CGPoint(x: r, y: 0), control: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: tabW - 8, y: 0))
        p.addCurve(
            to: CGPoint(x: tabW + 10, y: tabH),
            control1: CGPoint(x: tabW, y: 0),
            control2: CGPoint(x: tabW + 3, y: tabH)
        )
        p.addLine(to: CGPoint(x: w - r, y: tabH))
        p.addQuadCurve(to: CGPoint(x: w, y: tabH + r), control: CGPoint(x: w, y: tabH))
        p.addLine(to: CGPoint(x: w, y: h - r))
        p.addQuadCurve(to: CGPoint(x: w - r, y: h), control: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: r, y: h))
        p.addQuadCurve(to: CGPoint(x: 0, y: h - r), control: CGPoint(x: 0, y: h))
        p.closeSubpath()
        return p
    }
}

struct MagneticFolderTuckHeroView: View {
    let filePaths: [String]
    let elapsed: Double

    private struct ScatteredSlot {
        let startX: CGFloat
        let startY: CGFloat
        let startDegrees: Double
    }

    private static let slots: [ScatteredSlot] = [
        ScatteredSlot(startX: -92, startY: -28, startDegrees: -22),
        ScatteredSlot(startX: -48, startY: -46, startDegrees: -11),
        ScatteredSlot(startX:   0, startY: -54, startDegrees:   4),
        ScatteredSlot(startX:  48, startY: -46, startDegrees:  12),
        ScatteredSlot(startX:  92, startY: -28, startDegrees:  22)
    ]

    private var resolvedPaths: [String] {
        if filePaths.isEmpty {
            return ["doc.pdf", "receipt.png", "notes.docx", "model.stl", "archive.dmg"]
        }
        var out: [String] = []
        for i in 0..<min(5, max(3, filePaths.count)) {
            out.append(filePaths[i % filePaths.count])
        }
        return out
    }

    private static func smoothStep(_ t: Double) -> Double {
        let c = min(1.0, max(0.0, t))
        return c * c * c * (c * (c * 6.0 - 15.0) + 10.0)
    }

    private var pocketCatchScale: CGSize {
        // Subtle tactile squish & spring rebound when the last file lands inside (~0.58s)
        let dt = elapsed - 0.56
        guard dt > 0 && dt < 0.55 else { return CGSize(width: 1.0, height: 1.0) }
        let decay = exp(-6.8 * dt)
        let wave = sin(dt * 17.5)
        let squeeze = decay * wave * 0.068
        return CGSize(width: 1.0 + squeeze, height: 1.0 - squeeze * 1.15)
    }

    private var badgeScale: CGFloat {
        let dt = elapsed - 0.62
        guard dt > 0 else { return 0.001 }
        let decay = exp(-0.58 * 17.0 * dt)
        let osc = cos(17.0 * sqrt(1.0 - 0.58 * 0.58) * dt)
        return max(0.001, 1.0 - 0.75 * CGFloat(decay * osc))
    }

    private var badgeOpacity: Double {
        min(1.0, max(0.0, (elapsed - 0.60) / 0.14))
    }

    private var checkmarkTrim: CGFloat {
        CGFloat(Self.smoothStep((elapsed - 0.68) / 0.30))
    }

    private var paperCreaseOpacity: Double {
        0.20 * min(1.0, max(0.0, (elapsed - 0.45) / 0.25))
    }

    var body: some View {
        let displayPaths = resolvedPaths
        let folderWidth: CGFloat = 114
        let folderBackHeight: CGFloat = 78
        let folderFrontHeight: CGFloat = 60

        ZStack(alignment: .bottom) {
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.16, green: 0.90, blue: 0.64).opacity(0.32),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 4,
                        endRadius: 68
                    )
                )
                .frame(width: 140, height: 28)
                .offset(y: 8)

            ZStack(alignment: .bottom) {
                folderRearPlateView
                    .frame(width: folderWidth, height: folderBackHeight)

                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(paperCreaseOpacity))
                    .frame(width: 90, height: 14)
                    .offset(y: -52)

                ZStack {
                    ForEach(Array(displayPaths.enumerated()), id: \.offset) { idx, path in
                        tuckingFileCard(idx: idx, path: path, totalCount: displayPaths.count)
                    }
                }
                .frame(width: 280, height: 136, alignment: .bottom)
                .clipped()

                frontPocketLipView
                    .frame(width: folderWidth, height: folderFrontHeight)
            }
            .scaleEffect(pocketCatchScale, anchor: .bottom)
        }
        .frame(width: 280, height: 132, alignment: .bottom)
    }

    private var folderRearPlateView: some View {
        FolderBackPlateShape()
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: 0.12, green: 0.58, blue: 0.66).opacity(0.88),
                        Color(red: 0.08, green: 0.36, blue: 0.50).opacity(0.94)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                FolderBackPlateShape()
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.36),
                                Color(red: 0.24, green: 0.90, blue: 0.74).opacity(0.22)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.1
                    )
            }
    }

    private var frontPocketLipView: some View {
        let pocketShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return ZStack {
            pocketShape
                .fill(Color(red: 0.06, green: 0.14, blue: 0.22).opacity(0.55))

            pocketShape
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.18, green: 0.84, blue: 0.64).opacity(0.62),
                            Color(red: 0.11, green: 0.58, blue: 0.70).opacity(0.76)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(alignment: .top) {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.15),
                                    Color.white.opacity(0.68),
                                    Color.white.opacity(0.15)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 1.4)
                        .padding(.horizontal, 10)
                        .padding(.top, 1)
                }
                .overlay {
                    pocketShape
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.46),
                                    Color(red: 0.26, green: 0.94, blue: 0.78).opacity(0.26),
                                    Color.white.opacity(0.12)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.15
                        )
                }
                .shadow(color: Color(red: 0.14, green: 0.86, blue: 0.62).opacity(0.32), radius: 16, y: 6)

            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.18))
                    .frame(width: 36, height: 36)
                    .overlay {
                        Circle()
                            .strokeBorder(Color.white.opacity(0.52), lineWidth: 1.1)
                    }

                SelfDrawingCheckmarkShape()
                    .trim(from: 0, to: checkmarkTrim)
                    .stroke(
                        Color.white,
                        style: StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 22, height: 22)
            }
            .scaleEffect(badgeScale)
            .opacity(badgeOpacity)
        }
    }

    private func tuckingFileCard(idx: Int, path: String, totalCount: Int) -> some View {
        let slotIndex = totalCount <= 3 ? (idx * 2) : idx
        let slot = Self.slots[min(Self.slots.count - 1, slotIndex)]
        let startDelay = 0.03 + Double(idx) * 0.068
        let rawT = (elapsed - startDelay) / 0.44
        let u = Self.smoothStep(rawT)
        let uCG = CGFloat(u)
        let clampedRaw = min(1.0, max(0.0, rawT))
        let arcLift = CGFloat(sin(clampedRaw * .pi)) * -14.0

        let targetX = CGFloat(idx - totalCount / 2) * 3.0
        let curX = slot.startX + (targetX - slot.startX) * uCG
        let curY = slot.startY + (CGFloat(14.0) - slot.startY) * uCG + arcLift
        let curDeg = slot.startDegrees * (1.0 - u)
        let curScale: CGFloat = 1.0 - 0.22 * uCG
        let cardOpacity: Double = elapsed > (startDelay + 0.48)
            ? max(0.0, 1.0 - (elapsed - (startDelay + 0.48)) / 0.14)
            : 1.0
        let shadowAlpha: Double = 0.30 * (1.0 - u)

        return Image(nsImage: FileIconCache.shared.icon(forPath: path))
            .resizable()
            .interpolation(.high)
            .frame(width: 32, height: 32)
            .padding(5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(red: 0.12, green: 0.16, blue: 0.26).opacity(0.92))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.9)
                    )
            )
            .shadow(color: Color.black.opacity(shadowAlpha), radius: 6, y: 3)
            .scaleEffect(curScale)
            .rotationEffect(.degrees(curDeg))
            .offset(x: curX, y: curY - 26.0)
            .opacity(cardOpacity)
            .zIndex(Double(idx))
    }
}

struct CalmLiquidGlassRippleView: View {
    let elapsed: Double

    var body: some View {
        Canvas { context, size in
            // Calm concentric Liquid Glass refraction waves starting right when the folder seals (~0.58s)
            guard elapsed > 0.56 && elapsed < 2.20 else { return }
            let origin = CGPoint(x: size.width / 2.0, y: size.height * 0.27)

            for waveIdx in 0..<2 {
                let wt = elapsed - (0.58 + Double(waveIdx) * 0.18)
                guard wt > 0 && wt < 1.25 else { continue }
                let wp = wt / 1.25
                let eased = 1.0 - pow(1.0 - wp, 3.2)
                let radius = CGFloat(46.0 + eased * (waveIdx == 0 ? 280.0 : 195.0))
                let alpha = sin(min(1.0, wp * 1.15) * .pi) * pow(1.0 - wp, 1.35) * (waveIdx == 0 ? 0.42 : 0.26)

                let rect = CGRect(
                    x: origin.x - radius,
                    y: origin.y - radius * 0.86,
                    width: radius * 2,
                    height: radius * 1.72
                )
                let strokeColor = waveIdx == 0
                    ? Color(red: 0.28, green: 0.94, blue: 0.76).opacity(alpha)
                    : Color(red: 0.36, green: 0.84, blue: 0.98).opacity(alpha)

                context.stroke(
                    Path(ellipseIn: rect),
                    with: .color(strokeColor),
                    lineWidth: CGFloat((1.0 - wp) * 2.4 + 0.7)
                )
            }

            // Soft diagonal Liquid Glass light sheen sweeping smoothly across the card
            let sheenT = (elapsed - 0.60) / 0.90
            if sheenT > 0 && sheenT < 1.0 {
                let easedSheen = 1.0 - pow(1.0 - sheenT, 2.4)
                let cx = -size.width * 0.25 + size.width * 1.50 * CGFloat(easedSheen)
                let bandW: CGFloat = 150
                let alpha = sin(sheenT * .pi) * 0.085
                var band = Path()
                band.move(to: CGPoint(x: cx - bandW, y: 0))
                band.addLine(to: CGPoint(x: cx + bandW, y: 0))
                band.addLine(to: CGPoint(x: cx + bandW - 140, y: size.height))
                band.addLine(to: CGPoint(x: cx - bandW - 140, y: size.height))
                band.closeSubpath()

                context.fill(
                    band,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: Color.white.opacity(alpha), location: 0.5),
                            .init(color: .clear, location: 1.0)
                        ]),
                        startPoint: CGPoint(x: cx - bandW, y: size.height * 0.5),
                        endPoint: CGPoint(x: cx + bandW, y: size.height * 0.5)
                    )
                )
            }
        }
        .allowsHitTesting(false)
    }
}

struct SelfDrawingCheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        path.move(to: CGPoint(x: w * 0.24, y: h * 0.53))
        path.addLine(to: CGPoint(x: w * 0.43, y: h * 0.72))
        path.addLine(to: CGPoint(x: w * 0.77, y: h * 0.31))
        return path
    }
}

struct FlowWrapLayout: Layout {
    var horizontalSpacing: CGFloat = 7
    var verticalSpacing: CGFloat = 7
    var rowAlignment: HorizontalAlignment = .leading

    private struct PlacedItem {
        let subview: LayoutSubview
        let size: CGSize
    }

    private struct Row {
        var items: [PlacedItem] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let availableWidth = max(120, proposal.width ?? 660)
        let rows = buildRows(maxWidth: availableWidth, subviews: subviews)
        guard !rows.isEmpty else { return .zero }

        let totalHeight = rows.reduce(CGFloat(0)) { $0 + $1.height }
            + CGFloat(max(0, rows.count - 1)) * verticalSpacing
        let maxRowWidth = rows.map(\.width).max() ?? 0
        return CGSize(
            width: proposal.width != nil ? availableWidth : maxRowWidth,
            height: totalHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let rows = buildRows(maxWidth: max(120, bounds.width), subviews: subviews)
        var y = bounds.minY

        for row in rows {
            let startX: CGFloat
            switch rowAlignment {
            case .center:
                startX = bounds.minX + max(0, (bounds.width - row.width) / 2.0)
            case .trailing:
                startX = bounds.maxX - row.width
            default:
                startX = bounds.minX
            }

            var x = startX
            for item in row.items {
                let centeredY = y + (row.height - item.size.height) / 2.0
                item.subview.place(
                    at: CGPoint(x: x, y: centeredY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(item.size)
                )
                x += item.size.width + horizontalSpacing
            }
            y += row.height + verticalSpacing
        }
    }

    private func buildRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()

        for subview in subviews {
            let natural = subview.sizeThatFits(.unspecified)
            let clamped = CGSize(
                width: min(natural.width, maxWidth),
                height: natural.height
            )

            if !current.items.isEmpty && (current.width + horizontalSpacing + clamped.width > maxWidth + 0.5) {
                rows.append(current)
                current = Row(
                    items: [PlacedItem(subview: subview, size: clamped)],
                    width: clamped.width,
                    height: clamped.height
                )
            } else {
                if !current.items.isEmpty {
                    current.width += horizontalSpacing
                }
                current.items.append(PlacedItem(subview: subview, size: clamped))
                current.width += clamped.width
                current.height = max(current.height, clamped.height)
            }
        }

        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}
