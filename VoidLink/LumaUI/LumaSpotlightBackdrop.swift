//
//  LumaSpotlightBackdrop.swift
//  Luma
//

#if !os(tvOS)
import CoreImage
import ImageIO
import SwiftUI

/// The selected game's art, prepared off the main thread: a sharp hero cover and a pre-blurred backdrop.
final class LumaSpotlightArtLoader: ObservableObject {
    struct Backdrop: Identifiable {
        /// Unique per change, so returning to a game that is still fading out starts a fresh layer.
        let id: Int
        /// `nil` paints the title-tile gradient.
        let image: CGImage?
        /// How far down the art the window's top edge sits.
        let anchor: CGFloat
        /// Widescreen art made for a full screen, rather than the game's cover.
        var isWide = false
    }

    #if os(macOS)
    static let shared = LumaSpotlightArtLoader()
    #endif

    @Published private(set) var backdrop: Backdrop?
    @Published private(set) var heroCover: (itemID: String, image: CGImage)?

    private final class Prepared {
        let cover: CGImage?
        let backdrop: CGImage

        init(cover: CGImage?, backdrop: CGImage) {
            self.cover = cover
            self.backdrop = backdrop
        }
    }

    private let queue = DispatchQueue(label: "com.max.luma.spotlightArt", qos: .userInitiated)
    private let cache: NSCache<NSString, Prepared> = {
        let cache = NSCache<NSString, Prepared>()
        cache.countLimit = 16
        return cache
    }()
    private var currentKey: String?
    private var generation = 0

    /// On-screen blur expressed as a share of the art's width.
    private let blurShare: CGFloat = {
        #if os(macOS)
        return 6 / 1584
        #else
        return UIDevice.current.userInterfaceIdiom == .phone ? 4 / 520 : 5 / 1000
        #endif
    }()

    func show(_ item: LumaAppItem?, thumbnail: LumaPlatformImage?, isMissingArt: Bool, heroBackdrop: LumaPlatformImage? = nil) {
        guard let item, !item.isDesktop else {
            showHorizon()
            return
        }

        // Prefer widescreen 16:9 Playnite hero art whenever available, keeping sharp boxart for the hero cover.
        if let heroBackdrop {
            let key = "\(item.id)#hero#\(ObjectIdentifier(heroBackdrop).hashValue)"
            if key == currentKey {
                if heroCover?.itemID != item.id, let fallbackCover = thumbnail?.lumaCGImage {
                    heroCover = (item.id, fallbackCover)
                }
                return
            }
            currentKey = key

            if let prepared = cache.object(forKey: key as NSString) {
                apply(prepared, itemID: item.id, anchor: Self.wideAnchor)
                if prepared.cover == nil, let fallbackCover = thumbnail?.lumaCGImage {
                    heroCover = (item.id, fallbackCover)
                }
                return
            }

            let path = AppAssetManager.boxArtPath(for: item.app)
            let fallbackCover = thumbnail?.lumaCGImage
            queue.async { [weak self] in
                guard let self, self.isCurrent(key) else { return }
                let cover = path.flatMap(Self.loadCover) ?? fallbackCover
                guard let heroCG = heroBackdrop.lumaCGImage,
                      let blurred = Self.blurredHeroBackdrop(from: heroCG) else { return }
                let prepared = Prepared(cover: cover, backdrop: blurred)
                self.cache.setObject(prepared, forKey: key as NSString)
                DispatchQueue.main.async {
                    guard self.currentKey == key else { return }
                    self.apply(prepared, itemID: item.id, anchor: Self.wideAnchor)
                }
            }
            return
        }

        guard let thumbnail else {
            // Until the art is known to be missing, keep what is on screen.
            if isMissingArt { present(key: "title", image: nil, anchor: 0) }
            return
        }

        // A refreshed cover arrives as a new image object, which makes a new key.
        let key = "\(item.id)#\(ObjectIdentifier(thumbnail).hashValue)"
        guard key != currentKey else { return }
        currentKey = key

        if let prepared = cache.object(forKey: key as NSString) {
            apply(prepared, itemID: item.id)
            return
        }

        let path = AppAssetManager.boxArtPath(for: item.app)
        queue.async { [weak self] in
            guard let self, self.isCurrent(key) else { return }
            let cover = path.flatMap(Self.loadCover) ?? thumbnail.lumaCGImage
            guard let cover, let blurred = Self.blurredBackdrop(from: cover, blurShare: self.blurShare) else { return }
            let prepared = Prepared(cover: cover, backdrop: blurred)
            self.cache.setObject(prepared, forKey: key as NSString)
            DispatchQueue.main.async {
                guard self.currentKey == key else { return }
                self.apply(prepared, itemID: item.id)
            }
        }
    }

    private func showHorizon() {
        let key = "horizon"
        guard key != currentKey else { return }
        currentKey = key
        queue.async { [weak self] in
            guard let self else { return }
            let prepared: Prepared
            if let cached = self.cache.object(forKey: key as NSString) {
                prepared = cached
            } else {
                guard let art = LumaHorizonArt.image, let blurred = Self.blurredBackdrop(from: art, blurShare: self.blurShare) else { return }
                prepared = Prepared(cover: nil, backdrop: blurred)
                self.cache.setObject(prepared, forKey: key as NSString)
            }
            DispatchQueue.main.async {
                guard self.currentKey == key else { return }
                self.push(image: prepared.backdrop, anchor: 0.33, isWide: true)
            }
        }
    }

    private func isCurrent(_ key: String) -> Bool {
        DispatchQueue.main.sync { currentKey == key }
    }

