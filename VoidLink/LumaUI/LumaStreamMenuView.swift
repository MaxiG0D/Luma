//
//  LumaStreamMenuView.swift
//  Luma
//

#if !os(tvOS)
import SwiftUI
import UIKit

private enum LumaDockTab: String, CaseIterable, Identifiable {
    case session
    case shortcuts
    case controls
    case stream

    var id: String { rawValue }

    var title: String {
        switch self {
        case .session: return "Session"
        case .shortcuts: return "Shortcuts"
        case .controls: return "Controls"
        case .stream: return "Stream"
        }
    }

    var systemImage: String {
        switch self {
        case .session: return "play.fill"
        case .shortcuts: return "command"
        case .controls: return "gamecontroller"
        case .stream: return "slider.vertical.3"
        }
    }
}

private struct LumaPopoverContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct LumaStreamMenuView: View {
    @ObservedObject var session: SettingsSession
    @ObservedObject var gamepadRouter: LumaGamepadRouter
    @ObservedObject var hostBridge: LumaStreamMenuHostBridge
    @ObservedObject private var shortcutStore = LumaShortcutStore.shared

    let appName: String
    let streamWidth: Int
    let streamHeight: Int
    let streamFPS: Int
    let isHDR: Bool
    let openedFromCornerPull: Bool

    let onResume: () -> Void
    let onDisconnect: () -> Void
    let onQuitApp: () -> Void
    let onOpenKeyboard: () -> Void
    let onOpenProfiles: () -> Void
    let onEditLayout: () -> Void
    let onEnterPip: () -> Void
    let onToggleControllerMouse: () -> Void
    let onSendKeyCombo: ([String]) -> Void

    @State private var selectedTab: LumaDockTab = .session
    @State private var isPresented = false
    @State private var isDismissing = false
    @State private var dragDismissOffset: CGFloat = 0
    @State private var isDraggingDown = false
    @State private var scrollContentHeight: CGFloat = 0
    @State private var confirmingQuit = false
    @State private var quitResetToken = 0
    @State private var showingAllSettings = false
    @State private var isEditingShortcuts = false
    @State private var isAddingShortcut = false
    @State private var newShortcutName = ""
    @State private var selectedModifiers: Set<String> = []
    @State private var selectedPrimaryKey: String = "F5"
    @State private var flashedShortcutID: UUID?
    @State private var toastText: String?
    @State private var toastToken = 0
    @State private var activeProfileName: String = OSCProfilesManager.sharedManager(.zero).getSelectedProfile().name
    @State private var ctrlMouseEnabled: Bool = ControllerNavigator.controllerMouseEnabled

    @ObservedObject private var bitrateModel: SettingsItemModel<Double>
    @ObservedObject private var bitratePosModel: SettingsItemModel<Double>
    @ObservedObject private var localVolumeModel: SettingsItemModel<Double>
    @ObservedObject private var statsModel: SettingsItemModel<Int>
    @ObservedObject private var touchModeModel: SettingsItemModel<Int>
    @ObservedObject private var oscModel: SettingsItemModel<Int>
    @ObservedObject private var swapABXYModel: SettingsItemModel<Bool>
    @ObservedObject private var gyroModeModel: SettingsItemModel<Int>
    @ObservedObject private var redirectMicModel: SettingsItemModel<Bool>
    @ObservedObject private var framePacingModel: SettingsItemModel<Int>

    init(
        session: SettingsSession,
        gamepadRouter: LumaGamepadRouter,
        hostBridge: LumaStreamMenuHostBridge,
        appName: String,
        streamWidth: Int,
        streamHeight: Int,
        streamFPS: Int,
        isHDR: Bool,
        openedFromCornerPull: Bool = false,
        onResume: @escaping () -> Void,
        onDisconnect: @escaping () -> Void,
        onQuitApp: @escaping () -> Void,
        onOpenKeyboard: @escaping () -> Void,
        onOpenProfiles: @escaping () -> Void,
        onEditLayout: @escaping () -> Void,
        onEnterPip: @escaping () -> Void,
        onToggleControllerMouse: @escaping () -> Void,
        onSendKeyCombo: @escaping ([String]) -> Void
    ) {
        self.session = session
        self.gamepadRouter = gamepadRouter
        self.hostBridge = hostBridge
        self.appName = appName
        self.streamWidth = streamWidth
        self.streamHeight = streamHeight
        self.streamFPS = streamFPS
        self.isHDR = isHDR
        self.openedFromCornerPull = openedFromCornerPull
        self.onResume = onResume
        self.onDisconnect = onDisconnect
        self.onQuitApp = onQuitApp
        self.onOpenKeyboard = onOpenKeyboard
        self.onOpenProfiles = onOpenProfiles
        self.onEditLayout = onEditLayout
        self.onEnterPip = onEnterPip
        self.onToggleControllerMouse = onToggleControllerMouse
        self.onSendKeyCombo = onSendKeyCombo
        self.bitrateModel = session.itemRegistry.bitrate
        self.bitratePosModel = session.itemRegistry.bitrateSliderPosition
        self.localVolumeModel = session.itemRegistry.localVolume
        self.statsModel = session.itemRegistry.statsOverlay
        self.touchModeModel = session.itemRegistry.touchMode
        self.oscModel = session.itemRegistry.onScreenWidget
        self.swapABXYModel = session.itemRegistry.swapABXY
        self.gyroModeModel = session.itemRegistry.gyroMode
        self.redirectMicModel = session.itemRegistry.redirectMic
        self.framePacingModel = session.itemRegistry.framePacing
    }

