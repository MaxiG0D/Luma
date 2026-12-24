//
//  LumaTheme.swift
//  Luma
//

#if !os(tvOS)
import SwiftUI
#if canImport(UIKit)
import UIKit
typealias LumaPlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit
typealias LumaPlatformImage = NSImage
#endif

extension Image {
    init(lumaPlatformImage: LumaPlatformImage) {
        #if canImport(UIKit)
        self.init(uiImage: lumaPlatformImage)
        #elseif canImport(AppKit)
        self.init(nsImage: lumaPlatformImage)
        #endif
    }
}

#if os(macOS)
private struct LumaMacDynamicColor: ShapeStyle, Hashable {
    enum Role: Hashable, Sendable {
        case smokedBase
        case smokedBorder
        case sidebarSurface
        case sidebarEdgeDivider
        case sidebarGroupFill
        case sidebarDivider
        case sidebarSectionLabel
        case sidebarValueText
        case sidebarChevron
        case sheetBackground
        case sidebarBackground
        case groupSurface
        case groupBorder
        case inactiveFill
        case inactiveBorder
        case hairline
        case activeFill
        case activeBorder
        case activeText
        case slateTint
        case slateText
        case sliderFill
        case sliderTrack
        case textPrimary
        case textSecondary
        case textTertiary
        case liveGreen
        case quitIcon
        case quitConfirmFill
        case quitConfirmBorder
        case quitConfirmText
    }

