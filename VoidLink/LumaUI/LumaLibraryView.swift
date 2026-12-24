//
//  LumaLibraryView.swift
//  Luma
//

#if !os(tvOS)
import SwiftUI

/// The paired library: the selected game up top, every cover below.
struct LumaLibraryView: View {
    @ObservedObject var viewModel: LumaHomeViewModel
    @ObservedObject var artLoader: LumaSpotlightArtLoader
    let metrics: LumaLibraryMetrics

    private static let pageID = "library.page"

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    if let selected = viewModel.selectedApp {
                        LumaLibraryHero(
                            viewModel: viewModel,
                            app: selected,
                            sharpCover: artLoader.heroCover.flatMap { $0.itemID == selected.id ? $0.image : nil },
                            metrics: metrics
                        )
                    }
                    grid
                }
                .padding(metrics.sideInsets)
                .padding(.top, metrics.topPadding)
                .padding(.bottom, metrics.sidePadding)
                .id(Self.pageID)
            }
            .onReceive(viewModel.selectionMoved) { itemID in
                reveal(itemID, with: scroller)
            }
        }
        .modifier(LumaLibraryKeyboard(viewModel: viewModel))
        .onAppear { viewModel.gridColumns = metrics.columns }
        .onChange(of: metrics.columns) { viewModel.gridColumns = $0 }
    }

    private var grid: some View {
        LazyVGrid(columns: metrics.gridItems, spacing: metrics.gridSpacing) {
            ForEach(viewModel.apps) { item in
                LumaLibraryTile(viewModel: viewModel, item: item, isSelected: item.id == viewModel.selectedApp?.id)
            }
        }
        .padding(.top, metrics.heroGap)
        .lumaClearsForLaunch(.grid)
    }

    /// The first row brings the hero back; other rows scroll only as far as needed.
    private func reveal(_ itemID: String, with scroller: ScrollViewProxy) {
        let index = viewModel.apps.firstIndex(where: { $0.id == itemID }) ?? 0
        withAnimation(.easeInOut(duration: 0.3)) {
            if index < metrics.columns {
                scroller.scrollTo(Self.pageID, anchor: .top)
            } else {
                scroller.scrollTo(itemID)
            }
        }
    }
}

// MARK: - Hero

private struct LumaLibraryHero: View {
    @ObservedObject var viewModel: LumaHomeViewModel
    let app: LumaAppItem
    let sharpCover: CGImage?
    let metrics: LumaLibraryMetrics

    var body: some View {
        if metrics.isStacked {
            VStack(spacing: 24) {
                cover
                actions
            }
        } else {
            HStack(alignment: .bottom, spacing: 40) {
                cover
                VStack(alignment: .leading, spacing: 24) {
                    title
                    actions
                }
                .padding(.bottom, 8)
                Spacer(minLength: 0)
            }
        }
    }

    private var cover: some View {
        ZStack {
            LumaCoverArt(
                item: app,
                image: viewModel.boxArtImages[app.id],
                sharpImage: sharpCover,
                isMissingArt: viewModel.missingArtIDs.contains(app.id)
            )
            .id(app.id)
            .transition(.opacity)
        }
        .frame(width: metrics.heroCoverWidth, height: metrics.heroCoverHeight)
        .clipShape(RoundedRectangle(cornerRadius: LumaLibraryMetrics.heroRadius, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 30, y: 16)
        .animation(.easeInOut(duration: 0.3), value: app.id)
        .lumaOnGlobalFrame { frame in
            LumaLaunchTransition.shared.heroCoverFrame = frame
            if metrics.isStacked { LumaLaunchTransition.shared.heroTitleFrame = nil }
        }
        .lumaClearsForLaunch(.hero)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.name)
        .accessibilityHidden(!metrics.isStacked)
    }

    private var title: some View {
        ZStack(alignment: .bottomLeading) {
            Text(app.name)
                .font(.system(size: metrics.titleSize, weight: .bold))
                .tracking(metrics.titleSize * -0.03)
                .foregroundColor(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .shadow(color: .black.opacity(0.35), radius: 12, y: 2)
                .lumaOnGlobalFrame { frame in
                    LumaLaunchTransition.shared.heroTitleFrame = frame
                    LumaLaunchTransition.shared.heroTitleSize = metrics.titleSize
                }
                .id(app.id)
                .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.3), value: app.id)
        .lumaClearsForLaunch(.hero)
        .accessibilityAddTraits(.isHeader)
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button {
                LumaHaptics.medium()
                viewModel.launch(app)
            } label: {
                Label(app.isRunning ? "Resume" : "Play", systemImage: "play.fill")
                    .frame(maxWidth: metrics.isStacked ? .infinity : nil)
            }
            .buttonStyle(LumaPrimaryButtonStyle())

            if app.isRunning {
                Button {
                    LumaHaptics.light()
                    viewModel.quitRunningApp()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 50, height: 50)
                        .modifier(LumaGlassModifier(shape: Circle()))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Quit \(app.name)")
            }
        }
    }
}

// MARK: - Tiles

private struct LumaLibraryTile: View {
    @ObservedObject var viewModel: LumaHomeViewModel
    let item: LumaAppItem
    let isSelected: Bool

