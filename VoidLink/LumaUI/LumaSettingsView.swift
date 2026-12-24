//
//  LumaSettingsView.swift
//  Luma
//

#if !os(tvOS)
import SwiftUI
import UIKit

private enum LumaDrawerSubpage: Hashable {
    case video
    case audio
    case overlaySystem
    case controller
    case touch

    var title: String {
        switch self {
        case .video: return "Video"
        case .audio: return "Audio"
        case .overlaySystem: return "Overlay & System"
        case .controller: return "Controller"
        case .touch: return "Touch & Keyboard"
        }
    }
}

// MARK: - Native Inset-Grouped Sidebar Primitives

private struct LumaDrawerSectionHeader: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 12, weight: .regular))
            .tracking(0.35)
            .foregroundColor(LumaPalette.sidebarSectionLabel)
            .padding(.leading, 14)
    }
}

private struct LumaDrawerGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LumaPalette.sidebarGroupFill)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct LumaDrawerSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LumaDrawerSectionHeader(title: title)
            LumaDrawerGroup {
                content
            }
        }
    }
}

private struct LumaDrawerDivider: View {
    var leadingInset: CGFloat = 14

    var body: some View {
        Rectangle()
            .fill(LumaPalette.sidebarDivider)
            .frame(height: 0.5)
            .padding(.leading, leadingInset)
    }
}

private struct LumaDrawerFocusHighlight: ViewModifier {
    let isFocused: Bool
    var cornerRadius: CGFloat = 10

    func body(content: Content) -> some View {
        content
            .background(isFocused ? LumaPalette.activeFill.opacity(0.55) : Color.clear)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(isFocused ? LumaPalette.activeBorder : Color.clear, lineWidth: isFocused ? 1 : 0)
                    .padding(2)
            )
    }
}

private struct LumaDrawerCategoryRow: View {
    let title: String
    let summary: String
    let systemImage: String
    var compact: Bool = false
    var isFocused: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundColor(LumaPalette.slateText)
                    .frame(width: 24, alignment: .center)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15.5, weight: .regular))
                        .foregroundColor(LumaPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                    Text(summary)
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundColor(LumaPalette.sidebarValueText)
                        .lumaTabularDigits()
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(LumaPalette.sidebarChevron)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, compact ? 8 : 10)
            .frame(minHeight: compact ? 50 : 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(LumaDrawerFocusHighlight(isFocused: isFocused))
    }
}

private struct LumaDrawerToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @ObservedObject var model: SettingsItemModel<Bool>
    var isFocused: Bool = false
    var onChange: ((Bool) -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(LumaPalette.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(LumaPalette.sidebarValueText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(
                "",
                isOn: Binding(
                    get: { model.value },
                    set: { newValue in
                        LumaHaptics.selection()
                        model.value = newValue
                        onChange?(newValue)
                    }
                )
            )
            .labelsHidden()
            .toggleStyle(SwitchToggleStyle(tint: LumaPalette.slateTint))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, subtitle == nil ? 7 : 9)
        .frame(minHeight: 46)
        .modifier(LumaDrawerFocusHighlight(isFocused: isFocused))
    }
}

private struct LumaDrawerMenuRow<Value: Hashable>: View {
    let title: String
    var subtitle: String? = nil
    let options: [SettingsPickerOption<Value>]
    @ObservedObject var model: SettingsItemModel<Value>
    var isFocused: Bool = false
    var onChange: ((Value) -> Void)? = nil

    private var currentTitle: String {
        options.first(where: { $0.value == model.value })?.title ?? ""
    }

    var body: some View {
        Menu {
            ForEach(options) { option in
                Button {
                    guard option.isEnabled else { return }
                    LumaHaptics.selection()
                    model.value = option.value
                    onChange?(option.value)
                } label: {
                    HStack {
                        Text(option.title)
                        if option.value == model.value {
                            Image(systemName: "checkmark")
                        }
                    }
                }
                .disabled(!option.isEnabled)
            }
        } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(LumaPalette.textPrimary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(LumaPalette.sidebarValueText)
                            .lumaTabularDigits()
                            .lineLimit(1)
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 10)
                HStack(spacing: 4) {
                    Text(currentTitle)
                        .font(.system(size: 14.5, weight: .regular))
                        .foregroundColor(LumaPalette.sidebarValueText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(LumaPalette.sidebarChevron)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, subtitle == nil ? 9 : 10)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .modifier(LumaDrawerFocusHighlight(isFocused: isFocused))
    }
}

private struct LumaDrawerSegmentRow<Value: Hashable>: View {
    let title: String
    let options: [SettingsPickerOption<Value>]
    @ObservedObject var model: SettingsItemModel<Value>
    var isFocused: Bool = false
    var onChange: ((Value) -> Void)? = nil

    var body: some View {
        if options.count <= 3 && options.allSatisfy(\.isEnabled) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(LumaPalette.textPrimary)
                    .lineLimit(1)
                Picker(
                    "",
                    selection: Binding(
                        get: { model.value },
                        set: { newValue in
                            guard newValue != model.value else { return }
                            LumaHaptics.selection()
                            model.value = newValue
                            onChange?(newValue)
                        }
                    )
                ) {
                    ForEach(options) { option in
                        Text(option.title).tag(option.value)
                    }
                }
                .pickerStyle(SegmentedPickerStyle())
                .labelsHidden()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 46)
            .modifier(LumaDrawerFocusHighlight(isFocused: isFocused))
        } else {
            LumaDrawerMenuRow(
                title: title,
                options: options,
                model: model,
                isFocused: isFocused,
                onChange: onChange
            )
        }
    }
}

private struct LumaDrawerSliderRow: View {
    let title: String
    @ObservedObject var model: SettingsItemModel<Double>
    let range: ClosedRange<Double>
    var step: Double? = nil
    let valueFormatter: (Double) -> String
    var isFocused: Bool = false
    var onEditingChanged: ((Bool) -> Void)? = nil
    var onChange: ((Double) -> Void)? = nil