    let role: Role

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        if environment.colorScheme == .light {
            let ink = Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 36.0 / 255.0)
            let slate = Color(red: 43.0 / 255.0, green: 94.0 / 255.0, blue: 168.0 / 255.0)
            let quitRed = Color(red: 201.0 / 255.0, green: 59.0 / 255.0, blue: 59.0 / 255.0)
            let color: Color
            switch role {
            case .smokedBase: color = Color(red: 249.0 / 255.0, green: 249.0 / 255.0, blue: 251.0 / 255.0).opacity(0.92)
            case .smokedBorder: color = ink.opacity(0.11)
            case .sidebarSurface: color = Color(red: 221.0 / 255.0, green: 224.0 / 255.0, blue: 231.0 / 255.0).opacity(0.92)
            case .sidebarEdgeDivider: color = ink.opacity(0.11)
            case .sidebarGroupFill: color = Color(red: 249.0 / 255.0, green: 249.0 / 255.0, blue: 251.0 / 255.0).opacity(0.92)
            case .sidebarDivider: color = ink.opacity(0.10)
            case .sidebarSectionLabel: color = ink.opacity(0.48)
            case .sidebarValueText: color = ink.opacity(0.58)
            case .sidebarChevron: color = ink.opacity(0.32)
            case .sheetBackground: color = Color(red: 231.0 / 255.0, green: 232.0 / 255.0, blue: 237.0 / 255.0)
            case .sidebarBackground: color = Color(red: 221.0 / 255.0, green: 224.0 / 255.0, blue: 231.0 / 255.0)
            case .groupSurface: color = Color(red: 249.0 / 255.0, green: 249.0 / 255.0, blue: 251.0 / 255.0)
            case .groupBorder: color = ink.opacity(0.10)
            case .inactiveFill: color = ink.opacity(0.055)
            case .inactiveBorder: color = ink.opacity(0.11)
            case .hairline: color = ink.opacity(0.11)
            case .activeFill: color = slate
            case .activeBorder: color = Color(red: 35.0 / 255.0, green: 78.0 / 255.0, blue: 142.0 / 255.0).opacity(0.45)
            case .activeText: color = .white
            case .slateTint: color = slate
            case .slateText: color = Color(red: 29.0 / 255.0, green: 69.0 / 255.0, blue: 128.0 / 255.0)
            case .sliderFill: color = slate.opacity(0.20)
            case .sliderTrack: color = ink.opacity(0.065)
            case .textPrimary: color = Color(red: 22.0 / 255.0, green: 24.0 / 255.0, blue: 34.0 / 255.0)
            case .textSecondary: color = ink.opacity(0.58)
            case .textTertiary: color = ink.opacity(0.42)
            case .liveGreen: color = Color(red: 30.0 / 255.0, green: 142.0 / 255.0, blue: 90.0 / 255.0)
            case .quitIcon: color = quitRed
            case .quitConfirmFill: color = quitRed.opacity(0.16)
            case .quitConfirmBorder: color = quitRed.opacity(0.48)
            case .quitConfirmText: color = Color(red: 158.0 / 255.0, green: 35.0 / 255.0, blue: 35.0 / 255.0)
            }
            return color.resolve(in: environment)
        }

        let color: Color
        switch role {
        case .smokedBase: color = Color(red: 0.118, green: 0.118, blue: 0.140).opacity(0.78)
        case .smokedBorder: color = Color.white.opacity(0.16)
        case .sidebarSurface: color = Color(red: 0.098, green: 0.098, blue: 0.114).opacity(0.78)
        case .sidebarEdgeDivider: color = Color.white.opacity(0.14)
        case .sidebarGroupFill: color = Color(red: 0.145, green: 0.145, blue: 0.165).opacity(0.84)
        case .sidebarDivider: color = Color.white.opacity(0.11)
        case .sidebarSectionLabel: color = Color.white.opacity(0.50)
        case .sidebarValueText: color = Color.white.opacity(0.60)
        case .sidebarChevron: color = Color.white.opacity(0.32)
        case .sheetBackground: color = Color(red: 0.075, green: 0.075, blue: 0.086)
        case .sidebarBackground: color = Color(red: 0.098, green: 0.098, blue: 0.114)
        case .groupSurface: color = Color(red: 0.118, green: 0.118, blue: 0.133)
        case .groupBorder: color = Color.white.opacity(0.12)
        case .inactiveFill: color = Color.white.opacity(0.08)
        case .inactiveBorder: color = Color.white.opacity(0.12)
        case .hairline: color = Color.white.opacity(0.12)
        case .activeFill: color = Color(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0).opacity(0.28)
        case .activeBorder: color = Color(red: 168.0 / 255.0, green: 196.0 / 255.0, blue: 232.0 / 255.0).opacity(0.48)
        case .activeText: color = Color(red: 238.0 / 255.0, green: 244.0 / 255.0, blue: 252.0 / 255.0)
        case .slateTint: color = Color(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0)
        case .slateText: color = Color(red: 168.0 / 255.0, green: 196.0 / 255.0, blue: 232.0 / 255.0)
        case .sliderFill: color = Color(red: 134.0 / 255.0, green: 166.0 / 255.0, blue: 208.0 / 255.0).opacity(0.34)
        case .sliderTrack: color = Color.white.opacity(0.15)
        case .textPrimary: color = Color(red: 245.0 / 255.0, green: 245.0 / 255.0, blue: 247.0 / 255.0)
        case .textSecondary: color = Color.white.opacity(0.60)
        case .textTertiary: color = Color.white.opacity(0.40)
        case .liveGreen: color = Color(red: 0.239, green: 0.820, blue: 0.549)
        case .quitIcon: color = Color(red: 1.0, green: 105.0 / 255.0, blue: 97.0 / 255.0)
        case .quitConfirmFill: color = Color(red: 229.0 / 255.0, green: 72.0 / 255.0, blue: 77.0 / 255.0).opacity(0.34)
        case .quitConfirmBorder: color = Color(red: 1.0, green: 118.0 / 255.0, blue: 122.0 / 255.0).opacity(0.65)
        case .quitConfirmText: color = Color(red: 1.0, green: 229.0 / 255.0, blue: 230.0 / 255.0)
        }
        return color.resolve(in: environment)
    }
}

enum LumaPalette {
    static let smokedBase = Color(LumaMacDynamicColor(role: .smokedBase))
    static let smokedBorder = Color(LumaMacDynamicColor(role: .smokedBorder))

