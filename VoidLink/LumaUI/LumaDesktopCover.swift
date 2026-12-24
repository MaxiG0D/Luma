//
//  LumaDesktopCover.swift
//  Luma
//

#if !os(tvOS)
import SwiftUI

/// The drawn "Horizon" cover used for the Desktop entry.
struct LumaDesktopCover: View {
    var body: some View {
        GeometryReader { geometry in
            let unit = geometry.size.width / LumaHorizonArt.designSize.width
            ZStack(alignment: .top) {
                if let art = LumaHorizonArt.image {
                    Image(decorative: art, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
                Text(verbatim: "Desktop")
                    .font(.system(size: 100 * unit, weight: .bold))
                    .tracking(-4.5 * unit)
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.top, 70 * unit)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            .clipped()
        }
    }
}

/// Dusk ridgeline artwork, drawn in a 600×800 design space and rendered once.
enum LumaHorizonArt {
    static let designSize = CGSize(width: 600, height: 800)
    static let image: CGImage? = render(scale: 2)

    private struct Ridge {
        let base, amplitude, stretch, phase: Double
        let top, bottom: UInt32

        func y(at x: Double) -> Double {
            base
                + sin(x / stretch + phase) * amplitude
                + sin(x / (stretch * 0.43) + phase * 2.1) * amplitude * 0.42
                + sin(x / (stretch * 0.17) + phase * 3.7) * amplitude * 0.13
        }
    }

    private static let ridges = [
        Ridge(base: 455, amplitude: 34, stretch: 95, phase: 1.2, top: 0xC9688F, bottom: 0x8A4A9B),
        Ridge(base: 505, amplitude: 38, stretch: 80, phase: 3.1, top: 0x94509F, bottom: 0x613A97),
        Ridge(base: 565, amplitude: 42, stretch: 110, phase: 5.4, top: 0x64399A, bottom: 0x412A86),
        Ridge(base: 640, amplitude: 40, stretch: 90, phase: 0.4, top: 0x3F2A86, bottom: 0x261A62),
        Ridge(base: 715, amplitude: 34, stretch: 120, phase: 2.4, top: 0x21175A, bottom: 0x0F0B30)
    ]

    private static func render(scale: CGFloat) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: Int(designSize.width * scale),
                height: Int(designSize.height * scale),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }

        // Draw with a top-left origin, matching the design space.
        context.translateBy(x: 0, y: designSize.height * scale)
        context.scaleBy(x: scale, y: -scale)

        drawSky(in: context, space: space)
        drawStars(in: context, space: space)
        drawGlow(in: context, space: space)
        ridges.forEach { draw($0, in: context, space: space) }
        return context.makeImage()
    }

    private static func drawSky(in context: CGContext, space: CGColorSpace) {
        guard let sky = gradient(
            [(0, 0x1A1450, 1), (0.30, 0x4A3AA8, 1), (0.48, 0xC0609C, 1), (0.62, 0xFFB066, 1)],
            space: space
        ) else { return }
        context.drawLinearGradient(
            sky,
            start: .zero,
            end: CGPoint(x: 0, y: designSize.height),
            options: .drawsAfterEndLocation
        )
    }

    private static func drawStars(in context: CGContext, space: CGColorSpace) {
        for index in 0..<70 {
            let i = Double(index)
            let radius = 0.6 + (i * 0.37).truncatingRemainder(dividingBy: 1.05)
            let opacity = 0.25 + (i * 0.23).truncatingRemainder(dividingBy: 0.52)
            let x = (i * 197.3).truncatingRemainder(dividingBy: 600)
            let y = (i * i * 7.7).truncatingRemainder(dividingBy: 260)
            context.setFillColor(color(0xFFFFFF, alpha: opacity, space: space))
            context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
    }

    private static func drawGlow(in context: CGContext, space: CGColorSpace) {
        guard let glow = gradient(
            [(0, 0xFFF2CC, 1), (0.2, 0xFFD58A, 0.85), (1, 0xFF9A5A, 0)],
            space: space
        ) else { return }
        let center = CGPoint(x: 370, y: 452)
        context.drawRadialGradient(
            glow,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: 290,
            options: []
        )
    }

    private static func draw(_ ridge: Ridge, in context: CGContext, space: CGColorSpace) {
        let points = stride(from: 0.0, through: Double(designSize.width), by: 2).map {
            CGPoint(x: $0, y: ridge.y(at: $0))
        }
        guard let crest = points.map(\.y).min(),
              let fill = gradient([(0, ridge.top, 1), (1, ridge.bottom, 1)], space: space) else { return }

        context.saveGState()
        context.move(to: CGPoint(x: 0, y: designSize.height))
        points.forEach { context.addLine(to: $0) }
        context.addLine(to: CGPoint(x: designSize.width, y: designSize.height))
        context.closePath()
        context.clip()
        context.drawLinearGradient(
            fill,
            start: CGPoint(x: 0, y: crest),
            end: CGPoint(x: 0, y: crest + (designSize.height - crest) * 0.6),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        context.restoreGState()
    }

    private static func gradient(
        _ stops: [(location: CGFloat, hex: UInt32, alpha: Double)],
        space: CGColorSpace
    ) -> CGGradient? {
        CGGradient(
            colorsSpace: space,
            colors: stops.map { color($0.hex, alpha: $0.alpha, space: space) } as CFArray,
            locations: stops.map(\.location)
        )
    }

    private static func color(_ hex: UInt32, alpha: Double, space: CGColorSpace) -> CGColor {
        let components = [
            CGFloat((hex >> 16) & 0xFF) / 255,
            CGFloat((hex >> 8) & 0xFF) / 255,
            CGFloat(hex & 0xFF) / 255,
            CGFloat(alpha)
        ]
        return CGColor(colorSpace: space, components: components) ?? CGColor(gray: 1, alpha: CGFloat(alpha))
    }
}
#endif