    private var sliderBinding: Binding<Double> {
        Binding(
            get: { min(max(model.value, range.lowerBound), range.upperBound) },
            set: { newValue in
                model.value = newValue
                onChange?(newValue)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(LumaPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                Spacer(minLength: 8)
                Text(valueFormatter(model.value))
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(LumaPalette.sidebarValueText)
                    .lumaTabularDigits()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            if let step {
                Slider(
                    value: sliderBinding,
                    in: range,
                    step: step,
                    onEditingChanged: { editing in
                        onEditingChanged?(editing)
                    }
                )
                .lumaTint(LumaPalette.slateTint)
            } else {
                Slider(
                    value: sliderBinding,
                    in: range,
                    onEditingChanged: { editing in
                        onEditingChanged?(editing)
                    }
                )
                .lumaTint(LumaPalette.slateTint)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .modifier(LumaDrawerFocusHighlight(isFocused: isFocused))
    }
}

private struct LumaDrawerDisclosureRow: View {
    let title: String
    var detailText: String? = nil
    var isFocused: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            LumaHaptics.light()
            action()
        } label: {
            HStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(LumaPalette.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                Spacer(minLength: 10)
                if let detailText, !detailText.isEmpty {
                    Text(detailText)
                        .font(.system(size: 14.5, weight: .regular))
                        .foregroundColor(LumaPalette.sidebarValueText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.trailing, 6)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(LumaPalette.sidebarChevron)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(LumaDrawerFocusHighlight(isFocused: isFocused))
    }
}

private struct LumaDrawerAdvancedGroup<Content: View>: View {
    let title: String
    let isExpanded: Bool
    var isFocused: Bool = false
    let onToggle: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        LumaDrawerGroup {
            Button {
                LumaHaptics.selection()
                onToggle()
            } label: {
                HStack {
                    Text(title)
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(LumaPalette.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(LumaPalette.sidebarChevron)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(LumaDrawerFocusHighlight(isFocused: isFocused))

            if isExpanded {
                LumaDrawerDivider()
                content
            }
        }
    }
}

private struct LumaLegacySettingsWrapper: View {
    @ObservedObject var session: SettingsSession
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Legacy VoidLink List")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(LumaPalette.textPrimary)
                Spacer()
                Button {
                    LumaHaptics.light()
                    onClose()
                } label: {
                    Text("Done")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(LumaPalette.slateText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(LumaPalette.sheetBackground)

            Rectangle()
                .fill(LumaPalette.hairline)
                .frame(height: 0.5)

            SettingsRootView(store: session)
                .background(LumaPalette.sheetBackground)
        }
        .background(LumaPalette.sheetBackground.ignoresSafeArea())
    }
}

// MARK: - Traditional Edge-Docked Native Sidebar (Leading Edge)

struct LumaSettingsRootView: View {
    @ObservedObject var session: SettingsSession
    @ObservedObject var gamepadRouter: LumaGamepadRouter
    let isInStream: Bool
    let onDismiss: () -> Void
    let onManageProfiles: () -> Void
    let onEditLayout: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    @State private var activeSubpage: LumaDrawerSubpage? = nil
    @State private var showMoreOptions = false
    @State private var swipeBackOffset: CGFloat = 0
    @State private var isDraggingBack = false
    @State private var isPresented = false
    @State private var isDismissing = false
    @State private var showingLegacySettings = false
    @State private var activeProfileName: String = OSCProfilesManager.sharedManager(.zero).getSelectedProfile().name

    @ObservedObject private var resolutionModel: SettingsItemModel<Int>
    @ObservedObject private var usesCustomResolutionModel: SettingsItemModel<Bool>
    @ObservedObject private var frameRateModel: SettingsItemModel<Int>
    @ObservedObject private var bitrateModel: SettingsItemModel<Double>
    @ObservedObject private var hdrModel: SettingsItemModel<Bool>
    @ObservedObject private var codecModel: SettingsItemModel<Int>
    @ObservedObject private var localVolumeModel: SettingsItemModel<Double>
    @ObservedObject private var audioConfigModel: SettingsItemModel<Int>
    @ObservedObject private var redirectMicModel: SettingsItemModel<Bool>
    @ObservedObject private var statsOverlayModel: SettingsItemModel<Int>
    @ObservedObject private var pipModel: SettingsItemModel<Bool>
    @ObservedObject private var bgTimerModel: SettingsItemModel<Double>
    @ObservedObject private var emulatedCtrlModel: SettingsItemModel<Int>
    @ObservedObject private var swapABXYModel: SettingsItemModel<Bool>
    @ObservedObject private var gyroModeModel: SettingsItemModel<Int>
    @ObservedObject private var streamingNavModel: SettingsItemModel<Bool>
    @ObservedObject private var touchModeModel: SettingsItemModel<Int>

    init(
        session: SettingsSession,
        gamepadRouter: LumaGamepadRouter,
        isInStream: Bool,
        onDismiss: @escaping () -> Void,
        onManageProfiles: @escaping () -> Void,
        onEditLayout: @escaping () -> Void
    ) {
        self.session = session
        self.gamepadRouter = gamepadRouter
        self.isInStream = isInStream
        self.onDismiss = onDismiss
        self.onManageProfiles = onManageProfiles
        self.onEditLayout = onEditLayout
        self.resolutionModel = session.itemRegistry.resolution
        self.usesCustomResolutionModel = session.itemRegistry.usesCustomResolution
        self.frameRateModel = session.itemRegistry.frameRate
        self.bitrateModel = session.itemRegistry.bitrate
        self.hdrModel = session.itemRegistry.hdr
        self.codecModel = session.itemRegistry.codec
        self.localVolumeModel = session.itemRegistry.localVolume
        self.audioConfigModel = session.itemRegistry.audioConfig
        self.redirectMicModel = session.itemRegistry.redirectMic
        self.statsOverlayModel = session.itemRegistry.statsOverlay
        self.pipModel = session.itemRegistry.pictureInPicture
        self.bgTimerModel = session.itemRegistry.backgroundSessionTimer
        self.emulatedCtrlModel = session.itemRegistry.emulatedControllerType
        self.swapABXYModel = session.itemRegistry.swapABXY
        self.gyroModeModel = session.itemRegistry.gyroMode
        self.streamingNavModel = session.itemRegistry.streamingControllerNavigation
        self.touchModeModel = session.itemRegistry.touchMode
    }

    var body: some View {
        LumaFullScreenContainer { fullSize, insets in
            let contentLeading: CGFloat = max(insets.leading, 16)
            let contentTrailing: CGFloat = 16
            let isPadLayout = min(fullSize.width, fullSize.height) >= 600
            let isShortHeight = fullSize.height < 520
            let sidebarWidth: CGFloat = {
                if isPadLayout {
                    let target = contentLeading + 328 + contentTrailing
                    return min(target, fullSize.width - 72)
                } else if fullSize.width > fullSize.height {
                    let target = contentLeading + 308 + contentTrailing
                    return min(target, fullSize.width - 140)
                } else {
                    return min(fullSize.width - 48, 360)
                }
            }()
            let headerTop: CGFloat = max(insets.top + 4, 12)
            let scrollBottom: CGFloat = max(insets.bottom + 14, 24)

            ZStack(alignment: .leading) {
                Color.black.opacity(isPresented ? (colorScheme == .light ? 0.24 : 0.42) : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismissDrawer()
                    }

                VStack(spacing: 0) {
                    drawerHeader(leading: contentLeading, trailing: contentTrailing, topInset: headerTop)

                    Rectangle()
                        .fill(LumaPalette.sidebarDivider)
                        .frame(height: 0.5)

                    drawerNavigationStack(
                        sidebarWidth: sidebarWidth,
                        contentLeading: contentLeading,
                        contentTrailing: contentTrailing,
                        scrollBottom: scrollBottom,
                        isShortHeight: isShortHeight
                    )

                    if gamepadRouter.isControllerConnected {
                        Rectangle()
                            .fill(LumaPalette.sidebarDivider)
                            .frame(height: 0.5)
                        Text(activeSubpage == nil ? "D-Pad Move  ·  A Open  ·  B Close" : "D-Pad Move  ·  ←/→ Adjust  ·  B Back")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(LumaPalette.sidebarValueText)
                            .padding(.leading, contentLeading)
                            .padding(.trailing, contentTrailing)
                            .padding(.top, 8)
                            .padding(.bottom, max(insets.bottom, 8))
                    }
                }
                .frame(width: sidebarWidth, height: fullSize.height)
                .modifier(LumaSidebarModifier())
                .offset(x: isPresented ? 0 : -(sidebarWidth + 16))
            }
            .frame(width: fullSize.width, height: fullSize.height, alignment: .leading)
        }
        .preferredColorScheme(isInStream ? .dark : nil)
        .sheet(isPresented: $showingLegacySettings) {
            LumaLegacySettingsWrapper(session: session) {
                showingLegacySettings = false
            }
        }
        .onAppear {
            activeProfileName = OSCProfilesManager.sharedManager(.zero).getSelectedProfile().name
            withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                isPresented = true
            }
            syncGamepadItems()
        }
        .onChange(of: activeSubpage) { _ in
            syncGamepadItems()
        }
        .onChange(of: showMoreOptions) { _ in
            syncGamepadItems()
        }
        .onChange(of: codecModel.value) { _ in
            syncGamepadItems()
        }
        .onChange(of: redirectMicModel.value) { _ in
            syncGamepadItems()
        }
        .onChange(of: streamingNavModel.value) { _ in
            syncGamepadItems()
        }
        .onChange(of: gyroModeModel.value) { _ in
            syncGamepadItems()
        }
        .onChange(of: showingLegacySettings) { isOpen in
            if !isOpen {
                syncGamepadItems()
            }
        }
    }

    // MARK: - Header

    private func drawerHeader(leading: CGFloat, trailing: CGFloat, topInset: CGFloat) -> some View {
        HStack(spacing: 10) {
            ZStack(alignment: .leading) {
                if activeSubpage == nil {
                    Text("Settings")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(LumaPalette.textPrimary)
                        .lineLimit(1)
                        .transition(
                            .asymmetric(
                                insertion: .move(edge: .leading).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            )
                        )
                        .zIndex(0)
                }

                if activeSubpage != nil {
                    Button {
                        popToRoot()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 15, weight: .semibold))
                            Text("Settings")
                                .font(.system(size: 16, weight: .regular))
                        }
                        .foregroundColor(LumaPalette.slateText)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .trailing).combined(with: .opacity)
                        )
                    )
                    .zIndex(1)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .clipped()

            Button {
                dismissDrawer()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundColor(LumaPalette.sidebarChevron)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Settings")
        }
        .padding(.leading, leading)
        .padding(.trailing, trailing)
        .padding(.top, topInset)
        .padding(.bottom, 10)
    }

    // MARK: - 2-Layer Side-by-Side Push/Pop Navigation

    private func drawerNavigationStack(
        sidebarWidth: CGFloat,
        contentLeading: CGFloat,
        contentTrailing: CGFloat,
        scrollBottom: CGFloat,
        isShortHeight: Bool
    ) -> some View {
        let rootProgress = Double(min(max(swipeBackOffset / max(sidebarWidth, 1), 0), 1))

        return ZStack(alignment: .topLeading) {
            ScrollView(.vertical, showsIndicators: false) {
                rootPage(isShortHeight: isShortHeight)
                    .padding(.leading, contentLeading)
                    .padding(.trailing, contentTrailing)
                    .padding(.top, isShortHeight ? 12 : 16)
                    .padding(.bottom, scrollBottom)
            }
            .frame(width: sidebarWidth)
            .frame(maxHeight: .infinity)
            .offset(x: activeSubpage == nil ? 0 : (-sidebarWidth + swipeBackOffset))
            .opacity(activeSubpage == nil ? 1.0 : (0.35 + 0.65 * rootProgress))
            .allowsHitTesting(activeSubpage == nil)
            .zIndex(0)

            if let subpage = activeSubpage {
                ScrollView(.vertical, showsIndicators: false) {
                    subpageBody(for: subpage)
                        .padding(.leading, contentLeading)
                        .padding(.trailing, contentTrailing)
                        .padding(.top, isShortHeight ? 10 : 14)
                        .padding(.bottom, scrollBottom)
                }
                .frame(width: sidebarWidth)
                .frame(maxHeight: .infinity)
                .id(subpage)
                .offset(x: swipeBackOffset)
                .transition(.move(edge: .trailing))
                .zIndex(1)
                .simultaneousGesture(
                    edgeSwipeBackGesture(drawerWidth: sidebarWidth, edgeThreshold: contentLeading + 12)
                )
            }
        }
        .frame(width: sidebarWidth)
        .frame(maxHeight: .infinity)
        .clipped()
    }

    private func pushSubpage(_ subpage: LumaDrawerSubpage) {
        LumaHaptics.light()
        swipeBackOffset = 0
        isDraggingBack = false
        showMoreOptions = false
        withAnimation(.spring(response: 0.34, dampingFraction: 0.90)) {
            activeSubpage = subpage
        }
    }

    private func popToRoot() {
        guard activeSubpage != nil else { return }
        LumaHaptics.light()
        isDraggingBack = false
        withAnimation(.spring(response: 0.32, dampingFraction: 0.92)) {
            activeSubpage = nil
        }
    }

    private func edgeSwipeBackGesture(drawerWidth: CGFloat, edgeThreshold: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                if !isDraggingBack {
                    if value.startLocation.x < edgeThreshold &&
                        value.translation.width > 10 &&
                        value.translation.width > abs(value.translation.height) * 1.35 {
                        isDraggingBack = true
                    } else {
                        return
                    }
                }
                swipeBackOffset = max(0, value.translation.width)
            }
            .onEnded { value in
                guard isDraggingBack else { return }
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                isDraggingBack = false
                if dx > drawerWidth * 0.28 || predicted > drawerWidth * 0.45 {
                    popToRoot()
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                        swipeBackOffset = 0
                    }
                }
            }
    }

    // MARK: - Live Summaries

    private var resolutionShortLabel: String {
        if usesCustomResolutionModel.value {
            return "Custom"
        }
        switch resolutionModel.value {
        case 0: return "720p"
        case 1: return "1080p"
        case 2: return "4K"
        case 3: return "Safe Area"
        case 4: return "Full Screen"
        default: return session.resolutionText
        }
    }

    private var videoSummary: String {
        var parts = [
            resolutionShortLabel,
            "\(frameRateModel.value) FPS",
            "\(Int((bitrateModel.value / 1000).rounded())) Mbps"
        ]
        if hdrModel.value && codecModel.value != 1 && Utils.hdrSupported() {
            parts.append("HDR")
        }
        return parts.joined(separator: " · ")
    }

    private var audioSummary: String {
        let channels = session.audioConfigOptions.first(where: { $0.value == audioConfigModel.value })?.title ?? "Stereo"
        var parts = [
            "\(Int(localVolumeModel.value.rounded()))%",
            channels
        ]
        if redirectMicModel.value {
            parts.append("Mic On")
        }
        return parts.joined(separator: " · ")
    }

    private var overlaySystemSummary: String {
        let perfLabel: String
        switch statsOverlayModel.value {
        case StatsOverlayLevel.simplified.rawValue:
            perfLabel = "Perf Compact"
        case StatsOverlayLevel.detailed.rawValue:
            perfLabel = "Perf Full"
        default:
            perfLabel = "Perf Off"
        }

        var parts = [perfLabel]
        if session.pipEnabled && pipModel.value {
            parts.append("PiP")
        } else if bgTimerModel.value > 0 {
            parts.append("Keep-Alive \(backgroundTimerText(bgTimerModel.value))")
        }
        return parts.joined(separator: " · ")
    }

    private var controllerSummary: String {
        let base = session.emulatedControllerTypeOptions.first(where: { $0.value == emulatedCtrlModel.value })?.title ?? "Controller"
        var parts = [base]
        if swapABXYModel.value {
            parts.append("Swapped")
        }
        if gyroModeModel.value != GyroMode.off.rawValue {
            parts.append("Gyro")
        }
        return parts.joined(separator: " · ")
    }

    private var touchSummary: String {
        let mode = session.touchModeOptions.first(where: { $0.value == touchModeModel.value })?.title ?? "Touch"
        if !activeProfileName.isEmpty {
            return "\(mode) · \(activeProfileName)"
        }
        return mode
    }

    // MARK: - Root Page

    private func rootPage(isShortHeight: Bool) -> some View {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"

        return VStack(alignment: .leading, spacing: isShortHeight ? 16 : 22) {
            LumaDrawerSection(title: "Streaming") {
                LumaDrawerCategoryRow(
                    title: "Video",
                    summary: videoSummary,
                    systemImage: "display",
                    compact: isShortHeight,
                    isFocused: gamepadRouter.isFocused("root.video")
                ) {
                    pushSubpage(.video)
                }
                LumaDrawerDivider(leadingInset: 48)
                LumaDrawerCategoryRow(
                    title: "Audio",
                    summary: audioSummary,
                    systemImage: "speaker.wave.2",
                    compact: isShortHeight,
                    isFocused: gamepadRouter.isFocused("root.audio")
                ) {
                    pushSubpage(.audio)
                }
                LumaDrawerDivider(leadingInset: 48)
                LumaDrawerCategoryRow(
                    title: "Overlay & System",
                    summary: overlaySystemSummary,
                    systemImage: "gauge",
                    compact: isShortHeight,
                    isFocused: gamepadRouter.isFocused("root.overlay")
                ) {
                    pushSubpage(.overlaySystem)
                }
            }

            LumaDrawerSection(title: "Controls") {
                LumaDrawerCategoryRow(
                    title: "Controller",
                    summary: controllerSummary,
                    systemImage: "gamecontroller",
                    compact: isShortHeight,
                    isFocused: gamepadRouter.isFocused("root.controller")
                ) {
                    pushSubpage(.controller)
                }
                LumaDrawerDivider(leadingInset: 48)
                LumaDrawerCategoryRow(
                    title: "Touch & Keyboard",
                    summary: touchSummary,
                    systemImage: "hand.tap",
                    compact: isShortHeight,
                    isFocused: gamepadRouter.isFocused("root.touch")
                ) {
                    pushSubpage(.touch)
                }
            }

            Text("Luma \(version) (\(build))")
                .font(.system(size: 12, weight: .regular))
                .foregroundColor(LumaPalette.sidebarSectionLabel)
                .padding(.leading, 14)
        }
    }

    // MARK: - Subpages

    @ViewBuilder
    private func subpageBody(for subpage: LumaDrawerSubpage) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(subpage.title)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(LumaPalette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.leading, 2)
                .padding(.bottom, -6)

            switch subpage {
            case .video:
                videoPage
            case .audio:
                audioPage
            case .overlaySystem:
                overlaySystemPage
            case .controller:
                controllerPage
            case .touch:
                touchPage
            }
        }
    }