    static let sidebarSurface = Color(LumaMacDynamicColor(role: .sidebarSurface))
    static let sidebarEdgeDivider = Color(LumaMacDynamicColor(role: .sidebarEdgeDivider))
    static let sidebarGroupFill = Color(LumaMacDynamicColor(role: .sidebarGroupFill))
    static let sidebarDivider = Color(LumaMacDynamicColor(role: .sidebarDivider))
    static let sidebarSectionLabel = Color(LumaMacDynamicColor(role: .sidebarSectionLabel))
    static let sidebarValueText = Color(LumaMacDynamicColor(role: .sidebarValueText))
    static let sidebarChevron = Color(LumaMacDynamicColor(role: .sidebarChevron))

    static let sheetBackground = Color(LumaMacDynamicColor(role: .sheetBackground))
    static let sidebarBackground = Color(LumaMacDynamicColor(role: .sidebarBackground))
    static let groupSurface = Color(LumaMacDynamicColor(role: .groupSurface))
    static let groupBorder = Color(LumaMacDynamicColor(role: .groupBorder))

    static let inactiveFill = Color(LumaMacDynamicColor(role: .inactiveFill))
    static let inactiveBorder = Color(LumaMacDynamicColor(role: .inactiveBorder))
    static let hairline = Color(LumaMacDynamicColor(role: .hairline))

    static let activeFill = Color(LumaMacDynamicColor(role: .activeFill))
    static let activeBorder = Color(LumaMacDynamicColor(role: .activeBorder))
    static let activeText = Color(LumaMacDynamicColor(role: .activeText))
    static let slateTint = Color(LumaMacDynamicColor(role: .slateTint))
    static let slateText = Color(LumaMacDynamicColor(role: .slateText))
    static let sliderFill = Color(LumaMacDynamicColor(role: .sliderFill))
    static let sliderTrack = Color(LumaMacDynamicColor(role: .sliderTrack))

    static let textPrimary = Color(LumaMacDynamicColor(role: .textPrimary))
    static let textSecondary = Color(LumaMacDynamicColor(role: .textSecondary))
    static let textTertiary = Color(LumaMacDynamicColor(role: .textTertiary))

