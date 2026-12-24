//
//  LumaLibraryMetrics.swift
//  Luma
//

#if !os(tvOS)
import SwiftUI

/// Every size on the library screen, derived from the space it is given.
struct LumaLibraryMetrics: Equatable {
    static let coverAspect: CGFloat = 0.75
    static let tileRadius: CGFloat = 14
    static let heroRadius: CGFloat = 22
    static let selectionRing: CGFloat = 3
    static let fadeDuration = 0.6

    /// Phone layout: centred cover, full-width Play, no title.
    let isStacked: Bool
    let sidePadding: CGFloat
    /// Padding inside the safe area that leaves equal margins on both sides of the screen.
    let sideInsets: EdgeInsets
    let topPadding: CGFloat
    let heroGap: CGFloat
    let heroCoverWidth: CGFloat
    let titleSize: CGFloat
    let columns: Int
    let gridSpacing: CGFloat

    /// - Parameters:
    ///   - size: The space inside the safe area.
    ///   - safeArea: What the safe area takes, such as the camera side of a phone in landscape.
    init(size: CGSize, safeArea: EdgeInsets) {
        isStacked = size.width < 600 && size.width < size.height

        #if os(macOS)
        let minimumTile: CGFloat = 148
        let coverWidth: CGFloat = 246
        sidePadding = 40
        titleSize = size.width < 1000 ? 52 : 68
        #else
        let isShort = size.height < 500
        let minimumTile: CGFloat = isStacked ? 100 : (isShort ? 110 : 140)
        let coverWidth: CGFloat = isStacked ? 210 : 240
        sidePadding = isStacked ? 20 : 28
        titleSize = 52
        #endif

        topPadding = isStacked ? 12 : 24
        heroGap = isStacked ? 24 : 40
        gridSpacing = isStacked ? 12 : 16
        // Short windows keep the first row of the grid in view.
        heroCoverWidth = min(coverWidth, max(120, size.height * 0.48 * Self.coverAspect))

        let margin = max(sidePadding, safeArea.leading, safeArea.trailing)
        sideInsets = EdgeInsets(
            top: 0, leading: margin - safeArea.leading,
            bottom: 0, trailing: margin - safeArea.trailing
        )

        let available = size.width - sideInsets.leading - sideInsets.trailing
        columns = max(3, Int((available + gridSpacing) / (minimumTile + gridSpacing)))
    }

    var heroCoverHeight: CGFloat { heroCoverWidth / Self.coverAspect }

    var gridItems: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: columns)
    }
}

enum LumaSpotlightStyle {
    static let base = Color(red: 9 / 255, green: 9 / 255, blue: 12 / 255)
    static let liveDot = Color(red: 0.239, green: 0.820, blue: 0.549)
    static let titleTile = LinearGradient(
        colors: [
            Color(red: 47 / 255, green: 95 / 255, blue: 99 / 255),
            Color(red: 20 / 255, green: 35 / 255, blue: 39 / 255)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}
#endif