    private func present(key: String, image: CGImage?, anchor: CGFloat) {
        guard key != currentKey else { return }
        currentKey = key
        push(image: image, anchor: anchor)
    }

    private func apply(_ prepared: Prepared, itemID: String, anchor: CGFloat = 0.10) {
        if let cover = prepared.cover {
            heroCover = (itemID, cover)
        }
        push(image: prepared.backdrop, anchor: anchor, isWide: anchor == Self.wideAnchor)
    }

    private func push(image: CGImage?, anchor: CGFloat, isWide: Bool = false) {
        generation += 1
        backdrop = Backdrop(id: generation, image: image, anchor: anchor, isWide: isWide)
    }

    static let wideAnchor: CGFloat = 0.05

    // MARK: - Rendering

    private static let context = CIContext(options: [.cacheIntermediates: false])

    private static func loadCover(path: String) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1080,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Blurs once at a fixed working width, so nothing is blurred while scrolling.
    static func blurredBackdrop(from art: CGImage, blurShare: CGFloat = defaultBlurShare) -> CGImage? {
        let workingWidth: CGFloat = 1200
        let scale = workingWidth / CGFloat(art.width)
        let input = CIImage(cgImage: art)
            .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale])
        let output = input
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: workingWidth * blurShare])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.2])
        return context.createCGImage(output, from: input.extent.integral.insetBy(dx: 1, dy: 1))
    }

    /// Subtle photographic blur (`radius: 4`) for 16:9 Playnite hero backdrops so Home text & grid stay crisp and legible.
    static func blurredHeroBackdrop(from art: CGImage) -> CGImage? {
        let workingWidth: CGFloat = 1440
        let scale = min(1.0, workingWidth / CGFloat(max(art.width, 1)))
        let input = CIImage(cgImage: art)
            .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale])
        let output = input
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 4.0])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.12])
        return context.createCGImage(output, from: input.extent.integral.insetBy(dx: 1, dy: 1))
    }

    static let defaultBlurShare: CGFloat = {
        #if os(macOS)
        return 6 / 1584
        #else
        return UIDevice.current.userInterfaceIdiom == .phone ? 4 / 520 : 5 / 1000
        #endif
    }()
}

extension LumaPlatformImage {
    var lumaCGImage: CGImage? {
        #if canImport(UIKit)
        return cgImage
        #else
        return cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
    }
}

/// Full-bleed art behind the library, with scrims. Stays put while the page scrolls.
struct LumaSpotlightBackdrop: View {
    let backdrop: LumaSpotlightArtLoader.Backdrop?
    /// Trades the library's reading scrims for the launch screen's lighter vignette.
    var isConnecting = false
    var scrimAnimation: Animation? = LumaLaunchMotion.scrim
    /// Enlarges the art only; the scrims keep their place.
    var artScale: CGFloat = 1

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                LumaSpotlightStyle.base
                ZStack {
                    ForEach(backdrop.map { [$0] } ?? []) { layer in
                        artLayer(layer, size: size)
                            .zIndex(Double(layer.id))
                            .transition(Self.crossfade)
                    }
                }
                .scaleEffect(artScale)
                ZStack {
                    verticalScrim
                    if size.width >= 600 { horizontalScrim }
                }
                .opacity(isConnecting ? 0 : 1)
                .animation(scrimAnimation, value: isConnecting)
                LumaConnectingVignette(isWide: backdrop?.isWide ?? false)
                    .opacity(isConnecting ? 1 : 0)
                    .animation(scrimAnimation, value: isConnecting)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .animation(.easeInOut(duration: LumaLibraryMetrics.fadeDuration), value: backdrop?.id)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// New art fades in over the old, which stays opaque until covered so the screen never dips to black.
    private static let crossfade = AnyTransition.asymmetric(
        insertion: .opacity,
        removal: AnyTransition.opacity.animation(
            .linear(duration: 0.05).delay(LumaLibraryMetrics.fadeDuration)
        )
    )

    @ViewBuilder
    private func artLayer(_ layer: LumaSpotlightArtLoader.Backdrop, size: CGSize) -> some View {
        if let image = layer.image {
            let art = artSize(for: image, anchor: layer.anchor, in: size)
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .frame(width: art.width, height: art.height)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 0.8),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .offset(y: -art.height * layer.anchor)
                .frame(width: size.width, height: size.height, alignment: .top)
                .background(LumaSpotlightStyle.base)
                .clipped()
        } else {
            LumaSpotlightStyle.titleTile
        }
    }

    /// A little wider than the window, or larger where a tall window needs it.
    private func artSize(for image: CGImage, anchor: CGFloat, in size: CGSize) -> CGSize {
        let aspect = CGFloat(image.width) / CGFloat(max(image.height, 1))
        let heightToFill = size.height * 0.8 / (1 - anchor)
        let width = max(size.width * 1.1, heightToFill * aspect)
        return CGSize(width: width, height: width / aspect)
    }

    private var verticalScrim: some View {
        LinearGradient(
            stops: [
                .init(color: LumaSpotlightStyle.base.opacity(0.22), location: 0),
                .init(color: LumaSpotlightStyle.base.opacity(0.32), location: 0.34),
                .init(color: LumaSpotlightStyle.base.opacity(0.90), location: 0.70),
                .init(color: LumaSpotlightStyle.base.opacity(0.97), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var horizontalScrim: some View {
        LinearGradient(
            stops: [
                .init(color: LumaSpotlightStyle.base.opacity(0.55), location: 0),
                .init(color: LumaSpotlightStyle.base.opacity(0.32), location: 0.45),
                .init(color: LumaSpotlightStyle.base.opacity(0), location: 0.80)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}
#endif