    static let liveGreen = Color(LumaMacDynamicColor(role: .liveGreen))
    static let quitIcon = Color(LumaMacDynamicColor(role: .quitIcon))
    static let quitConfirmFill = Color(LumaMacDynamicColor(role: .quitConfirmFill))
    static let quitConfirmBorder = Color(LumaMacDynamicColor(role: .quitConfirmBorder))
    static let quitConfirmText = Color(LumaMacDynamicColor(role: .quitConfirmText))
}
#else
enum LumaPalette {
    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        let uiColor = UIColor { traits in
            traits.userInterfaceStyle == .light ? light : dark
        }
        if #available(iOS 15.0, *) {
            return Color(uiColor: uiColor)
        } else {
            return Color(uiColor)
        }
    }

    private static let ink = UIColor(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 36.0 / 255.0, alpha: 1.0)
    private static let lightSlate = UIColor(red: 43.0 / 255.0, green: 94.0 / 255.0, blue: 168.0 / 255.0, alpha: 1.0)
    private static let lightQuitRed = UIColor(red: 201.0 / 255.0, green: 59.0 / 255.0, blue: 59.0 / 255.0, alpha: 1.0)

    // Smoked glass / floating card surface
    static let smokedBase = dynamic(
        light: UIColor(red: 249.0 / 255.0, green: 249.0 / 255.0, blue: 251.0 / 255.0, alpha: 0.92),
        dark: UIColor(red: 0.118, green: 0.118, blue: 0.140, alpha: 0.78)
    )
    static let smokedBorder = dynamic(
        light: ink.withAlphaComponent(0.11),
        dark: UIColor.white.withAlphaComponent(0.16)
    )

    // Traditional edge-docked native sidebar tokens (GameVault Charcoal dark / Cool Mist light)
    static let sidebarSurface = dynamic(
        light: UIColor(red: 221.0 / 255.0, green: 224.0 / 255.0, blue: 231.0 / 255.0, alpha: 0.92),
        dark: UIColor(red: 0.098, green: 0.098, blue: 0.114, alpha: 0.78)
    )
    static let sidebarEdgeDivider = dynamic(
        light: ink.withAlphaComponent(0.11),
        dark: UIColor.white.withAlphaComponent(0.14)
    )
    static let sidebarGroupFill = dynamic(
        light: UIColor(red: 249.0 / 255.0, green: 249.0 / 255.0, blue: 251.0 / 255.0, alpha: 0.94),
        dark: UIColor(red: 0.145, green: 0.145, blue: 0.165, alpha: 0.84)
    )
    static let sidebarDivider = dynamic(
        light: ink.withAlphaComponent(0.10),
        dark: UIColor.white.withAlphaComponent(0.11)
    )
    static let sidebarSectionLabel = dynamic(
        light: ink.withAlphaComponent(0.48),
        dark: UIColor.white.withAlphaComponent(0.50)
    )
    static let sidebarValueText = dynamic(
        light: ink.withAlphaComponent(0.58),
        dark: UIColor.white.withAlphaComponent(0.60)
    )
    static let sidebarChevron = dynamic(
        light: ink.withAlphaComponent(0.32),
        dark: UIColor.white.withAlphaComponent(0.32)
    )

    // Canvas & group surfaces (GameVault Charcoal dark / Cool Mist light)
    static let sheetBackground = dynamic(
        light: UIColor(red: 0.906, green: 0.910, blue: 0.929, alpha: 1.0),
        dark: UIColor(red: 0.075, green: 0.075, blue: 0.086, alpha: 1.0)
    )
    static let sidebarBackground = dynamic(
        light: UIColor(red: 221.0 / 255.0, green: 224.0 / 255.0, blue: 231.0 / 255.0, alpha: 1.0),
        dark: UIColor(red: 0.098, green: 0.098, blue: 0.114, alpha: 1.0)
    )
    static let groupSurface = dynamic(
        light: UIColor(red: 249.0 / 255.0, green: 249.0 / 255.0, blue: 251.0 / 255.0, alpha: 1.0),
        dark: UIColor(red: 0.118, green: 0.118, blue: 0.133, alpha: 1.0)
    )
    static let groupBorder = dynamic(
        light: ink.withAlphaComponent(0.10),
        dark: UIColor.white.withAlphaComponent(0.12)
    )

    // Inactive & separator surfaces
    static let inactiveFill = dynamic(
        light: ink.withAlphaComponent(0.055),
        dark: UIColor.white.withAlphaComponent(0.08)
    )
    static let inactiveBorder = dynamic(
        light: ink.withAlphaComponent(0.11),
        dark: UIColor.white.withAlphaComponent(0.12)
    )
    static let hairline = dynamic(
        light: ink.withAlphaComponent(0.11),
        dark: UIColor.white.withAlphaComponent(0.12)
    )

    // Muted Slate active tokens
    static let activeFill = dynamic(
        light: lightSlate,
        dark: UIColor(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0, alpha: 0.28)
    )
    static let activeBorder = dynamic(
        light: UIColor(red: 35.0 / 255.0, green: 78.0 / 255.0, blue: 142.0 / 255.0, alpha: 0.45),
        dark: UIColor(red: 168.0 / 255.0, green: 196.0 / 255.0, blue: 232.0 / 255.0, alpha: 0.48)
    )
    static let activeText = dynamic(
        light: .white,
        dark: UIColor(red: 238.0 / 255.0, green: 244.0 / 255.0, blue: 252.0 / 255.0, alpha: 1.0)
    )
    static let slateTint = dynamic(
        light: lightSlate,
        dark: UIColor(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0, alpha: 1.0)
    )
    static let slateText = dynamic(
        light: UIColor(red: 29.0 / 255.0, green: 69.0 / 255.0, blue: 128.0 / 255.0, alpha: 1.0),
        dark: UIColor(red: 168.0 / 255.0, green: 196.0 / 255.0, blue: 232.0 / 255.0, alpha: 1.0)
    )
    static let sliderFill = dynamic(
        light: lightSlate.withAlphaComponent(0.20),
        dark: UIColor(red: 134.0 / 255.0, green: 166.0 / 255.0, blue: 208.0 / 255.0, alpha: 0.34)
    )
    static let sliderTrack = dynamic(
        light: ink.withAlphaComponent(0.065),
        dark: UIColor.white.withAlphaComponent(0.15)
    )

    // Typography
    static let textPrimary = dynamic(
        light: UIColor(red: 22.0 / 255.0, green: 24.0 / 255.0, blue: 34.0 / 255.0, alpha: 1.0),
        dark: UIColor(red: 245.0 / 255.0, green: 245.0 / 255.0, blue: 247.0 / 255.0, alpha: 1.0)
    )
    static let textSecondary = dynamic(
        light: ink.withAlphaComponent(0.58),
        dark: UIColor.white.withAlphaComponent(0.60)
    )
    static let textTertiary = dynamic(
        light: ink.withAlphaComponent(0.42),
        dark: UIColor.white.withAlphaComponent(0.40)
    )

    // Semantic accents (used sparingly)
    static let liveGreen = dynamic(
        light: UIColor(red: 30.0 / 255.0, green: 142.0 / 255.0, blue: 90.0 / 255.0, alpha: 1.0),
        dark: UIColor(red: 0.239, green: 0.820, blue: 0.549, alpha: 1.0)
    )
    static let quitIcon = dynamic(
        light: lightQuitRed,
        dark: UIColor(red: 1.0, green: 105.0 / 255.0, blue: 97.0 / 255.0, alpha: 1.0)
    )
    static let quitConfirmFill = dynamic(
        light: lightQuitRed.withAlphaComponent(0.16),
        dark: UIColor(red: 229.0 / 255.0, green: 72.0 / 255.0, blue: 77.0 / 255.0, alpha: 0.34)
    )
    static let quitConfirmBorder = dynamic(
        light: lightQuitRed.withAlphaComponent(0.48),
        dark: UIColor(red: 1.0, green: 118.0 / 255.0, blue: 122.0 / 255.0, alpha: 0.65)
    )
    static let quitConfirmText = dynamic(
        light: UIColor(red: 158.0 / 255.0, green: 35.0 / 255.0, blue: 35.0 / 255.0, alpha: 1.0),
        dark: UIColor(red: 1.0, green: 229.0 / 255.0, blue: 230.0 / 255.0, alpha: 1.0)
    )
}
#endif