    private var videoPage: some View {
        let showHDR = !isInStream && codecModel.value != 1 && Utils.hdrSupported()
        let showYUV = !isInStream && codecModel.value != 3

        return VStack(alignment: .leading, spacing: 22) {
            LumaDrawerSection(title: "Quality") {
                if !isInStream {
                    LumaDrawerMenuRow(
                        title: "Resolution",
                        subtitle: session.resolutionText,
                        options: session.resolutionOptions,
                        model: session.itemRegistry.resolution,
                        isFocused: gamepadRouter.isFocused("vid.resolution"),
                        onChange: { _ in
                            session.itemRegistry.usesCustomResolution.value = false
                            session.updateBitrateForCurrentResolutionAndFrameRate()
                        }
                    )
                    LumaDrawerDivider()
                    LumaDrawerMenuRow(
                        title: "Frame Rate",
                        options: session.frameRateOptions,
                        model: session.itemRegistry.frameRate,
                        isFocused: gamepadRouter.isFocused("vid.fps"),
                        onChange: { _ in
                            session.updateBitrateForCurrentResolutionAndFrameRate()
                        }
                    )
                    LumaDrawerDivider()
                }

                LumaDrawerSliderRow(
                    title: "Bitrate",
                    model: session.itemRegistry.bitrateSliderPosition,
                    range: 0...Double(max(settingsBitrateTable.count - 1, 1)),
                    step: 1,
                    valueFormatter: { pos in
                        let idx = min(max(Int(pos.rounded()), 0), settingsBitrateTable.count - 1)
                        return String(format: "%.0f Mbps", settingsBitrateTable[idx] / 1000)
                    },
                    isFocused: gamepadRouter.isFocused("vid.bitrate"),
                    onEditingChanged: { editing in
                        if !editing && isInStream {
                            _ = session.effectiveMainFrameController?.request(forBitrate: Int(session.itemRegistry.bitrate.value.rounded()))
                        }
                    },
                    onChange: { newValue in
                        session.setBitrateSliderPosition(newValue)
                    }
                )

                if showHDR {
                    LumaDrawerDivider()
                    LumaDrawerToggleRow(
                        title: "HDR",
                        subtitle: "10-bit High Dynamic Range",
                        model: session.itemRegistry.hdr,
                        isFocused: gamepadRouter.isFocused("vid.hdr")
                    )
                }

                if isInStream {
                    LumaDrawerDivider()
                    LumaDrawerSegmentRow(
                        title: "Frame Pacing",
                        options: session.framePacingOptions,
                        model: session.itemRegistry.framePacing,
                        isFocused: gamepadRouter.isFocused("vid.pacing"),
                        onChange: { value in
                            session.setFramePacing(value)
                        }
                    )
                }
            }

            if !isInStream {
                LumaDrawerAdvancedGroup(
                    title: "Advanced",
                    isExpanded: showMoreOptions,
                    isFocused: gamepadRouter.isFocused("vid.more"),
                    onToggle: {
                        withAnimation(.easeOut(duration: 0.20)) {
                            showMoreOptions.toggle()
                        }
                    }
                ) {
                    LumaDrawerMenuRow(
                        title: "Codec",
                        options: session.codecOptions,
                        model: session.itemRegistry.codec,
                        isFocused: gamepadRouter.isFocused("vid.codec"),
                        onChange: { value in
                            if value != 3 {
                                session.itemRegistry.fullColorRange.value = true
                            }
                            if value == 1 {
                                session.itemRegistry.hdr.value = false
                            }
                            if value == 3 {
                                session.itemRegistry.yuv444.value = false
                            }
                        }
                    )
                    LumaDrawerDivider()
                    LumaDrawerSegmentRow(
                        title: "Frame Pacing",
                        options: session.framePacingOptions,
                        model: session.itemRegistry.framePacing,
                        isFocused: gamepadRouter.isFocused("vid.pacing"),
                        onChange: { value in
                            session.setFramePacing(value)
                        }
                    )
                    LumaDrawerDivider()
                    LumaDrawerToggleRow(
                        title: "Custom Resolution",
                        model: session.itemRegistry.usesCustomResolution,
                        isFocused: gamepadRouter.isFocused("vid.customRes"),
                        onChange: { enabled in
                            session.setCustomResolution(enabled)
                        }
                    )
                    if showYUV {
                        LumaDrawerDivider()
                        LumaDrawerToggleRow(
                            title: "YUV 4:4:4",
                            model: session.itemRegistry.yuv444,
                            isFocused: gamepadRouter.isFocused("vid.yuv444")
                        )
                    }
                    LumaDrawerDivider()
                    LumaDrawerToggleRow(
                        title: "Full Color Range",
                        model: session.itemRegistry.fullColorRange,
                        isFocused: gamepadRouter.isFocused("vid.colorRange")
                    )
                    LumaDrawerDivider()
                    LumaDrawerMenuRow(
                        title: "Rendering Mode",
                        options: session.renderingBackendOptions,
                        model: session.itemRegistry.renderingBackend,
                        isFocused: gamepadRouter.isFocused("vid.render")
                    )
                }
            }
        }
    }