    var body: some View {
        ZStack {
            if !showingAllSettings {
                LumaFullScreenContainer { fullSize, insets in
                    let symmetricSide = max(max(insets.leading, insets.trailing), 14)
                    let topInset = max(insets.top, 12)
                    let bottomInset = max(insets.bottom, 12)
                    let isNarrow = fullSize.width < 430
                    let maxCardHeight = max(180, fullSize.height - topInset - bottomInset - 96)
                    let needsScroll = fullSize.height < 360 ||
                        (selectedTab == .shortcuts && (isAddingShortcut || shortcutStore.shortcuts.count > 8))

                    let useCornerPullEntry = openedFromCornerPull && !isDismissing

                    ZStack {
                        LinearGradient(
                            colors: [
                                Color.black.opacity(0.18),
                                Color.black.opacity(0.56)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .opacity(isPresented ? Double(max(0.0, 1.0 - dragDismissOffset / 260.0)) : (useCornerPullEntry ? 0.65 : 0))
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            LumaHaptics.light()
                            animateOutAndRun(onResume)
                        }

                        VStack(spacing: 0) {
                            topOverlayBar(width: fullSize.width)
                                .padding(.horizontal, symmetricSide)
                                .padding(.top, topInset)

                            Spacer(minLength: 12)

                            VStack(spacing: 14) {
                                popoverCard(isNarrow: isNarrow, maxHeight: maxCardHeight, needsScroll: needsScroll)
                                    .scaleEffect(isPresented ? 1.0 : (useCornerPullEntry ? 0.985 : 1.0))
                                    .offset(y: isPresented ? 0 : (useCornerPullEntry ? 10 : 0))
                                    .opacity(isPresented ? 1 : (useCornerPullEntry ? 0.92 : 1))
                                floatingDock(isNarrow: isNarrow)
                            }
                            .padding(.horizontal, symmetricSide)
                            .padding(.bottom, bottomInset)
                            .offset(y: (isPresented ? 0 : (useCornerPullEntry ? 0 : 220)) + dragDismissOffset)
                            .opacity(isPresented ? Double(max(0.25, 1.0 - dragDismissOffset / 240.0)) : (useCornerPullEntry ? 1.0 : 0))
                            .simultaneousGesture(
                                DragGesture(minimumDistance: 12)
                                    .onChanged { value in
                                        if !isDraggingDown {
                                            if value.translation.height > 12 &&
                                                value.translation.height > abs(value.translation.width) * 1.45 {
                                                isDraggingDown = true
                                            } else {
                                                return
                                            }
                                        }
                                        dragDismissOffset = max(0, value.translation.height)
                                    }
                                    .onEnded { value in
                                        guard isDraggingDown else { return }
                                        let dy = value.translation.height
                                        let predicted = value.predictedEndTranslation.height
                                        isDraggingDown = false
                                        if dy > 56 || predicted > 130 {
                                            LumaHaptics.light()
                                            animateOutAndRun(onResume)
                                        } else {
                                            withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) {
                                                dragDismissOffset = 0
                                            }
                                        }
                                    }
                            )
                        }
                    }
                }
                .transition(.opacity)
            }

            if showingAllSettings {
                LumaSettingsRootView(
                    session: session,
                    gamepadRouter: gamepadRouter,
                    isInStream: true,
                    onDismiss: { showingAllSettings = false },
                    onManageProfiles: {
                        showingAllSettings = false
                        onOpenProfiles()
                    },
                    onEditLayout: {
                        showingAllSettings = false
                        onEditLayout()
                    }
                )
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            activeProfileName = OSCProfilesManager.sharedManager(.zero).getSelectedProfile().name
            ctrlMouseEnabled = ControllerNavigator.controllerMouseEnabled
            withAnimation(.spring(response: openedFromCornerPull ? 0.24 : 0.30, dampingFraction: 0.88)) {
                isPresented = true
            }
            configureGamepad()
        }
        .onChange(of: hostBridge.hostDismissCount) { _ in
            animateOutAndRun(onResume)
        }
        .onChange(of: selectedTab) { _ in
            isAddingShortcut = false
            isEditingShortcuts = false
            configureGamepad()
        }
        .onChange(of: isAddingShortcut) { _ in
            configureGamepad()
        }
        .onChange(of: isEditingShortcuts) { _ in
            configureGamepad()
        }
        .onChange(of: showingAllSettings) { isOpen in
            if !isOpen {
                configureGamepad()
            }
        }
    }

    // MARK: - Top Bar

    private func topOverlayBar(width: CGFloat) -> some View {
        ZStack {
            if let toastText {
                Text(toastText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(LumaPalette.activeText)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6)
                    .modifier(LumaSmokedCapsuleModifier())
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if gamepadRouter.isControllerConnected && width > 420 {
                HStack {
                    Spacer()
                    Text("LB / RB Tabs  ·  A Select  ·  B Resume")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(LumaPalette.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .modifier(LumaSmokedCapsuleModifier())
                }
            }
        }
        .frame(minHeight: 28)
        .animation(.easeOut(duration: 0.18), value: toastText)
    }

    // MARK: - Floating Dock

    private func floatingDock(isNarrow: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(LumaDockTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    guard selectedTab != tab else { return }
                    LumaHaptics.selection()
                    withAnimation(.easeOut(duration: 0.16)) {
                        selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 13, weight: .medium))
                        if !isNarrow || isSelected {
                            Text(tab.title)
                                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                    }
                    .foregroundColor(isSelected ? LumaPalette.activeText : LumaPalette.textSecondary)
                    .padding(.horizontal, isNarrow ? (isSelected ? 14 : 12) : 14)
                    .padding(.vertical, 9)
                    .background(
                        Capsule()
                            .fill(isSelected ? LumaPalette.activeFill : Color.clear)
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(isSelected ? LumaPalette.activeBorder : Color.clear, lineWidth: 0.85)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .modifier(LumaSmokedCapsuleModifier())
    }

    // MARK: - Single Popover Card

    private func popoverCard(isNarrow: Bool, maxHeight: CGFloat, needsScroll: Bool) -> some View {
        Group {
            if needsScroll {
                ScrollView(.vertical, showsIndicators: false) {
                    cardContent(isNarrow: isNarrow)
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(key: LumaPopoverContentHeightKey.self, value: proxy.size.height)
                            }
                        )
                }
                .frame(height: scrollContentHeight > 0 ? min(scrollContentHeight, maxHeight) : min(240, maxHeight))
                .onPreferenceChange(LumaPopoverContentHeightKey.self) { height in
                    scrollContentHeight = height
                }
            } else {
                cardContent(isNarrow: isNarrow)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: 528)
        .modifier(LumaSmokedGlassModifier(cornerRadius: 24))
    }

    @ViewBuilder
    private func cardContent(isNarrow: Bool) -> some View {
        switch selectedTab {
        case .session:
            sessionCard
        case .shortcuts:
            shortcutsCard(isNarrow: isNarrow)
        case .controls:
            controlsCard(isNarrow: isNarrow)
        case .stream:
            streamCard
        }
    }

    // MARK: - Session Tab

    private var telemetrySummary: String {
        var parts: [String] = []
        if streamWidth > 0 && streamHeight > 0 {
            parts.append("\(streamWidth)×\(streamHeight)")
        }
        if streamFPS > 0 {
            parts.append("\(streamFPS) FPS")
        }
        parts.append("\(Int((bitrateModel.value / 1000).rounded())) Mbps")
        if isHDR {
            parts.append("HDR")
        }
        return parts.joined(separator: " · ")
    }

    private var sessionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Circle()
                    .fill(LumaPalette.liveGreen)
                    .frame(width: 7, height: 7)
                Text(appName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(LumaPalette.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(telemetrySummary)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(LumaPalette.textSecondary)
                    .lumaTabularDigits()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            HStack(spacing: 8) {
                Button {
                    LumaHaptics.light()
                    animateOutAndRun(onResume)
                } label: {
                    sessionActionLabel(
                        title: "Resume",
                        systemImage: "play.fill",
                        iconColor: LumaPalette.activeText,
                        textColor: LumaPalette.activeText
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(LumaPalette.activeFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(LumaPalette.activeBorder, lineWidth: 1)
                    )
                    .modifier(LumaFocusRingModifier(isFocused: gamepadRouter.isFocused("s.resume"), cornerRadius: 13))
                }
                .buttonStyle(.plain)

                Button {
                    LumaHaptics.light()
                    animateOutAndRun(onDisconnect)
                } label: {
                    sessionActionLabel(
                        title: "Disconnect",
                        systemImage: "rectangle.portrait.and.arrow.right",
                        iconColor: LumaPalette.textPrimary,
                        textColor: LumaPalette.textPrimary
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(LumaPalette.inactiveFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(LumaPalette.inactiveBorder, lineWidth: 0.5)
                    )
                    .modifier(LumaFocusRingModifier(isFocused: gamepadRouter.isFocused("s.disconnect"), cornerRadius: 13))
                }
                .buttonStyle(.plain)

                Button {
                    handleQuitTap()
                } label: {
                    sessionActionLabel(
                        title: confirmingQuit ? "Confirm?" : "Quit Game",
                        systemImage: confirmingQuit ? "exclamationmark.triangle.fill" : "power",
                        iconColor: confirmingQuit ? LumaPalette.quitConfirmText : LumaPalette.quitIcon,
                        textColor: confirmingQuit ? LumaPalette.quitConfirmText : LumaPalette.textPrimary
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(confirmingQuit ? LumaPalette.quitConfirmFill : LumaPalette.inactiveFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(confirmingQuit ? LumaPalette.quitConfirmBorder : LumaPalette.inactiveBorder, lineWidth: confirmingQuit ? 1 : 0.5)
                    )
                    .modifier(LumaFocusRingModifier(isFocused: gamepadRouter.isFocused("s.quit"), cornerRadius: 13))
                }
                .buttonStyle(.plain)
            }

            Rectangle()
                .fill(LumaPalette.hairline)
                .frame(height: 0.5)

            HStack(spacing: 7) {
                quickPill(
                    title: statsPillTitle,
                    systemImage: "speedometer",
                    isActive: statsModel.value != StatsOverlayLevel.off.rawValue,
                    isFocused: gamepadRouter.isFocused("s.stats")
                ) {
                    cycleStatsOverlay()
                }
                quickPill(
                    title: "Keyboard",
                    systemImage: "keyboard",
                    isActive: false,
                    isFocused: gamepadRouter.isFocused("s.keyboard")
                ) {
                    animateOutAndRun(onOpenKeyboard)
                }
                quickPill(
                    title: "Alt + Tab",
                    systemImage: nil,
                    isActive: false,
                    isFocused: gamepadRouter.isFocused("s.alttab")
                ) {
                    sendShortcut(["ALT", "TAB"], legend: "Alt + Tab")
                }
                quickPill(
                    title: "Esc",
                    systemImage: nil,
                    isActive: false,
                    isFocused: gamepadRouter.isFocused("s.esc")
                ) {
                    sendShortcut(["ESC"], legend: "Esc")
                }
            }
        }
    }

    private func sessionActionLabel(title: String, systemImage: String, iconColor: Color, textColor: Color) -> some View {
        VStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(iconColor)
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
    }

    private func quickPill(title: String, systemImage: String?, isActive: Bool, isFocused: Bool, action: @escaping () -> Void) -> some View {
        Button {
            LumaHaptics.light()
            action()
        } label: {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundColor(isActive ? LumaPalette.activeText : LumaPalette.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isActive ? LumaPalette.activeFill : LumaPalette.inactiveFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isActive ? LumaPalette.activeBorder : LumaPalette.inactiveBorder, lineWidth: isActive ? 0.8 : 0.5)
            )
            .modifier(LumaFocusRingModifier(isFocused: isFocused, cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private var statsPillTitle: String {
        switch statsModel.value {
        case StatsOverlayLevel.simplified.rawValue: return "Perf · Min"
        case StatsOverlayLevel.detailed.rawValue: return "Perf · Full"
        default: return "Perf"
        }
    }

    private func cycleStatsOverlay() {
        switch statsModel.value {
        case StatsOverlayLevel.off.rawValue:
            statsModel.value = StatsOverlayLevel.simplified.rawValue
            showToast("Perf Overlay: Compact")
        case StatsOverlayLevel.simplified.rawValue:
            statsModel.value = StatsOverlayLevel.detailed.rawValue
            showToast("Perf Overlay: Full")
        default:
            statsModel.value = StatsOverlayLevel.off.rawValue
            showToast("Perf Overlay: Off")
        }
    }

    // MARK: - Shortcuts Tab

    private func shortcutsCard(isNarrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(isAddingShortcut ? "New Shortcut" : "Shortcuts")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(LumaPalette.textPrimary)
                Spacer()
                if !isAddingShortcut {
                    if isEditingShortcuts {
                        Button {
                            LumaHaptics.selection()
                            shortcutStore.resetDefaults()
                            showToast("Shortcuts reset")
                        } label: {
                            Text("Reset")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(LumaPalette.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        LumaHaptics.selection()
                        isEditingShortcuts.toggle()
                    } label: {
                        Text(isEditingShortcuts ? "Done" : "Edit")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(LumaPalette.slateText)
                    }
                    .buttonStyle(.plain)
                }
            }

            if isAddingShortcut {
                addShortcutForm
            } else {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: isNarrow ? 2 : 4)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(shortcutStore.shortcuts) { shortcut in
                        let isFlashed = flashedShortcutID == shortcut.id
                        let isFocused = gamepadRouter.isFocused("sc.\(shortcut.id.uuidString)")
                        ZStack(alignment: .topTrailing) {
                            Button {
                                if isEditingShortcuts {
                                    LumaHaptics.light()
                                    shortcutStore.removeShortcut(id: shortcut.id)
                                } else {
                                    fireShortcut(shortcut)
                                }
                            } label: {
                                VStack(spacing: 3) {
                                    Text(shortcut.name)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(isFlashed ? LumaPalette.activeText : LumaPalette.textPrimary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    Text(shortcut.legend)
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .foregroundColor(isFlashed ? LumaPalette.activeText.opacity(0.88) : LumaPalette.textSecondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .padding(.horizontal, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(isFlashed ? LumaPalette.activeFill : LumaPalette.inactiveFill)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(
                                            isFlashed ? LumaPalette.activeBorder : LumaPalette.inactiveBorder,
                                            lineWidth: isFlashed ? 1 : 0.5
                                        )
                                )
                                .modifier(LumaFocusRingModifier(isFocused: isFocused, cornerRadius: 12))
                            }
                            .buttonStyle(.plain)

                            if isEditingShortcuts {
                                Button {
                                    LumaHaptics.light()
                                    shortcutStore.removeShortcut(id: shortcut.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(LumaPalette.quitIcon)
                                        .padding(4)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !isEditingShortcuts {
                        Button {
                            LumaHaptics.selection()
                            newShortcutName = ""
                            selectedModifiers = []
                            selectedPrimaryKey = "F5"
                            isAddingShortcut = true
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: "plus")
                                    .font(.system(size: 13, weight: .medium))
                                Text("Add")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundColor(LumaPalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 50)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            )
                            .modifier(LumaFocusRingModifier(isFocused: gamepadRouter.isFocused("sc.add"), cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var candidateShortcutKeys: [String] {
        var keys: [String] = []
        for mod in LumaShortcutStore.availableModifiers where selectedModifiers.contains(mod) {
            keys.append(mod)
        }
        if !selectedPrimaryKey.isEmpty {
            keys.append(selectedPrimaryKey)
        }
        return keys
    }

    private var addShortcutForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Shortcut name (optional)", text: $newShortcutName)
                .font(.system(size: 13))
                .foregroundColor(LumaPalette.textPrimary)
                .disableAutocorrection(true)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(LumaPalette.inactiveFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(LumaPalette.inactiveBorder, lineWidth: 0.5)
                )

            HStack(spacing: 6) {
                ForEach(LumaShortcutStore.availableModifiers, id: \.self) { mod in
                    let active = selectedModifiers.contains(mod)
                    Button {
                        LumaHaptics.selection()
                        if active {
                            selectedModifiers.remove(mod)
                        } else {
                            selectedModifiers.insert(mod)
                        }
                    } label: {
                        Text(LumaShortcutStore.displayLabel(for: mod))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(active ? LumaPalette.activeText : LumaPalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(active ? LumaPalette.activeFill : LumaPalette.inactiveFill)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(active ? LumaPalette.activeBorder : LumaPalette.inactiveBorder, lineWidth: active ? 0.85 : 0.5)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(LumaShortcutStore.availablePrimaryKeys, id: \.self) { key in
                        let selected = selectedPrimaryKey == key
                        Button {
                            LumaHaptics.selection()
                            selectedPrimaryKey = key
                        } label: {
                            Text(LumaShortcutStore.displayLabel(for: key))
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundColor(selected ? LumaPalette.activeText : LumaPalette.textSecondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(selected ? LumaPalette.activeFill : LumaPalette.inactiveFill)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(selected ? LumaPalette.activeBorder : LumaPalette.inactiveBorder, lineWidth: selected ? 0.85 : 0.5)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 8) {
                Text(LumaShortcutStore.formatLegend(for: candidateShortcutKeys))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundColor(LumaPalette.textSecondary)
                    .lineLimit(1)
                Spacer()
                Button {
                    LumaHaptics.light()
                    isAddingShortcut = false
                } label: {
                    Text("Cancel")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(LumaPalette.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.plain)

                Button {
                    guard !candidateShortcutKeys.isEmpty else { return }
                    LumaHaptics.medium()
                    shortcutStore.addShortcut(name: newShortcutName, keys: candidateShortcutKeys)
                    isAddingShortcut = false
                    showToast("Saved shortcut")
                } label: {
                    Text("Save")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(LumaPalette.activeText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(LumaPalette.activeFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(LumaPalette.activeBorder, lineWidth: 0.85)
                        )
                }
                .buttonStyle(.plain)
                .disabled(candidateShortcutKeys.isEmpty)
            }
        }
    }

    private func fireShortcut(_ shortcut: LumaShortcut) {
        LumaHaptics.medium()
        onSendKeyCombo(shortcut.keys)
        flashedShortcutID = shortcut.id
        showToast("Sent \(shortcut.legend)")
        let firedID = shortcut.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if flashedShortcutID == firedID {
                flashedShortcutID = nil
            }
        }
    }

    private func sendShortcut(_ keys: [String], legend: String) {
        LumaHaptics.medium()
        onSendKeyCombo(keys)
        showToast("Sent \(legend)")
    }

    // MARK: - Controls Tab

    private func controlsCard(isNarrow: Bool) -> some View {
        let touchPadActive = oscModel.value == OnScreenControlsLevel.custom.rawValue
        let gyroActive = gyroModeModel.value != GyroMode.off.rawValue

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Controls")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(LumaPalette.textPrimary)
                Spacer()
                Button {
                    LumaHaptics.light()
                    animateOutAndRun(onOpenProfiles)
                } label: {
                    Text(activeProfileName.isEmpty ? "Profiles" : activeProfileName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(LumaPalette.slateText)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)

                Button {
                    LumaHaptics.light()
                    animateOutAndRun(onEditLayout)
                } label: {
                    Text("Edit Layout")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(LumaPalette.slateText)
                }
                .buttonStyle(.plain)
            }

            let tiles: [(id: String, title: String, icon: String, active: Bool, action: () -> Void)] = [
                ("c.osc", "Touch Pad", "dpad.fill", touchPadActive, {
                    LumaHaptics.selection()
                    oscModel.value = touchPadActive ? OnScreenControlsLevel.off.rawValue : OnScreenControlsLevel.custom.rawValue
                }),
                ("c.swap", "Swap A/B", "arrow.triangle.swap", swapABXYModel.value, {
                    LumaHaptics.selection()
                    swapABXYModel.value.toggle()
                }),
                ("c.gyro", "Gyro", "gyroscope", gyroActive, {
                    LumaHaptics.selection()
                    gyroModeModel.value = gyroActive ? GyroMode.off.rawValue : GyroMode.auto.rawValue
                }),
                ("c.mouse", "Ctrl Mouse", "cursorarrow.click.2", ctrlMouseEnabled, {
                    LumaHaptics.selection()
                    ctrlMouseEnabled.toggle()
                    animateOutAndRun(onToggleControllerMouse)
                })
            ]

            let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: isNarrow ? 2 : 4)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(tiles, id: \.id) { tile in
                    Button(action: tile.action) {
                        VStack(spacing: 6) {
                            Image(systemName: tile.icon)
                                .font(.system(size: 16, weight: .medium))
                            Text(tile.title)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundColor(tile.active ? LumaPalette.activeText : LumaPalette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(tile.active ? LumaPalette.activeFill : LumaPalette.inactiveFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(tile.active ? LumaPalette.activeBorder : LumaPalette.inactiveBorder, lineWidth: tile.active ? 1 : 0.5)
                        )
                        .modifier(LumaFocusRingModifier(isFocused: gamepadRouter.isFocused(tile.id), cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Touch Mode")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(LumaPalette.textSecondary)
                LumaSegmentedBar(
                    options: [
                        .init(value: TouchMode.relative.rawValue, title: "Trackpad"),
                        .init(value: TouchMode.native.rawValue, title: "Direct Touch"),
                        .init(value: TouchMode.disabled.rawValue, title: "Off")
                    ],
                    selection: Binding(
                        get: { touchModeModel.value },
                        set: { touchModeModel.value = $0 }
                    ),
                    onChange: { _ in
                        session.markGameProfileModified()
                    }
                )
                .modifier(LumaFocusRingModifier(isFocused: gamepadRouter.isFocused("c.touchMode"), cornerRadius: 10))
            }
        }
    }

    // MARK: - Stream Tab

    private var streamCard: some View {
        let interpSupported = FrameInterpolator.deviceSupportsInterpolation && session.itemRegistry.frameRate.value != 120

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Stream")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(LumaPalette.textPrimary)
                Spacer()
                Button {
                    LumaHaptics.light()
                    showingAllSettings = true
                } label: {
                    HStack(spacing: 3) {
                        Text("All Settings")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(LumaPalette.slateText)
                }
                .buttonStyle(.plain)
                .modifier(LumaFocusRingModifier(isFocused: gamepadRouter.isFocused("st.all"), cornerRadius: 8))
            }

            VStack(spacing: 8) {
                LumaCapsuleSlider(
                    title: "Volume",
                    systemImage: "speaker.wave.2.fill",
                    value: Binding(
                        get: { localVolumeModel.value },
                        set: { localVolumeModel.value = $0 }
                    ),
                    range: 0...100,
                    step: 1,
                    valueText: "\(Int(localVolumeModel.value.rounded()))%",
                    height: 40,
                    cornerRadius: 13,
                    isFocused: gamepadRouter.isFocused("st.vol"),
                    onChange: { _ in
                        session.applyLiveVolume()
                    }
                )

                LumaCapsuleSlider(
                    title: "Bitrate",
                    systemImage: "bolt.fill",
                    value: Binding(
                        get: { bitratePosModel.value },
                        set: { bitratePosModel.value = $0 }
                    ),
                    range: 0...Double(max(settingsBitrateTable.count - 1, 1)),
                    step: 1,
                    valueText: String(format: "%.1f Mbps", bitrateModel.value / 1000),
                    height: 40,
                    cornerRadius: 13,
                    isFocused: gamepadRouter.isFocused("st.bitrate"),
                    onEditingChanged: { editing in
                        if !editing {
                            _ = session.effectiveMainFrameController?.request(forBitrate: Int(bitrateModel.value.rounded()))
                        }
                    },
                    onChange: { newValue in
                        session.setBitrateSliderPosition(newValue)
                    }
                )
            }

            HStack(spacing: 8) {
                LumaSegmentedBar(
                    options: [
                        .init(value: FramePacingMode.queue.rawValue, title: "Queue"),
                        .init(value: FramePacingMode.interpolation.rawValue, title: "×2 Interp", isEnabled: interpSupported)
                    ],
                    selection: Binding(
                        get: { framePacingModel.value },
                        set: { framePacingModel.value = $0 }
                    ),
                    onChange: { val in
                        session.setFramePacing(val)
                    }
                )
                .modifier(LumaFocusRingModifier(isFocused: gamepadRouter.isFocused("st.pacing"), cornerRadius: 10))

                Button {
                    LumaHaptics.selection()
                    redirectMicModel.value.toggle()
                    showToast(redirectMicModel.value ? "Mic on" : "Mic muted")
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: redirectMicModel.value ? "mic.fill" : "mic.slash.fill")
                            .font(.system(size: 12, weight: .medium))
                        Text("Mic")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(redirectMicModel.value ? LumaPalette.activeText : LumaPalette.textSecondary)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(redirectMicModel.value ? LumaPalette.activeFill : LumaPalette.inactiveFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(redirectMicModel.value ? LumaPalette.activeBorder : LumaPalette.inactiveBorder, lineWidth: redirectMicModel.value ? 0.85 : 0.5)
                    )
                    .modifier(LumaFocusRingModifier(isFocused: gamepadRouter.isFocused("st.mic"), cornerRadius: 10))
                }
                .buttonStyle(.plain)

                if session.pipEnabled {
                    Button {
                        LumaHaptics.light()
                        animateOutAndRun(onEnterPip)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "pip.enter")
                                .font(.system(size: 12, weight: .medium))
                            Text("PiP")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundColor(LumaPalette.textSecondary)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(LumaPalette.inactiveFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(LumaPalette.inactiveBorder, lineWidth: 0.5)
                        )
                        .modifier(LumaFocusRingModifier(isFocused: gamepadRouter.isFocused("st.pip"), cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Helpers

    private func animateOutAndRun(_ action: @escaping () -> Void) {
        guard !isDismissing else { return }
        isDismissing = true
        withAnimation(.easeIn(duration: 0.17)) {
            isPresented = false
            dragDismissOffset = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.17) {
            action()
        }
    }

    private func showToast(_ message: String) {
        toastText = message
        toastToken += 1
        let current = toastToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            if toastToken == current {
                toastText = nil
            }
        }
    }

    private func handleQuitTap() {
        if confirmingQuit {
            LumaHaptics.medium()
            confirmingQuit = false
            animateOutAndRun(onQuitApp)
        } else {
            LumaHaptics.light()
            confirmingQuit = true
            quitResetToken += 1
            let token = quitResetToken
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
                if quitResetToken == token {
                    confirmingQuit = false
                }
            }
        }
    }

    private func configureGamepad() {
        gamepadRouter.onCancel = {
            if isAddingShortcut {
                isAddingShortcut = false
            } else if isEditingShortcuts {
                isEditingShortcuts = false
            } else {
                animateOutAndRun(onResume)
            }
        }

        gamepadRouter.onSwitchTab = { delta in
            let all = LumaDockTab.allCases
            guard let idx = all.firstIndex(of: selectedTab) else { return }
            let next = (idx + delta + all.count) % all.count
            selectedTab = all[next]
        }

        switch selectedTab {
        case .session:
            gamepadRouter.updateItems(["s.resume", "s.disconnect", "s.quit", "s.stats", "s.keyboard", "s.alttab", "s.esc"])
            gamepadRouter.onActivate = { id in
                switch id {
                case "s.resume": animateOutAndRun(onResume)
                case "s.disconnect": animateOutAndRun(onDisconnect)
                case "s.quit": handleQuitTap()
                case "s.stats": cycleStatsOverlay()
                case "s.keyboard": animateOutAndRun(onOpenKeyboard)
                case "s.alttab": sendShortcut(["ALT", "TAB"], legend: "Alt + Tab")
                case "s.esc": sendShortcut(["ESC"], legend: "Esc")
                default: break
                }
            }
            gamepadRouter.onStep = nil

        case .shortcuts:
            if isAddingShortcut {
                gamepadRouter.updateItems([])
                gamepadRouter.onActivate = nil
                gamepadRouter.onStep = nil
            } else {
                var ids = shortcutStore.shortcuts.map { "sc.\($0.id.uuidString)" }
                if !isEditingShortcuts { ids.append("sc.add") }
                gamepadRouter.updateItems(ids)
                gamepadRouter.onActivate = { id in
                    if id == "sc.add" {
                        newShortcutName = ""
                        selectedModifiers = []
                        selectedPrimaryKey = "F5"
                        isAddingShortcut = true
                        return
                    }
                    let prefix = "sc."
                    if id.hasPrefix(prefix),
                       let uuid = UUID(uuidString: String(id.dropFirst(prefix.count))),
                       let sc = shortcutStore.shortcuts.first(where: { $0.id == uuid }) {
                        if isEditingShortcuts {
                            shortcutStore.removeShortcut(id: uuid)
                        } else {
                            fireShortcut(sc)
                        }
                    }
                }
                gamepadRouter.onStep = nil
            }

        case .controls:
            gamepadRouter.updateItems(["c.osc", "c.swap", "c.gyro", "c.mouse", "c.touchMode"])
            gamepadRouter.onActivate = { id in
                switch id {
                case "c.osc":
                    let enabled = oscModel.value == OnScreenControlsLevel.custom.rawValue
                    oscModel.value = enabled ? OnScreenControlsLevel.off.rawValue : OnScreenControlsLevel.custom.rawValue
                case "c.swap":
                    swapABXYModel.value.toggle()
                case "c.gyro":
                    gyroModeModel.value = (gyroModeModel.value == GyroMode.off.rawValue) ? GyroMode.auto.rawValue : GyroMode.off.rawValue
                case "c.mouse":
                    ctrlMouseEnabled.toggle()
                    animateOutAndRun(onToggleControllerMouse)
                default: break
                }
            }
            gamepadRouter.onStep = { id, delta in
                guard id == "c.touchMode" else { return }
                let modes = [TouchMode.relative.rawValue, TouchMode.native.rawValue, TouchMode.disabled.rawValue]
                let idx = modes.firstIndex(of: touchModeModel.value) ?? 0
                let next = min(max(idx + delta, 0), modes.count - 1)
                if modes[next] != touchModeModel.value {
                    touchModeModel.value = modes[next]
                    session.markGameProfileModified()
                    LumaHaptics.selection()
                }
            }

        case .stream:
            var ids = ["st.vol", "st.bitrate", "st.pacing", "st.mic"]
            if session.pipEnabled { ids.append("st.pip") }
            ids.append("st.all")
            gamepadRouter.updateItems(ids)
            gamepadRouter.onActivate = { id in
                switch id {
                case "st.mic":
                    redirectMicModel.value.toggle()
                    showToast(redirectMicModel.value ? "Mic on" : "Mic muted")
                case "st.pip":
                    animateOutAndRun(onEnterPip)
                case "st.all":
                    showingAllSettings = true
                default: break
                }
            }
            gamepadRouter.onStep = { id, delta in
                switch id {
                case "st.vol":
                    localVolumeModel.value = min(max(localVolumeModel.value + Double(delta) * 5, 0), 100)
                    session.applyLiveVolume()
                    LumaHaptics.selection()
                case "st.bitrate":
                    let maxIdx = Double(max(settingsBitrateTable.count - 1, 1))
                    let next = min(max(bitratePosModel.value + Double(delta), 0), maxIdx)
                    session.setBitrateSliderPosition(next)
                    _ = session.effectiveMainFrameController?.request(forBitrate: Int(bitrateModel.value.rounded()))
                    LumaHaptics.selection()
                case "st.pacing":
                    let interpSupported = FrameInterpolator.deviceSupportsInterpolation && session.itemRegistry.frameRate.value != 120
                    var modes = [FramePacingMode.queue.rawValue]
                    if interpSupported { modes.append(FramePacingMode.interpolation.rawValue) }
                    let idx = modes.firstIndex(of: framePacingModel.value) ?? 0
                    let next = min(max(idx + delta, 0), modes.count - 1)
                    if modes[next] != framePacingModel.value {
                        framePacingModel.value = modes[next]
                        session.setFramePacing(modes[next])
                        LumaHaptics.selection()
                    }
                default: break
                }
            }
        }
    }
}
#endif
