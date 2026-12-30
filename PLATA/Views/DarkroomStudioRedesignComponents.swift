import SwiftUI

/// Compliant optical lighting overlay that uses the physical iPhone Dynamic Island
/// as a visual lamp housing (zero Private API, zero Live Activity).
/// On notch / Home-button devices (`topSafeArea < 58pt`), smoothly falls back to
/// a razor-thin top-edge optical lip and gentle downward wash below the header.
struct DynamicIslandLampOverlay: View {
    enum Mode: Equatable {
        case darkroom(toning: PaperToning)
        case gallerySpotlight
    }

    let mode: Mode
    let topSafeArea: CGFloat

    private var hasDynamicIsland: Bool { topSafeArea >= 58 }

    private var lipColor: Color {
        switch mode {
        case .gallerySpotlight:
            return Color(red: 255.0 / 255.0, green: 228.0 / 255.0, blue: 174.0 / 255.0)
        case .darkroom(let toning):
            switch toning {
            case .silver:
                return Color(red: 232.0 / 255.0, green: 230.0 / 255.0, blue: 224.0 / 255.0)
            case .selenium:
                return Color(red: 224.0 / 255.0, green: 214.0 / 255.0, blue: 220.0 / 255.0)
            case .warm:
                return Color(red: 243.0 / 255.0, green: 224.0 / 255.0, blue: 192.0 / 255.0)
            }
        }
    }

    private var conePeakOpacity: Double {
        switch mode {
        case .gallerySpotlight: return 0.22
        case .darkroom: return 0.14
        }
    }

    private var corePeakOpacity: Double {
        switch mode {
        case .gallerySpotlight: return 0.18
        case .darkroom: return 0.14
        }
    }

    var body: some View {
        GeometryReader { geo in
            let cx = geo.size.width * 0.5
            // Dynamic Island pill bottom edge sits ~10pt above the top safe area inset on 14 Pro–17 Pro Max.
            let originY: CGFloat = hasDynamicIsland
                ? max(44, topSafeArea - 10)
                : max(8, topSafeArea - 2)
            let isGallery = (mode == .gallerySpotlight)
            let coneHeight: CGFloat = isGallery ? min(geo.size.height * 0.56, 360) : min(geo.size.height * 0.44, 290)
            let topHalfW: CGFloat = hasDynamicIsland ? 34 : 56
            let botHalfW: CGFloat = geo.size.width * (isGallery ? 0.48 : 0.42)
            let slitW: CGFloat = hasDynamicIsland ? 54 : 88

            ZStack(alignment: .top) {
                Canvas { ctx, _ in
                    ctx.drawLayer { layer in
                        layer.addFilter(.blur(radius: isGallery ? 22 : 18))

                        var outerCone = Path()
                        outerCone.move(to: CGPoint(x: cx - topHalfW, y: originY))
                        outerCone.addLine(to: CGPoint(x: cx + topHalfW, y: originY))
                        outerCone.addLine(to: CGPoint(x: cx + botHalfW, y: originY + coneHeight))
                        outerCone.addLine(to: CGPoint(x: cx - botHalfW, y: originY + coneHeight))
                        outerCone.closeSubpath()

                        layer.fill(
                            outerCone,
                            with: .linearGradient(
                                Gradient(stops: [
                                    .init(color: lipColor.opacity(conePeakOpacity), location: 0.00),
                                    .init(color: lipColor.opacity(conePeakOpacity * 0.45), location: 0.36),
                                    .init(color: lipColor.opacity(conePeakOpacity * 0.12), location: 0.72),
                                    .init(color: .clear, location: 1.00)
                                ]),
                                startPoint: CGPoint(x: cx, y: originY),
                                endPoint: CGPoint(x: cx, y: originY + coneHeight)
                            )
                        )

                        var innerCore = Path()
                        innerCore.move(to: CGPoint(x: cx - topHalfW * 0.62, y: originY))
                        innerCore.addLine(to: CGPoint(x: cx + topHalfW * 0.62, y: originY))
                        innerCore.addLine(to: CGPoint(x: cx + botHalfW * 0.48, y: originY + coneHeight * 0.56))
                        innerCore.addLine(to: CGPoint(x: cx - botHalfW * 0.48, y: originY + coneHeight * 0.56))
                        innerCore.closeSubpath()

                        layer.fill(
                            innerCore,
                            with: .linearGradient(
                                Gradient(stops: [
                                    .init(color: lipColor.opacity(corePeakOpacity), location: 0.00),
                                    .init(color: lipColor.opacity(corePeakOpacity * 0.25), location: 0.52),
                                    .init(color: .clear, location: 1.00)
                                ]),
                                startPoint: CGPoint(x: cx, y: originY),
                                endPoint: CGPoint(x: cx, y: originY + coneHeight * 0.56)
                            )
                        )
                    }
                }
                .animation(.easeInOut(duration: 0.28), value: mode)

                // Recessed optical slit lip nestled right beneath the Dynamic Island (or top bezel fallback)
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.clear, lipColor.opacity(hasDynamicIsland ? 0.90 : 0.48), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: slitW, height: hasDynamicIsland ? 2.4 : 1.5)
                    .shadow(color: lipColor.opacity(hasDynamicIsland ? 0.72 : 0.40), radius: hasDynamicIsland ? 5 : 3, y: 1)
                    .offset(y: originY - 1.5)
                    .animation(.easeInOut(duration: 0.28), value: mode)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