    private var audioPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            LumaDrawerSection(title: "Sound") {
                LumaDrawerSliderRow(
                    title: "Local Volume",
                    model: session.itemRegistry.localVolume,
                    range: 0...100,
                    step: 1,
                    valueFormatter: { "\(Int($0.rounded()))%" },
                    isFocused: gamepadRouter.isFocused("audio.vol"),
                    onChange: { _ in
                        if isInStream { session.applyLiveVolume() }
                    }
                )
                if !isInStream {
                    LumaDrawerDivider()
                    LumaDrawerMenuRow(
                        title: "Channels",
                        options: session.audioConfigOptions,
                        model: session.itemRegistry.audioConfig,
                        isFocused: gamepadRouter.isFocused("audio.channels")
                    )
                }
                LumaDrawerDivider()
                LumaDrawerToggleRow(
                    title: "Redirect Microphone",
                    subtitle: "Requires Sunshine-Foundation host",
                    model: session.itemRegistry.redirectMic,
                    isFocused: gamepadRouter.isFocused("audio.mic")
                )
                if redirectMicModel.value {
                    LumaDrawerDivider()
                    LumaDrawerToggleRow(
                        title: "Use Built-in Mic",
                        model: session.itemRegistry.useBuiltinMic,
                        isFocused: gamepadRouter.isFocused("audio.builtinMic")
                    )
                }
            }