enum LumaHaptics {
    static func light() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    static func medium() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }

    static func selection() {
        #if canImport(UIKit)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }
}

extension View {
    @ViewBuilder
    func lumaTabularDigits() -> some View {
        if #available(iOS 15.0, *) {
            self.monospacedDigit()
        } else {
            self
        }
    }

    @ViewBuilder
    func lumaTint(_ color: Color) -> some View {
        if #available(iOS 15.0, *) {
            self.tint(color)
        } else {
            self
        }
    }
}

#if canImport(UIKit)
struct VisualEffectBlur: UIViewRepresentable {
    let style: UIBlurEffect.Style

    func makeUIView(context: Context) -> UIVisualEffectView {
        UIVisualEffectView(effect: UIBlurEffect(style: style))
    }

    func updateUIView(_ uiView: UIVisualEffectView, context: Context) {
        uiView.effect = UIBlurEffect(style: style)
    }
}
#elseif canImport(AppKit)
struct VisualEffectBlur: NSViewRepresentable {
    enum Style {
        case systemUltraThinMaterialDark
        case systemChromeMaterialDark
        case adaptiveMaterial
    }

    let style: Style

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .withinWindow
        view.state = .active
        apply(style, to: view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        apply(style, to: nsView)
    }

    private func apply(_ style: Style, to view: NSVisualEffectView) {
        switch style {
        case .systemUltraThinMaterialDark:
            view.appearance = NSAppearance(named: .darkAqua)
            view.material = .hudWindow
        case .systemChromeMaterialDark:
            view.appearance = NSAppearance(named: .darkAqua)
            view.material = .sidebar
        case .adaptiveMaterial:
            view.appearance = nil
            view.material = .popover
        }
    }
}
#endif