    var body: some View {
        Button(action: activate) {
            LumaCoverTile(
                item: item,
                image: viewModel.boxArtImages[item.id],
                isMissingArt: viewModel.missingArtIDs.contains(item.id),
                isSelected: isSelected
            )
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .simultaneousGesture(TapGesture(count: 2).onEnded { viewModel.launch(item) })
        #endif
        .accessibilityLabel(item.name)
        .accessibilityValue(item.isRunning ? "Running" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu { menu }
    }

    private func activate() {
        #if !os(macOS)
        // On touch, tapping the selected cover again launches it.
        if isSelected {
            LumaHaptics.medium()
            viewModel.launch(item)
            return
        }
        #endif
        LumaHaptics.selection()
        viewModel.selectApp(id: item.id)
    }

    @ViewBuilder
    private var menu: some View {
        Button {
            viewModel.launch(item)
        } label: {
            Label(item.isRunning ? "Resume" : "Play", systemImage: "play.fill")
        }
        if item.isRunning {
            Button {
                viewModel.quitRunningApp()
            } label: {
                Label("Quit App", systemImage: "stop.fill")
            }
        }
        Button {
            viewModel.openAppContextMenu(item)
        } label: {
            Label("More Options…", systemImage: "ellipsis.circle")
        }
    }
}

/// One cover in the grid. Every tile is the same size whatever its art or state.
struct LumaCoverTile: View {
    let item: LumaAppItem
    let image: LumaPlatformImage?
    let isMissingArt: Bool
    let isSelected: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: LumaLibraryMetrics.tileRadius, style: .continuous)
        Color.clear
            .aspectRatio(LumaLibraryMetrics.coverAspect, contentMode: .fit)
            .overlay(LumaCoverArt(item: item, image: image, isMissingArt: isMissingArt))
            .overlay(runningDot, alignment: .topTrailing)
            .clipShape(shape)
            .overlay(selectionRing.opacity(isSelected ? 1 : 0))
            .contentShape(shape)
            .animation(.easeInOut(duration: 0.2), value: isSelected)
    }

    /// White ring with a dark inner edge, so it also reads on white covers.
    private var selectionRing: some View {
        let radius = LumaLibraryMetrics.tileRadius
        let width = LumaLibraryMetrics.selectionRing
        return ZStack {
            RoundedRectangle(cornerRadius: radius - width, style: .continuous)
                .strokeBorder(Color.black.opacity(0.55), lineWidth: 1.5)
                .padding(width)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.white, lineWidth: width)
        }
    }

    @ViewBuilder
    private var runningDot: some View {
        if item.isRunning {
            Circle()
                .fill(LumaSpotlightStyle.liveDot)
                .frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
                .padding(12)
        }
    }
}

/// Art for one app: the drawn Desktop, its cover, or its title when there is no cover.
struct LumaCoverArt: View {
    let item: LumaAppItem
    let image: LumaPlatformImage?
    var sharpImage: CGImage?
    let isMissingArt: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if item.isDesktop {
                    LumaDesktopCover()
                } else if let cover {
                    cover
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .transition(.opacity)
                } else if isMissingArt {
                    titleTile(width: geometry.size.width)
                        .transition(.opacity)
                } else {
                    Color.white.opacity(0.06)
                }
            }
            .animation(.easeOut(duration: 0.25), value: image == nil)
            .animation(.easeOut(duration: 0.25), value: isMissingArt)
        }
    }

    private var cover: Image? {
        if let sharpImage { return Image(decorative: sharpImage, scale: 1) }
        return image.map(Image.init(lumaPlatformImage:))
    }

    private func titleTile(width: CGFloat) -> some View {
        LumaSpotlightStyle.titleTile
            .overlay(
                Text(item.name)
                    .font(.system(size: width * 0.135, weight: .bold))
                    .tracking(width * -0.003)
                    .foregroundColor(.white)
                    .lineLimit(5)
                    .minimumScaleFactor(0.6)
                    .padding(width * 0.1),
                alignment: .topLeading
            )
    }
}

// MARK: - Keyboard

/// Arrow keys move the selection and Return launches it.
private struct LumaLibraryKeyboard: ViewModifier {
    let viewModel: LumaHomeViewModel

    func body(content: Content) -> some View {
        if #available(iOS 17.0, macOS 14.0, *) {
            content.modifier(LumaLibraryKeyPress(viewModel: viewModel))
        } else {
            content
        }
    }
}

@available(iOS 17.0, macOS 14.0, *)
private struct LumaLibraryKeyPress: ViewModifier {
    let viewModel: LumaHomeViewModel
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            .onKeyPress(.leftArrow) { move(columns: -1) }
            .onKeyPress(.rightArrow) { move(columns: 1) }
            .onKeyPress(.upArrow) { move(rows: -1) }
            .onKeyPress(.downArrow) { move(rows: 1) }
            .onKeyPress(.return, phases: .down) { _ in
                guard LumaLaunchTransition.shared.stage == .library else { return .ignored }
                viewModel.launchSelectedApp()
                return .handled
            }
            .onAppear { isFocused = true }
            .onReceive(LumaLaunchTransition.shared.$stage) { stage in
                // Keys belong to the stream until the library is back.
                isFocused = stage == .library
            }
    }

    private func move(columns: Int = 0, rows: Int = 0) -> KeyPress.Result {
        guard LumaLaunchTransition.shared.stage == .library else { return .ignored }
        viewModel.moveSelection(columns: columns, rows: rows)
        return .handled
    }
}
#endif