            LumaDrawerAdvancedGroup(
                title: "Advanced",
                isExpanded: showMoreOptions,
                isFocused: gamepadRouter.isFocused("audio.more"),
                onToggle: {
                    withAnimation(.easeOut(duration: 0.20)) {
                        showMoreOptions.toggle()
                    }
                }
            ) {
                if !isInStream {
                    LumaDrawerToggleRow(
                        title: "Play Audio on PC",
                        model: session.itemRegistry.audioOnPC,
                        isFocused: gamepadRouter.isFocused("audio.pc")
                    )
                    LumaDrawerDivider()
                }
                LumaDrawerToggleRow(
                    title: "Mute in Background",
                    model: session.itemRegistry.muteInBackground,
                    isFocused: gamepadRouter.isFocused("audio.muteBG")
                )
                LumaDrawerDivider()
                LumaDrawerToggleRow(
                    title: "Duck Other Apps",
                    model: session.itemRegistry.duckOtherApps,
                    isFocused: gamepadRouter.isFocused("audio.duck")
                )
                LumaDrawerDivider()
                LumaDrawerSliderRow(
                    title: "Audio Buffer Limit",
                    model: session.itemRegistry.audioBufferLimit,
                    range: 20...200,
                    step: 5,
                    valueFormatter: { "\(Int($0.rounded())) ms" },
                    isFocused: gamepadRouter.isFocused("audio.buffer")
                )
            }
        }
    }

    private var overlaySystemPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            if !isInStream {
                LumaDrawerSection(title: "Appearance") {
                    LumaDrawerSegmentRow(
                        title: "Theme",
                        options: session.appThemeOptions,
                        model: session.itemRegistry.appTheme,
                        isFocused: gamepadRouter.isFocused("sys.theme"),
                        onChange: { newValue in
                            ThemeManager.setUserInterfaceStyle(UIUserInterfaceStyle(rawValue: newValue) ?? .unspecified)
                        }
                    )
                }
            }

            LumaDrawerSection(title: "Performance") {
                LumaDrawerSegmentRow(
                    title: "Performance Overlay",
                    options: session.statsOverlayOptions,
                    model: session.itemRegistry.statsOverlay,
                    isFocused: gamepadRouter.isFocused("sys.stats")
                )
                LumaDrawerDivider()
                LumaDrawerToggleRow(
                    title: "Performance Graphs",
                    model: session.itemRegistry.enableGraphs,
                    isFocused: gamepadRouter.isFocused("sys.graphs")
                )
            }

            LumaDrawerSection(title: "Display & Session") {
                if session.pipEnabled {
                    LumaDrawerToggleRow(
                        title: "Picture in Picture",
                        model: session.itemRegistry.pictureInPicture,
                        isFocused: gamepadRouter.isFocused("sys.pip")
                    )
                    LumaDrawerDivider()
                }
                LumaDrawerMenuRow(
                    title: "Display Rotation",
                    options: session.unlockDisplayOrientationOptions,
                    model: session.itemRegistry.unlockDisplayOrientation,
                    isFocused: gamepadRouter.isFocused("sys.rotation")
                )
                if !isInStream {
                    LumaDrawerDivider()
                    LumaDrawerMenuRow(
                        title: "External Display",
                        options: session.externalDisplayModeOptions,
                        model: session.itemRegistry.externalDisplayMode,
                        isFocused: gamepadRouter.isFocused("sys.extDisplay")
                    )
                }
                LumaDrawerDivider()
                LumaDrawerSliderRow(
                    title: "Background Keep-Alive",
                    model: session.itemRegistry.backgroundSessionTimer,
                    range: 0...61,
                    step: 1,
                    valueFormatter: { backgroundTimerText($0) },
                    isFocused: gamepadRouter.isFocused("sys.bgTimer")
                )
            }

            LumaDrawerAdvancedGroup(
                title: "Advanced",
                isExpanded: showMoreOptions,
                isFocused: gamepadRouter.isFocused("sys.more"),
                onToggle: {
                    withAnimation(.easeOut(duration: 0.20)) {
                        showMoreOptions.toggle()
                    }
                }
            ) {
                LumaDrawerToggleRow(
                    title: "Optimize Game Settings",
                    subtitle: "Adjust host resolution automatically",
                    model: session.itemRegistry.optimizeGames,
                    isFocused: gamepadRouter.isFocused("sys.sops")
                )
                LumaDrawerDivider()
                LumaDrawerDisclosureRow(
                    title: "Legacy VoidLink List",
                    isFocused: gamepadRouter.isFocused("sys.legacy")
                ) {
                    showingLegacySettings = true
                }
            }
        }
    }

    private var controllerPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            LumaDrawerSection(title: "Gamepad") {
                LumaDrawerMenuRow(
                    title: "Emulated Controller",
                    options: session.emulatedControllerTypeOptions,
                    model: session.itemRegistry.emulatedControllerType,
                    isFocused: gamepadRouter.isFocused("ctrl.emulated")
                )
                LumaDrawerDivider()
                LumaDrawerToggleRow(
                    title: "Swap A/B & X/Y",
                    subtitle: "Nintendo face button layout",
                    model: session.itemRegistry.swapABXY,
                    isFocused: gamepadRouter.isFocused("ctrl.swap")
                )
                LumaDrawerDivider()
                LumaDrawerMenuRow(
                    title: "Haptics & Rumble",
                    options: session.hapticEngineOptions,
                    model: session.itemRegistry.hapticEngine,
                    isFocused: gamepadRouter.isFocused("ctrl.haptics")
                )
                LumaDrawerDivider()
                LumaDrawerToggleRow(
                    title: "In-Stream Menu Button",
                    subtitle: "Long-press shortcut for overlay",
                    model: session.itemRegistry.streamingControllerNavigation,
                    isFocused: gamepadRouter.isFocused("ctrl.menuNav")
                )
                if streamingNavModel.value {
                    LumaDrawerDivider()
                    LumaDrawerSliderRow(
                        title: "Menu Hold Delay",
                        model: session.itemRegistry.streamingRadialMenuDelay,
                        range: 0...3,
                        step: 0.1,
                        valueFormatter: { String(format: "%.1fs", $0) },
                        isFocused: gamepadRouter.isFocused("ctrl.menuDelay")
                    )
                }
            }

            LumaDrawerAdvancedGroup(
                title: "Advanced",
                isExpanded: showMoreOptions,
                isFocused: gamepadRouter.isFocused("ctrl.more"),
                onToggle: {
                    withAnimation(.easeOut(duration: 0.20)) {
                        showMoreOptions.toggle()
                    }
                }
            ) {
                LumaDrawerMenuRow(
                    title: "Gyro Controls",
                    options: session.gyroModeOptions,
                    model: session.itemRegistry.gyroMode,
                    isFocused: gamepadRouter.isFocused("ctrl.gyro")
                )
                if gyroModeModel.value != GyroMode.off.rawValue {
                    LumaDrawerDivider()
                    LumaDrawerSliderRow(
                        title: "Gyro Sensitivity",
                        model: session.itemRegistry.gyroSensitivity,
                        range: 0...300,
                        step: 5,
                        valueFormatter: { "\(Int($0.rounded()))%" },
                        isFocused: gamepadRouter.isFocused("ctrl.gyroSens")
                    )
                }
                LumaDrawerDivider()
                LumaDrawerSliderRow(
                    title: "Controller Mouse Speed",
                    model: session.itemRegistry.controllerMouseVelocity,
                    range: 0...300,
                    step: 5,
                    valueFormatter: { velocityPercentText($0) },
                    isFocused: gamepadRouter.isFocused("ctrl.mouseSpeed")
                )
                LumaDrawerDivider()
                LumaDrawerToggleRow(
                    title: "Multi-Controller",
                    model: session.itemRegistry.multiController,
                    isFocused: gamepadRouter.isFocused("ctrl.multi")
                )
            }
        }
    }

    private var touchPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            LumaDrawerSection(title: "Touch & On-Screen") {
                LumaDrawerSegmentRow(
                    title: "Touch Mode",
                    options: session.touchModeOptions,
                    model: session.itemRegistry.touchMode,
                    isFocused: gamepadRouter.isFocused("touch.mode"),
                    onChange: { _ in
                        session.markGameProfileModified()
                    }
                )
                LumaDrawerDivider()
                LumaDrawerSegmentRow(
                    title: "On-Screen Controls",
                    options: session.onScreenWidgetOptions,
                    model: session.itemRegistry.onScreenWidget,
                    isFocused: gamepadRouter.isFocused("touch.osc")
                )
                LumaDrawerDivider()
                LumaDrawerDisclosureRow(
                    title: "Active Profile",
                    detailText: activeProfileName,
                    isFocused: gamepadRouter.isFocused("touch.profiles"),
                    action: onManageProfiles
                )
                LumaDrawerDivider()
                LumaDrawerDisclosureRow(
                    title: "Edit On-Screen Layout",
                    isFocused: gamepadRouter.isFocused("touch.layout"),
                    action: onEditLayout
                )
            }

            LumaDrawerSection(title: "Keyboard") {
                LumaDrawerToggleRow(
                    title: "Floating Keyboard Button",
                    subtitle: "Keep a draggable keyboard button on screen",
                    model: session.itemRegistry.floatingKeyboardButton,
                    isFocused: gamepadRouter.isFocused("touch.floatingKB")
                )
                LumaDrawerDivider()
                LumaDrawerMenuRow(
                    title: "Keyboard Gesture",
                    options: session.softKeyboardGestureOptions,
                    model: session.itemRegistry.softKeyboardGesture,
                    isFocused: gamepadRouter.isFocused("touch.kbGesture")
                )
                LumaDrawerDivider()
                LumaDrawerToggleRow(
                    title: "Keyboard Toolbar",
                    subtitle: "Show Esc, Tab, Ctrl, Alt & Win keys",
                    model: session.itemRegistry.softKeyboardToolbar,
                    isFocused: gamepadRouter.isFocused("touch.kbToolbar")
                )
            }

            LumaDrawerAdvancedGroup(
                title: "Advanced",
                isExpanded: showMoreOptions,
                isFocused: gamepadRouter.isFocused("touch.more"),
                onToggle: {
                    withAnimation(.easeOut(duration: 0.20)) {
                        showMoreOptions.toggle()
                    }
                }
            ) {
                LumaDrawerSliderRow(
                    title: "Pointer Sensitivity",
                    model: session.itemRegistry.mousePointerVelocity,
                    range: 0...300,
                    step: 5,
                    valueFormatter: { velocityPercentText($0) },
                    isFocused: gamepadRouter.isFocused("touch.vel")
                )
                LumaDrawerDivider()
                LumaDrawerMenuRow(
                    title: "Touchpad Gestures",
                    options: session.trackpadGestureOptions,
                    model: session.itemRegistry.trackpadGestures,
                    isFocused: gamepadRouter.isFocused("touch.gestures")
                )
                LumaDrawerDivider()
                LumaDrawerToggleRow(
                    title: "Button Visual Feedback",
                    model: session.itemRegistry.buttonVisualFeedback,
                    isFocused: gamepadRouter.isFocused("touch.feedback")
                )
                LumaDrawerDivider()
                LumaDrawerMenuRow(
                    title: "Local Mouse Cursor",
                    options: session.localMousePointerModeOptions,
                    model: session.itemRegistry.localMousePointerMode,
                    isFocused: gamepadRouter.isFocused("touch.cursor")
                )
                LumaDrawerDivider()
                LumaDrawerMenuRow(
                    title: "Mouse Wheel Scroll",
                    options: session.reverseMouseWheelDirectionOptions,
                    model: session.itemRegistry.reverseMouseWheelDirection,
                    isFocused: gamepadRouter.isFocused("touch.scroll")
                )
                LumaDrawerDivider()
                LumaDrawerToggleRow(
                    title: "Globe Key as Escape",
                    model: session.itemRegistry.globeAsEscape,
                    isFocused: gamepadRouter.isFocused("touch.globe")
                )
            }
        }
    }

    // MARK: - Helpers

    private func dismissDrawer() {
        guard !isDismissing else { return }
        isDismissing = true
        LumaHaptics.light()
        withAnimation(.easeIn(duration: 0.18)) {
            isPresented = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            onDismiss()
        }
    }

    private func velocityPercentText(_ raw: Double) -> String {
        let display = raw > 200 ? 200 + Double(Int(raw) % 200) * 5 : raw
        return "\(Int(display.rounded()))%"
    }

    private func backgroundTimerText(_ value: Double) -> String {
        let mins = Int(value.rounded())
        if mins <= 0 { return "Off" }
        if mins >= 61 { return "Unlimited" }
        return "\(mins) min"
    }

    // MARK: - Gamepad

    private func syncGamepadItems() {
        gamepadRouter.onSwitchTab = nil
        gamepadRouter.onCancel = {
            if activeSubpage != nil {
                popToRoot()
            } else {
                dismissDrawer()
            }
        }

        var ids: [String] = []
        switch activeSubpage {
        case nil:
            ids.append(contentsOf: ["root.video", "root.audio", "root.overlay", "root.controller", "root.touch"])
        case .video:
            if !isInStream {
                ids.append(contentsOf: ["vid.resolution", "vid.fps"])
            }
            ids.append("vid.bitrate")
            if !isInStream && codecModel.value != 1 && Utils.hdrSupported() {
                ids.append("vid.hdr")
            }
            if isInStream {
                ids.append("vid.pacing")
            } else {
                ids.append("vid.more")
                if showMoreOptions {
                    ids.append(contentsOf: ["vid.codec", "vid.pacing", "vid.customRes"])
                    if codecModel.value != 3 {
                        ids.append("vid.yuv444")
                    }
                    ids.append(contentsOf: ["vid.colorRange", "vid.render"])
                }
            }
        case .audio:
            ids.append("audio.vol")
            if !isInStream {
                ids.append("audio.channels")
            }
            ids.append("audio.mic")
            if redirectMicModel.value {
                ids.append("audio.builtinMic")
            }
            ids.append("audio.more")
            if showMoreOptions {
                if !isInStream {
                    ids.append("audio.pc")
                }
                ids.append(contentsOf: ["audio.muteBG", "audio.duck", "audio.buffer"])
            }
        case .overlaySystem:
            if !isInStream {
                ids.append("sys.theme")
            }
            ids.append(contentsOf: ["sys.stats", "sys.graphs"])
            if session.pipEnabled {
                ids.append("sys.pip")
            }
            ids.append("sys.rotation")
            if !isInStream {
                ids.append("sys.extDisplay")
            }
            ids.append(contentsOf: ["sys.bgTimer", "sys.more"])
            if showMoreOptions {
                ids.append(contentsOf: ["sys.sops", "sys.legacy"])
            }
        case .controller:
            ids.append(contentsOf: ["ctrl.emulated", "ctrl.swap", "ctrl.haptics", "ctrl.menuNav"])
            if streamingNavModel.value {
                ids.append("ctrl.menuDelay")
            }
            ids.append("ctrl.more")
            if showMoreOptions {
                ids.append("ctrl.gyro")
                if gyroModeModel.value != GyroMode.off.rawValue {
                    ids.append("ctrl.gyroSens")
                }
                ids.append(contentsOf: ["ctrl.mouseSpeed", "ctrl.multi"])
            }
        case .touch:
            ids.append(contentsOf: [
                "touch.mode", "touch.osc", "touch.profiles", "touch.layout",
                "touch.floatingKB", "touch.kbGesture", "touch.kbToolbar",
                "touch.more"
            ])
            if showMoreOptions {
                ids.append(contentsOf: [
                    "touch.vel", "touch.gestures", "touch.feedback",
                    "touch.cursor", "touch.scroll", "touch.globe"
                ])
            }
        }

        gamepadRouter.updateItems(ids, preserveFocus: false)
        gamepadRouter.onActivate = { id in handleGamepadActivate(id) }
        gamepadRouter.onStep = { id, delta in handleGamepadStep(id, delta: delta) }
    }

    private func handleGamepadActivate(_ id: String) {
        switch id {
        case "root.video": pushSubpage(.video)
        case "root.audio": pushSubpage(.audio)
        case "root.overlay": pushSubpage(.overlaySystem)
        case "root.controller": pushSubpage(.controller)
        case "root.touch": pushSubpage(.touch)
        case "vid.more", "audio.more", "sys.more", "ctrl.more", "touch.more":
            LumaHaptics.selection()
            withAnimation(.easeOut(duration: 0.20)) {
                showMoreOptions.toggle()
            }
        case "vid.hdr": session.itemRegistry.hdr.value.toggle()
        case "vid.customRes":
            let next = !session.itemRegistry.usesCustomResolution.value
            session.itemRegistry.usesCustomResolution.value = next
            session.setCustomResolution(next)
        case "vid.yuv444": session.itemRegistry.yuv444.value.toggle()
        case "vid.colorRange": session.itemRegistry.fullColorRange.value.toggle()
        case "audio.mic": session.itemRegistry.redirectMic.value.toggle()
        case "audio.builtinMic": session.itemRegistry.useBuiltinMic.value.toggle()
        case "audio.pc": session.itemRegistry.audioOnPC.value.toggle()
        case "audio.muteBG": session.itemRegistry.muteInBackground.value.toggle()
        case "audio.duck": session.itemRegistry.duckOtherApps.value.toggle()
        case "sys.graphs": session.itemRegistry.enableGraphs.value.toggle()
        case "sys.pip": session.itemRegistry.pictureInPicture.value.toggle()
        case "sys.sops": session.itemRegistry.optimizeGames.value.toggle()
        case "sys.legacy": showingLegacySettings = true
        case "ctrl.swap": session.itemRegistry.swapABXY.value.toggle()
        case "ctrl.menuNav": session.itemRegistry.streamingControllerNavigation.value.toggle()
        case "ctrl.multi": session.itemRegistry.multiController.value.toggle()
        case "touch.profiles": onManageProfiles()
        case "touch.layout": onEditLayout()
        case "touch.floatingKB": session.itemRegistry.floatingKeyboardButton.value.toggle()
        case "touch.kbToolbar": session.itemRegistry.softKeyboardToolbar.value.toggle()
        case "touch.feedback": session.itemRegistry.buttonVisualFeedback.value.toggle()
        case "touch.globe": session.itemRegistry.globeAsEscape.value.toggle()
        default: break
        }
    }

    private func handleGamepadStep(_ id: String, delta: Int) {
        func stepPicker(_ model: SettingsItemModel<Int>, options: [SettingsPickerOption<Int>], onChange: ((Int) -> Void)? = nil) {
            let enabled = options.filter { $0.isEnabled }
            guard !enabled.isEmpty else { return }
            let idx = enabled.firstIndex(where: { $0.value == model.value }) ?? 0
            let next = min(max(idx + delta, 0), enabled.count - 1)
            let val = enabled[next].value
            guard val != model.value else { return }
            model.value = val
            onChange?(val)
            LumaHaptics.selection()
        }

        switch id {
        case "vid.resolution":
            stepPicker(session.itemRegistry.resolution, options: session.resolutionOptions) { _ in
                session.itemRegistry.usesCustomResolution.value = false
                session.updateBitrateForCurrentResolutionAndFrameRate()
            }
        case "vid.fps":
            stepPicker(session.itemRegistry.frameRate, options: session.frameRateOptions) { _ in
                session.updateBitrateForCurrentResolutionAndFrameRate()
            }
        case "vid.bitrate":
            let maxIdx = Double(max(settingsBitrateTable.count - 1, 1))
            let next = min(max(session.itemRegistry.bitrateSliderPosition.value + Double(delta), 0), maxIdx)
            session.setBitrateSliderPosition(next)
            if isInStream {
                _ = session.effectiveMainFrameController?.request(forBitrate: Int(session.itemRegistry.bitrate.value.rounded()))
            }
            LumaHaptics.selection()
        case "vid.codec":
            stepPicker(session.itemRegistry.codec, options: session.codecOptions) { value in
                if value != 3 {
                    session.itemRegistry.fullColorRange.value = true
                }
                if value == 1 {
                    session.itemRegistry.hdr.value = false
                }
                if value == 3 {
                    session.itemRegistry.yuv444.value = false
                }
            }
        case "vid.pacing":
            stepPicker(session.itemRegistry.framePacing, options: session.framePacingOptions) { val in
                session.setFramePacing(val)
            }
        case "vid.render":
            stepPicker(session.itemRegistry.renderingBackend, options: session.renderingBackendOptions)
        case "audio.vol":
            session.itemRegistry.localVolume.value = min(max(session.itemRegistry.localVolume.value + Double(delta) * 5, 0), 100)
            if isInStream { session.applyLiveVolume() }
        case "audio.channels":
            stepPicker(session.itemRegistry.audioConfig, options: session.audioConfigOptions)
        case "audio.buffer":
            session.itemRegistry.audioBufferLimit.value = min(max(session.itemRegistry.audioBufferLimit.value + Double(delta) * 5, 20), 200)
        case "sys.theme":
            stepPicker(session.itemRegistry.appTheme, options: session.appThemeOptions) { val in
                ThemeManager.setUserInterfaceStyle(UIUserInterfaceStyle(rawValue: val) ?? .unspecified)
            }
        case "sys.stats":
            stepPicker(session.itemRegistry.statsOverlay, options: session.statsOverlayOptions)
        case "sys.rotation":
            stepPicker(session.itemRegistry.unlockDisplayOrientation, options: session.unlockDisplayOrientationOptions)
        case "sys.extDisplay":
            stepPicker(session.itemRegistry.externalDisplayMode, options: session.externalDisplayModeOptions)
        case "sys.bgTimer":
            session.itemRegistry.backgroundSessionTimer.value = min(max(session.itemRegistry.backgroundSessionTimer.value + Double(delta), 0), 61)
        case "ctrl.emulated":
            stepPicker(session.itemRegistry.emulatedControllerType, options: session.emulatedControllerTypeOptions)
        case "ctrl.haptics":
            stepPicker(session.itemRegistry.hapticEngine, options: session.hapticEngineOptions)
        case "ctrl.menuDelay":
            let next = min(max(session.itemRegistry.streamingRadialMenuDelay.value + Double(delta) * 0.1, 0), 3)
            session.itemRegistry.streamingRadialMenuDelay.value = (next * 10).rounded() / 10
        case "ctrl.gyro":
            stepPicker(session.itemRegistry.gyroMode, options: session.gyroModeOptions)
        case "ctrl.gyroSens":
            session.itemRegistry.gyroSensitivity.value = min(max(session.itemRegistry.gyroSensitivity.value + Double(delta) * 10, 0), 300)
        case "ctrl.mouseSpeed":
            session.itemRegistry.controllerMouseVelocity.value = min(max(session.itemRegistry.controllerMouseVelocity.value + Double(delta) * 10, 0), 300)
        case "touch.mode":
            stepPicker(session.itemRegistry.touchMode, options: session.touchModeOptions) { _ in
                session.markGameProfileModified()
            }
        case "touch.osc":
            stepPicker(session.itemRegistry.onScreenWidget, options: session.onScreenWidgetOptions)
        case "touch.kbGesture":
            stepPicker(session.itemRegistry.softKeyboardGesture, options: session.softKeyboardGestureOptions)
        case "touch.vel":
            session.itemRegistry.mousePointerVelocity.value = min(max(session.itemRegistry.mousePointerVelocity.value + Double(delta) * 10, 0), 300)
        case "touch.gestures":
            stepPicker(session.itemRegistry.trackpadGestures, options: session.trackpadGestureOptions)
        case "touch.cursor":
            stepPicker(session.itemRegistry.localMousePointerMode, options: session.localMousePointerModeOptions)
        case "touch.scroll":
            stepPicker(session.itemRegistry.reverseMouseWheelDirection, options: session.reverseMouseWheelDirectionOptions)
        default:
            break
        }
    }
}
#endif