struct LumaSmokedGlassModifier: ViewModifier {
    var cornerRadius: CGFloat = 24
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        #if os(macOS)
        let isLight = colorScheme == .light
        content
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .background(
                ZStack {
                    VisualEffectBlur(style: isLight ? .adaptiveMaterial : .systemUltraThinMaterialDark)
                    LumaPalette.smokedBase
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(LumaPalette.smokedBorder, lineWidth: 0.5)
            )
            .shadow(
                color: isLight ? Color.black.opacity(0.10) : Color.black.opacity(0.50),
                radius: isLight ? 20 : 28,
                x: 0,
                y: isLight ? 8 : 14
            )
        #else
        let isLight = colorScheme == .light
        content
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .background(
                ZStack {
                    VisualEffectBlur(style: isLight ? .systemUltraThinMaterialLight : .systemUltraThinMaterialDark)
                    LumaPalette.smokedBase
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(LumaPalette.smokedBorder, lineWidth: 0.5)
            )
            .shadow(
                color: isLight ? Color.black.opacity(0.12) : Color.black.opacity(0.45),
                radius: isLight ? 18 : 26,
                x: 0,
                y: isLight ? 8 : 14
            )
        #endif
    }
}

struct LumaSidebarModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let isLight = colorScheme == .light
        content
            .background(
                ZStack {
                    #if os(macOS)
                    VisualEffectBlur(style: isLight ? .adaptiveMaterial : .systemChromeMaterialDark)
                    #else
                    VisualEffectBlur(style: isLight ? .systemChromeMaterialLight : .systemChromeMaterialDark)
                    #endif
                    LumaPalette.sidebarSurface
                }
            )
            .overlay(
                Rectangle()
                    .fill(LumaPalette.sidebarEdgeDivider)
                    .frame(width: 0.5),
                alignment: .trailing
            )
            .shadow(
                color: isLight ? Color.black.opacity(0.14) : Color.black.opacity(0.42),
                radius: isLight ? 18 : 22,
                x: 6,
                y: 0
            )
    }
}

struct LumaSmokedCapsuleModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let isLight = colorScheme == .light
        content
            .background(
                ZStack {
                    #if os(macOS)
                    VisualEffectBlur(style: isLight ? .adaptiveMaterial : .systemUltraThinMaterialDark)
                    #else
                    VisualEffectBlur(style: isLight ? .systemUltraThinMaterialLight : .systemUltraThinMaterialDark)
                    #endif
                    LumaPalette.smokedBase
                }
                .clipShape(Capsule())
            )
            .overlay(
                Capsule()
                    .strokeBorder(LumaPalette.smokedBorder, lineWidth: 0.5)
            )
            .shadow(
                color: isLight ? Color.black.opacity(0.12) : Color.black.opacity(0.45),
                radius: isLight ? 16 : 24,
                x: 0,
                y: isLight ? 6 : 12
            )
    }
}

struct LumaFocusRingModifier: ViewModifier {
    let isFocused: Bool
    var cornerRadius: CGFloat = 12

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(isFocused ? LumaPalette.activeBorder : Color.clear, lineWidth: isFocused ? 1.5 : 0)
            )
            .animation(.easeOut(duration: 0.14), value: isFocused)
    }
}

struct LumaCapsuleSlider: View {
    var title: String = ""
    var systemImage: String? = nil
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double? = nil
    var valueText: String = ""
    var height: CGFloat = 40
    var cornerRadius: CGFloat = 13
    var compactTrackOnly: Bool = false
    var isFocused: Bool = false
    var trackFill: Color = LumaPalette.sliderTrack
    var trackBorder: Color = LumaPalette.inactiveBorder
    var onEditingChanged: ((Bool) -> Void)? = nil
    var onChange: ((Double) -> Void)? = nil

    @State private var isDragging = false
    @State private var lastEmittedValue: Double?

    private var clampedFraction: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        return CGFloat((clamped - range.lowerBound) / span)
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let fillWidth = max(0, min(width, width * clampedFraction))

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(trackFill)

                if fillWidth > 0 {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(LumaPalette.sliderFill)
                        .frame(width: fillWidth)
                        .overlay(
                            Rectangle()
                                .fill(LumaPalette.slateTint.opacity(0.45))
                                .frame(width: 1)
                                .opacity(clampedFraction > 0.02 ? 1 : 0),
                            alignment: .trailing
                        )
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                }

                if !compactTrackOnly {
                    HStack(spacing: 8) {
                        if let systemImage {
                            Image(systemName: systemImage)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(LumaPalette.slateText)
                                .frame(width: 16)
                        }
                        Text(title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(LumaPalette.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(valueText)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(LumaPalette.slateText)
                            .lumaTabularDigits()
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 13)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isFocused ? LumaPalette.activeBorder : trackBorder,
                        lineWidth: isFocused ? 1.5 : 0.5
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !isDragging {
                            isDragging = true
                            lastEmittedValue = value
                            onEditingChanged?(true)
                        }
                        let next = resolvedValue(forX: gesture.location.x, width: width)
                        if lastEmittedValue != next {
                            lastEmittedValue = next
                            value = next
                            if step != nil {
                                LumaHaptics.selection()
                            }
                            onChange?(next)
                        }
                    }
                    .onEnded { gesture in
                        let next = resolvedValue(forX: gesture.location.x, width: width)
                        if value != next {
                            value = next
                            onChange?(next)
                        }
                        isDragging = false
                        lastEmittedValue = nil
                        onEditingChanged?(false)
                    }
            )
        }
        .frame(height: height)
    }

    private func resolvedValue(forX x: CGFloat, width: CGFloat) -> Double {
        let fraction = Double(min(max(x / max(width, 1), 0), 1))
        let raw = range.lowerBound + fraction * (range.upperBound - range.lowerBound)
        let candidate: Double
        if let step, step > 0 {
            candidate = range.lowerBound + ((raw - range.lowerBound) / step).rounded() * step
        } else {
            candidate = raw
        }
        return min(max(candidate, range.lowerBound), range.upperBound)
    }
}

struct LumaSegmentedBar<Value: Hashable>: View {
    let options: [SettingsPickerOption<Value>]
    @Binding var selection: Value
    var trackFill: Color = LumaPalette.inactiveFill
    var trackBorder: Color = LumaPalette.hairline
    var onChange: ((Value) -> Void)? = nil

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options) { option in
                let isSelected = selection == option.value
                Button {
                    guard option.isEnabled else { return }
                    LumaHaptics.selection()
                    selection = option.value
                    onChange?(option.value)
                } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundColor(
                            !option.isEnabled
                                ? LumaPalette.textTertiary
                                : (isSelected ? LumaPalette.activeText : LumaPalette.textSecondary)
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? LumaPalette.activeFill : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(isSelected ? LumaPalette.activeBorder : Color.clear, lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!option.isEnabled)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(trackFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(trackBorder, lineWidth: 0.5)
        )
    }
}

struct LumaFullScreenContainer<Content: View>: View {
    @ViewBuilder let content: (_ fullSize: CGSize, _ insets: EdgeInsets) -> Content

    var body: some View {
        GeometryReader { safeGeo in
            let insets = safeGeo.safeAreaInsets
            let fullSize = CGSize(
                width: safeGeo.size.width + insets.leading + insets.trailing,
                height: safeGeo.size.height + insets.top + insets.bottom
            )
            content(fullSize, insets)
                .frame(width: fullSize.width, height: fullSize.height)
                .position(
                    x: fullSize.width / 2 - insets.leading,
                    y: fullSize.height / 2 - insets.top
                )
        }
    }
}
#endif
