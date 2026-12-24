//
//  LumaStreamMenuViewController.swift
//  Luma
//

#if !os(tvOS)
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

@objcMembers
final class LumaBottomCornerPullGestureRecognizer: UIGestureRecognizer {
    @objc var excludePencilEvent: Bool = false

    @objc private(set) var pullProgress: CGFloat = 0
    @objc private(set) var isThresholdReached: Bool = false
    @objc private(set) var startedOnLeftCorner: Bool = true
    @objc private(set) var didCommitTrigger: Bool = false
    @objc private(set) var startTouchPoint: CGPoint = .zero
    @objc private(set) var currentTouchPoint: CGPoint = .zero

    private weak var trackedTouch: UITouch?
    private var startPoint: CGPoint = .zero
    private var lastPoint: CGPoint = .zero
    private var lastTimestamp: TimeInterval = 0
    private var upwardVelocity: CGFloat = 0
    private var lastInward: CGFloat = 0
    private var selectionFeedback: UISelectionFeedbackGenerator?
    private var thresholdFeedback: UIImpactFeedbackGenerator?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard trackedTouch == nil,
              touches.count == 1,
              (event.allTouches?.count ?? 1) == 1,
              let touch = touches.first,
              let view = self.view else {
            state = .failed
            return
        }

        if excludePencilEvent && touch.type != .direct {
            state = .failed
            return
        }

        if OnScreenWidgetView.deferSlideGestureDueToAutoDockRestore {
            state = .failed
            return
        }

        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else {
            state = .failed
            return
        }

        let point = touch.location(in: view)
        let sideInset = max(view.safeAreaInsets.left, view.safeAreaInsets.right)
        let cornerWidth = min(max(120.0, bounds.width * 0.24, sideInset + 72.0), bounds.width * 0.34)
        let cornerHeight = min(max(112.0, bounds.height * 0.26, view.safeAreaInsets.bottom + 76.0), bounds.height * 0.34)

        let inBottomBand = point.y >= bounds.height - cornerHeight
        let inLeftCorner = point.x <= cornerWidth
        let inRightCorner = point.x >= bounds.width - cornerWidth

        guard inBottomBand && (inLeftCorner || inRightCorner) else {
            state = .failed
            return
        }

        trackedTouch = touch
        startPoint = point
        startTouchPoint = point
        currentTouchPoint = point
        lastPoint = point
        lastTimestamp = touch.timestamp
        upwardVelocity = 0
        lastInward = 0
        startedOnLeftCorner = inLeftCorner
        pullProgress = 0
        isThresholdReached = false
        didCommitTrigger = false

        let selGen = UISelectionFeedbackGenerator()
        selGen.prepare()
        selectionFeedback = selGen

        let impactGen = UIImpactFeedbackGenerator(style: .medium)
        impactGen.prepare()
        thresholdFeedback = impactGen
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let trackedTouch else { return }
        if (event.allTouches?.count ?? 1) > 1 {
            self.trackedTouch = nil
            state = (state == .began || state == .changed) ? .cancelled : .failed
            return
        }
        guard touches.contains(trackedTouch), let view = self.view else { return }

        if OnScreenWidgetView.deferSlideGestureDueToAutoDockRestore {
            self.trackedTouch = nil
            state = (state == .began || state == .changed) ? .cancelled : .failed
            return
        }

        let current = trackedTouch.location(in: view)
        currentTouchPoint = current
        let dt = touchTimestampDelta(trackedTouch.timestamp)
        if dt > 0.0005 {
            let instantUpVel = (lastPoint.y - current.y) / CGFloat(dt)
            upwardVelocity = upwardVelocity * 0.55 + instantUpVel * 0.45
        }
        lastPoint = current
        lastTimestamp = trackedTouch.timestamp

        let rise = startPoint.y - current.y
        let inward = startedOnLeftCorner ? (current.x - startPoint.x) : (startPoint.x - current.x)
        lastInward = inward

        let distanceThreshold = min(max(min(view.bounds.width, view.bounds.height) * 0.10, 44.0), 68.0)

        if state == .possible {
            if rise < -18.0 || inward < -36.0 {
                self.trackedTouch = nil
                state = .failed
                return
            }

            let effectiveDist = hypot(max(0.0, inward), max(0.0, rise))
            if rise >= 6.0 && inward >= -28.0 && effectiveDist >= 8.0 {
                updateProgressMetrics(rise: rise, inward: inward, distanceThreshold: distanceThreshold)
                selectionFeedback?.selectionChanged()
                thresholdFeedback?.prepare()
                state = .began
            }
            return
        }

        guard state == .began || state == .changed else { return }

        let wasReady = isThresholdReached
        updateProgressMetrics(rise: rise, inward: inward, distanceThreshold: distanceThreshold)

        if !wasReady && isThresholdReached {
            thresholdFeedback?.impactOccurred()
            thresholdFeedback?.prepare()
        }

        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .began || state == .changed {
            let flickCommit = pullProgress >= 0.45 && upwardVelocity >= 420.0 && lastInward >= -28.0
            if isThresholdReached || flickCommit {
                if !isThresholdReached {
                    thresholdFeedback?.impactOccurred()
                }
                isThresholdReached = true
                didCommitTrigger = true
                state = .ended
            } else {
                didCommitTrigger = false
                state = .cancelled
            }
        } else if state == .possible {
            state = .failed
        }
        trackedTouch = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .began || state == .changed {
            didCommitTrigger = false
            state = .cancelled
        } else if state == .possible {
            state = .failed
        }
        trackedTouch = nil
    }

    override func reset() {
        super.reset()
        trackedTouch = nil
        startPoint = .zero
        startTouchPoint = .zero
        currentTouchPoint = .zero
        lastPoint = .zero
        lastTimestamp = 0
        upwardVelocity = 0
        lastInward = 0
        pullProgress = 0
        isThresholdReached = false
        didCommitTrigger = false
        selectionFeedback = nil
        thresholdFeedback = nil
    }

    private func touchTimestampDelta(_ timestamp: TimeInterval) -> TimeInterval {
        let delta = timestamp - lastTimestamp
        return delta > 0 ? delta : 0
    }

    private func updateProgressMetrics(rise: CGFloat, inward: CGFloat, distanceThreshold: CGFloat) {
        let positiveRise = max(0.0, rise)
        let positiveInward = max(0.0, inward)
        let effectiveDist = hypot(positiveInward, positiveRise)

        let distFraction = distanceThreshold > 0 ? (effectiveDist / distanceThreshold) : 0
        let riseFraction = positiveRise / 30.0
        let rawProgress = min(distFraction, riseFraction)
        let clampedProgress = max(0.0, min(rawProgress, 1.4))
        pullProgress = clampedProgress

        if !isThresholdReached {
            if clampedProgress >= 1.0 && inward >= -28.0 {
                isThresholdReached = true
            }
        } else if clampedProgress < 0.86 || inward < -34.0 {
            isThresholdReached = false
        }
    }
}

@objcMembers
final class LumaCornerPullPeekOverlayView: UIView {
    private let scrimLayer = CAGradientLayer()

    private let cardShadowContainer = UIView()
    private let cardBlurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let cardTintView = UIView()
    private let cardContentStack = UIStackView()
    private let cardLiveDot = UIView()
    private let cardTitleLabel = UILabel()
    private let cardTelemetryLabel = UILabel()
    private let cardTilesStack = UIStackView()
    private let cardQuickPillsStack = UIStackView()

    private let dockShadowContainer = UIView()
    private let dockBlurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let dockTintView = UIView()
    private let dockProgressBar = UIView()
    private let dockProgressGradient = CAGradientLayer()
    private let dockTabsStack = UIStackView()
    private var nonSelectedTabLabels: [UILabel] = []
    private var tabContainers: [UIView] = []

    // Finger-local tactile ring & soft slate glow (sized to peek cleanly outside a thumb pad)
    private let fingerContainer = UIView()
    private let fingerGlowView = UIImageView()
    private let fingerTrackLayer = CAShapeLayer()
    private let fingerProgressLayer = CAShapeLayer()
    private let fingerRippleLayer = CAShapeLayer()
    private let fingerChevronView = UIImageView()

    private var currentProgress: CGFloat = 0
    private var isReadyHighlighted: Bool = false
    private var pulledFromLeft: Bool = true
    private var lastAppliedNarrow: Bool?
    private var isTrackingSession: Bool = false
    private var lastTouchPoint: CGPoint = .zero

    private let smokedBaseColor = UIColor(red: 0.118, green: 0.118, blue: 0.140, alpha: 0.78)
    private let smokedBorderColor = UIColor.white.withAlphaComponent(0.16)
    private let activeFillColor = UIColor(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0, alpha: 0.28)
    private let activeBorderColor = UIColor(red: 168.0 / 255.0, green: 196.0 / 255.0, blue: 232.0 / 255.0, alpha: 0.56)
    private let activeTextColor = UIColor(red: 238.0 / 255.0, green: 244.0 / 255.0, blue: 252.0 / 255.0, alpha: 1.0)
    private let secondaryTextColor = UIColor.white.withAlphaComponent(0.60)
    private let liveGreenColor = UIColor(red: 0.239, green: 0.820, blue: 0.549, alpha: 1.0)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        backgroundColor = .clear
        overrideUserInterfaceStyle = .dark
        buildHierarchy()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateMetadata(
        appName: String?,
        width: Int,
        height: Int,
        fps: Int,
        bitrateKbps: Int,
        isHDR: Bool
    ) {
        let resolvedName = (appName?.isEmpty == false) ? appName! : "Streaming"
        cardTitleLabel.text = resolvedName

        var parts: [String] = []
        if width > 0 && height > 0 {
            parts.append("\(width)×\(height)")
        }
        if fps > 0 {
            parts.append("\(fps) FPS")
        }
        if bitrateKbps > 0 {
            let mbps = Int((Double(bitrateKbps) / 1000.0).rounded())
            parts.append("\(mbps) Mbps")
        }
        if isHDR {
            parts.append("HDR")
        }
        cardTelemetryLabel.text = parts.joined(separator: " · ")
    }

    func update(for recognizer: LumaBottomCornerPullGestureRecognizer) {
        switch recognizer.state {
        case .began:
            isTrackingSession = true
            pulledFromLeft = recognizer.startedOnLeftCorner
            lastTouchPoint = recognizer.currentTouchPoint
            isReadyHighlighted = false
            layer.removeAllAnimations()
            dockShadowContainer.layer.removeAllAnimations()
            cardShadowContainer.layer.removeAllAnimations()
            fingerContainer.layer.removeAllAnimations()
            fingerRippleLayer.removeAllAnimations()
            isHidden = false
            setNeedsLayout()
            layoutIfNeeded()
            applyInteractiveState(
                progress: recognizer.pullProgress,
                ready: recognizer.isThresholdReached,
                touchPoint: recognizer.currentTouchPoint,
                animateReadyChange: false
            )

        case .changed:
            guard isTrackingSession else { return }
            pulledFromLeft = recognizer.startedOnLeftCorner
            lastTouchPoint = recognizer.currentTouchPoint
            applyInteractiveState(
                progress: recognizer.pullProgress,
                ready: recognizer.isThresholdReached,
                touchPoint: recognizer.currentTouchPoint,
                animateReadyChange: true
            )

        case .ended:
            guard isTrackingSession else { return }
            lastTouchPoint = recognizer.currentTouchPoint
            if recognizer.didCommitTrigger {
                applyInteractiveState(
                    progress: max(1.0, recognizer.pullProgress),
                    ready: true,
                    touchPoint: recognizer.currentTouchPoint,
                    animateReadyChange: true
                )
            } else {
                animateCancelAndHide()
            }

        case .cancelled, .failed:
            if isTrackingSession {
                animateCancelAndHide()
            }

        default:
            break
        }
    }

    func resetImmediately() {
        isTrackingSession = false
        currentProgress = 0
        isReadyHighlighted = false
        layer.removeAllAnimations()
        dockShadowContainer.layer.removeAllAnimations()
        cardShadowContainer.layer.removeAllAnimations()
        fingerContainer.layer.removeAllAnimations()
        fingerRippleLayer.removeAllAnimations()
        scrimLayer.opacity = 0
        dockShadowContainer.alpha = 0
        cardShadowContainer.alpha = 0
        fingerContainer.alpha = 0
        fingerRippleLayer.opacity = 0
        isHidden = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scrimLayer.frame = bounds
        CATransaction.commit()

        let insets = safeAreaInsets
        let isNarrow = bounds.width < 430
        if lastAppliedNarrow != isNarrow {
            lastAppliedNarrow = isNarrow
            updateDockCompactLayout(isNarrow: isNarrow)
        }

        let symmetricSide = max(max(insets.left, insets.right), 14)
        let bottomInset = max(insets.bottom, 12)

        // Dock size and resting frame (matches LumaStreamMenuView.floatingDock)
        let dockFitSize = dockTabsStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let dockWidth = min(bounds.width - symmetricSide * 2, dockFitSize.width + 10)
        let dockHeight = max(44, dockFitSize.height + 10)
        let dockFrame = CGRect(
            x: (bounds.width - dockWidth) * 0.5,
            y: bounds.height - bottomInset - dockHeight,
            width: dockWidth,
            height: dockHeight
        )
        dockShadowContainer.bounds = CGRect(origin: .zero, size: dockFrame.size)
        dockShadowContainer.center = CGPoint(x: dockFrame.midX, y: dockFrame.midY)
        dockBlurView.frame = dockShadowContainer.bounds
        dockTintView.frame = dockShadowContainer.bounds
        dockBlurView.layer.cornerRadius = dockHeight * 0.5
        dockShadowContainer.layer.shadowPath = UIBezierPath(roundedRect: dockShadowContainer.bounds, cornerRadius: dockHeight * 0.5).cgPath
        dockTabsStack.frame = dockShadowContainer.bounds.insetBy(dx: 5, dy: 5)

        // Peeking Session card preview frame (matches LumaStreamMenuView.popoverCard full layout)
        let cardWidth = min(528, max(240, bounds.width - symmetricSide * 2))
        let contentFitHeight = cardContentStack.systemLayoutSizeFitting(
            CGSize(width: cardWidth - 32, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        let cardHeight = max(168, ceil(contentFitHeight) + 32)
        let cardFrame = CGRect(
            x: (bounds.width - cardWidth) * 0.5,
            y: dockFrame.minY - 14 - cardHeight,
            width: cardWidth,
            height: cardHeight
        )
        cardShadowContainer.bounds = CGRect(origin: .zero, size: cardFrame.size)
        cardShadowContainer.center = CGPoint(x: cardFrame.midX, y: cardFrame.midY)
        cardBlurView.frame = cardShadowContainer.bounds
        cardTintView.frame = cardShadowContainer.bounds
        cardShadowContainer.layer.shadowPath = UIBezierPath(roundedRect: cardShadowContainer.bounds, cornerRadius: 24).cgPath

        updateProgressBarGeometry(progress: currentProgress)
    }

    private func buildHierarchy() {
        // Vertical dark gradient scrim matching LumaStreamMenuView
        scrimLayer.colors = [
            UIColor.black.withAlphaComponent(0.18).cgColor,
            UIColor.black.withAlphaComponent(0.56).cgColor
        ]
        scrimLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        scrimLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        scrimLayer.opacity = 0
        layer.addSublayer(scrimLayer)

        // Peeking Session card preview
        cardShadowContainer.backgroundColor = .clear
        cardShadowContainer.layer.shadowColor = UIColor.black.cgColor
        cardShadowContainer.layer.shadowOpacity = 0.45
        cardShadowContainer.layer.shadowRadius = 26
        cardShadowContainer.layer.shadowOffset = CGSize(width: 0, height: 14)
        cardShadowContainer.alpha = 0
        addSubview(cardShadowContainer)

        cardBlurView.layer.cornerRadius = 24
        cardBlurView.layer.cornerCurve = .continuous
        cardBlurView.layer.masksToBounds = true
        cardBlurView.layer.borderWidth = 0.5
        cardBlurView.layer.borderColor = smokedBorderColor.cgColor
        cardShadowContainer.addSubview(cardBlurView)

        cardTintView.backgroundColor = smokedBaseColor
        cardBlurView.contentView.addSubview(cardTintView)

        cardLiveDot.backgroundColor = liveGreenColor
        cardLiveDot.layer.cornerRadius = 3.5
        cardLiveDot.translatesAutoresizingMaskIntoConstraints = false

        cardTitleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        cardTitleLabel.textColor = UIColor(red: 245.0 / 255.0, green: 245.0 / 255.0, blue: 247.0 / 255.0, alpha: 1.0)
        cardTitleLabel.lineBreakMode = .byTruncatingTail
        cardTitleLabel.text = "Streaming"

        cardTelemetryLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        cardTelemetryLabel.textColor = secondaryTextColor
        cardTelemetryLabel.lineBreakMode = .byTruncatingTail
        cardTelemetryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cardTelemetryLabel.setContentHuggingPriority(.required, for: .horizontal)

        let headerRow = UIStackView(arrangedSubviews: [cardLiveDot, cardTitleLabel, UIView(), cardTelemetryLabel])
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 8
        headerRow.translatesAutoresizingMaskIntoConstraints = false

        cardTilesStack.axis = .horizontal
        cardTilesStack.distribution = .fillEqually
        cardTilesStack.spacing = 8
        cardTilesStack.translatesAutoresizingMaskIntoConstraints = false

        let tileConfigs: [(String, String, Bool)] = [
            ("Resume", "play.fill", true),
            ("Disconnect", "rectangle.portrait.and.arrow.right", false),
            ("Quit Game", "power", false)
        ]
        for (title, symbol, isPrimary) in tileConfigs {
            let tile = UIView()
            tile.layer.cornerRadius = 13
            tile.layer.cornerCurve = .continuous
            tile.backgroundColor = isPrimary ? activeFillColor : UIColor.white.withAlphaComponent(0.08)
            tile.layer.borderWidth = isPrimary ? 1.0 : 0.5
            tile.layer.borderColor = (isPrimary ? activeBorderColor : UIColor.white.withAlphaComponent(0.12)).cgColor

            let img = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)))
            img.tintColor = isPrimary ? activeTextColor : (title == "Quit Game" ? UIColor(red: 1.0, green: 105.0 / 255.0, blue: 97.0 / 255.0, alpha: 1.0) : .white)
            img.contentMode = .scaleAspectFit

            let lbl = UILabel()
            lbl.text = title
            lbl.font = .systemFont(ofSize: 12, weight: .medium)
            lbl.textColor = isPrimary ? activeTextColor : UIColor(red: 245.0 / 255.0, green: 245.0 / 255.0, blue: 247.0 / 255.0, alpha: 0.96)
            lbl.textAlignment = .center

            let col = UIStackView(arrangedSubviews: [img, lbl])
            col.axis = .vertical
            col.alignment = .center
            col.spacing = 5
            col.translatesAutoresizingMaskIntoConstraints = false
            tile.addSubview(col)
            NSLayoutConstraint.activate([
                col.topAnchor.constraint(equalTo: tile.topAnchor, constant: 12),
                col.bottomAnchor.constraint(equalTo: tile.bottomAnchor, constant: -12),
                col.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 6),
                col.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -6)
            ])
            cardTilesStack.addArrangedSubview(tile)
        }

        let hairline = UIView()
        hairline.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        hairline.translatesAutoresizingMaskIntoConstraints = false
        hairline.heightAnchor.constraint(equalToConstant: 0.5).isActive = true

        cardQuickPillsStack.axis = .horizontal
        cardQuickPillsStack.distribution = .fillEqually
        cardQuickPillsStack.spacing = 7
        cardQuickPillsStack.translatesAutoresizingMaskIntoConstraints = false

        let quickConfigs: [(String, String?)] = [
            ("Perf", "speedometer"),
            ("Keyboard", "keyboard"),
            ("Alt + Tab", nil),
            ("Esc", nil)
        ]
        for (title, symbol) in quickConfigs {
            let pill = UIView()
            pill.layer.cornerRadius = 10
            pill.layer.cornerCurve = .continuous
            pill.backgroundColor = UIColor.white.withAlphaComponent(0.08)
            pill.layer.borderWidth = 0.5
            pill.layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor

            let row = UIStackView()
            row.axis = .horizontal
            row.alignment = .center
            row.spacing = 5
            row.translatesAutoresizingMaskIntoConstraints = false

            if let symbol {
                let img = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .medium)))
                img.tintColor = secondaryTextColor
                img.contentMode = .scaleAspectFit
                img.setContentHuggingPriority(.required, for: .horizontal)
                row.addArrangedSubview(img)
            }

            let lbl = UILabel()
            lbl.text = title
            lbl.font = .systemFont(ofSize: 12, weight: .medium)
            lbl.textColor = secondaryTextColor
            lbl.adjustsFontSizeToFitWidth = true
            lbl.minimumScaleFactor = 0.75
            row.addArrangedSubview(lbl)

            pill.addSubview(row)
            NSLayoutConstraint.activate([
                row.centerXAnchor.constraint(equalTo: pill.centerXAnchor),
                row.topAnchor.constraint(equalTo: pill.topAnchor, constant: 8),
                row.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -8),
                row.leadingAnchor.constraint(greaterThanOrEqualTo: pill.leadingAnchor, constant: 6),
                row.trailingAnchor.constraint(lessThanOrEqualTo: pill.trailingAnchor, constant: -6)
            ])
            cardQuickPillsStack.addArrangedSubview(pill)
        }

        cardContentStack.axis = .vertical
        cardContentStack.alignment = .fill
        cardContentStack.spacing = 12
        cardContentStack.translatesAutoresizingMaskIntoConstraints = false
        cardContentStack.addArrangedSubview(headerRow)
        cardContentStack.addArrangedSubview(cardTilesStack)
        cardContentStack.addArrangedSubview(hairline)
        cardContentStack.addArrangedSubview(cardQuickPillsStack)

        cardBlurView.contentView.addSubview(cardContentStack)
        NSLayoutConstraint.activate([
            cardLiveDot.widthAnchor.constraint(equalToConstant: 7),
            cardLiveDot.heightAnchor.constraint(equalToConstant: 7),
            cardContentStack.topAnchor.constraint(equalTo: cardBlurView.contentView.topAnchor, constant: 16),
            cardContentStack.bottomAnchor.constraint(equalTo: cardBlurView.contentView.bottomAnchor, constant: -16),
            cardContentStack.leadingAnchor.constraint(equalTo: cardBlurView.contentView.leadingAnchor, constant: 16),
            cardContentStack.trailingAnchor.constraint(equalTo: cardBlurView.contentView.trailingAnchor, constant: -16)
        ])

        // Floating smoked-glass dock matching LumaStreamMenuView.floatingDock
        dockShadowContainer.backgroundColor = .clear
        dockShadowContainer.layer.shadowColor = UIColor.black.cgColor
        dockShadowContainer.layer.shadowOpacity = 0.45
        dockShadowContainer.layer.shadowRadius = 24
        dockShadowContainer.layer.shadowOffset = CGSize(width: 0, height: 12)
        dockShadowContainer.alpha = 0
        addSubview(dockShadowContainer)

        dockBlurView.layer.masksToBounds = true
        dockBlurView.layer.borderWidth = 0.5
        dockBlurView.layer.borderColor = smokedBorderColor.cgColor
        dockShadowContainer.addSubview(dockBlurView)

        dockTintView.backgroundColor = smokedBaseColor
        dockBlurView.contentView.addSubview(dockTintView)

        // Top-rim slate progress hairline
        dockProgressBar.layer.masksToBounds = true
        dockProgressGradient.colors = [
            UIColor(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0, alpha: 0.42).cgColor,
            UIColor(red: 168.0 / 255.0, green: 196.0 / 255.0, blue: 232.0 / 255.0, alpha: 0.96).cgColor
        ]
        dockProgressGradient.startPoint = CGPoint(x: 0, y: 0.5)
        dockProgressGradient.endPoint = CGPoint(x: 1, y: 0.5)
        dockProgressBar.layer.addSublayer(dockProgressGradient)
        dockBlurView.contentView.addSubview(dockProgressBar)

        dockTabsStack.axis = .horizontal
        dockTabsStack.alignment = .center
        dockTabsStack.spacing = 4
        dockBlurView.contentView.addSubview(dockTabsStack)

        let tabs: [(String, String, Bool)] = [
            ("Session", "play.fill", true),
            ("Shortcuts", "command", false),
            ("Controls", "gamecontroller", false),
            ("Stream", "slider.vertical.3", false)
        ]

        for (title, symbol, isSelected) in tabs {
            let pill = UIView()
            pill.layer.cornerRadius = 17
            pill.layer.cornerCurve = .continuous
            pill.backgroundColor = isSelected ? activeFillColor : .clear
            pill.layer.borderWidth = isSelected ? 0.85 : 0
            pill.layer.borderColor = isSelected ? activeBorderColor.cgColor : UIColor.clear.cgColor

            let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)))
            icon.tintColor = isSelected ? activeTextColor : secondaryTextColor
            icon.contentMode = .scaleAspectFit

            let label = UILabel()
            label.text = title
            label.font = .systemFont(ofSize: 13, weight: isSelected ? .semibold : .medium)
            label.textColor = isSelected ? activeTextColor : secondaryTextColor

            let row = UIStackView(arrangedSubviews: [icon, label])
            row.axis = .horizontal
            row.alignment = .center
            row.spacing = 6
            row.translatesAutoresizingMaskIntoConstraints = false
            pill.addSubview(row)

            NSLayoutConstraint.activate([
                row.topAnchor.constraint(equalTo: pill.topAnchor, constant: 9),
                row.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -9),
                row.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 14),
                row.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -14)
            ])

            if !isSelected {
                nonSelectedTabLabels.append(label)
            }
            tabContainers.append(pill)
            dockTabsStack.addArrangedSubview(pill)
        }

        // Finger-local halo + progress ring + floating upward chevron
        let fingerSize: CGFloat = 68
        let ringRadius: CGFloat = 30
        let ringCenter = CGPoint(x: fingerSize * 0.5, y: fingerSize * 0.5)
        let ringPath = UIBezierPath(
            arcCenter: ringCenter,
            radius: ringRadius,
            startAngle: -.pi * 0.5,
            endAngle: .pi * 1.5,
            clockwise: true
        ).cgPath

        fingerContainer.bounds = CGRect(x: 0, y: 0, width: fingerSize, height: fingerSize)
        fingerContainer.backgroundColor = .clear
        fingerContainer.alpha = 0
        addSubview(fingerContainer)

        fingerGlowView.image = Self.makeFingerGlowImage(size: 120)
        fingerGlowView.bounds = CGRect(x: 0, y: 0, width: 120, height: 120)
        fingerGlowView.center = ringCenter
        fingerGlowView.contentMode = .scaleAspectFit
        fingerContainer.addSubview(fingerGlowView)

        fingerTrackLayer.frame = fingerContainer.bounds
        fingerTrackLayer.path = ringPath
        fingerTrackLayer.fillColor = UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 0.28).cgColor
        fingerTrackLayer.strokeColor = UIColor.white.withAlphaComponent(0.18).cgColor
        fingerTrackLayer.lineWidth = 1.75
        fingerContainer.layer.addSublayer(fingerTrackLayer)

        fingerProgressLayer.frame = fingerContainer.bounds
        fingerProgressLayer.path = ringPath
        fingerProgressLayer.fillColor = UIColor.clear.cgColor
        fingerProgressLayer.strokeColor = UIColor(red: 168.0 / 255.0, green: 196.0 / 255.0, blue: 232.0 / 255.0, alpha: 0.95).cgColor
        fingerProgressLayer.lineWidth = 2.6
        fingerProgressLayer.lineCap = .round
        fingerProgressLayer.strokeStart = 0
        fingerProgressLayer.strokeEnd = 0
        fingerProgressLayer.shadowColor = UIColor(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0, alpha: 1.0).cgColor
        fingerProgressLayer.shadowOpacity = 0.65
        fingerProgressLayer.shadowRadius = 6
        fingerProgressLayer.shadowOffset = .zero
        fingerContainer.layer.addSublayer(fingerProgressLayer)

        fingerRippleLayer.frame = fingerContainer.bounds
        fingerRippleLayer.path = ringPath
        fingerRippleLayer.fillColor = UIColor.clear.cgColor
        fingerRippleLayer.strokeColor = activeTextColor.cgColor
        fingerRippleLayer.lineWidth = 2.0
        fingerRippleLayer.opacity = 0
        fingerContainer.layer.addSublayer(fingerRippleLayer)

        let chevronConfig = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        fingerChevronView.image = UIImage(systemName: "chevron.up", withConfiguration: chevronConfig)
        fingerChevronView.tintColor = UIColor(red: 168.0 / 255.0, green: 196.0 / 255.0, blue: 232.0 / 255.0, alpha: 0.95)
        fingerChevronView.bounds = CGRect(x: 0, y: 0, width: 16, height: 12)
        fingerChevronView.center = CGPoint(x: ringCenter.x, y: -11)
        fingerChevronView.contentMode = .scaleAspectFit
        fingerChevronView.layer.shadowColor = UIColor.black.cgColor
        fingerChevronView.layer.shadowOpacity = 0.65
        fingerChevronView.layer.shadowRadius = 4
        fingerChevronView.layer.shadowOffset = CGSize(width: 0, height: 1)
        fingerContainer.addSubview(fingerChevronView)
    }

    private static func makeFingerGlowImage(size: CGFloat) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            let colors = [
                UIColor(red: 168.0 / 255.0, green: 196.0 / 255.0, blue: 232.0 / 255.0, alpha: 0.36).cgColor,
                UIColor(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0, alpha: 0.14).cgColor,
                UIColor(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0, alpha: 0.0).cgColor
            ] as CFArray
            let locations: [CGFloat] = [0.0, 0.52, 1.0]
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations) else {
                return
            }
            let center = CGPoint(x: size * 0.5, y: size * 0.5)
            ctx.cgContext.drawRadialGradient(
                gradient,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: size * 0.5,
                options: []
            )
        }
    }

    private func playFingerThresholdRipple() {
        fingerRippleLayer.removeAllAnimations()
        let scaleAnim = CABasicAnimation(keyPath: "transform.scale")
        scaleAnim.fromValue = 1.0
        scaleAnim.toValue = 1.68

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = 0.78
        opacityAnim.toValue = 0.0

        let group = CAAnimationGroup()
        group.animations = [scaleAnim, opacityAnim]
        group.duration = 0.36
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        group.isRemovedOnCompletion = true

        fingerRippleLayer.opacity = 0
        fingerRippleLayer.add(group, forKey: "thresholdRipple")
    }

    private func updateDockCompactLayout(isNarrow: Bool) {
        for label in nonSelectedTabLabels {
            label.isHidden = isNarrow
        }
    }

    private func applyInteractiveState(progress: CGFloat, ready: Bool, touchPoint: CGPoint, animateReadyChange: Bool) {
        currentProgress = progress
        let clamped = max(0.0, min(progress, 1.0))
        let overshoot = max(0.0, progress - 1.0)
        let eased = CGFloat(pow(Double(clamped), 0.82))

        // Scrim builds gently toward LumaStreamMenuView's backdrop
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scrimLayer.opacity = Float(0.65 * clamped)
        fingerProgressLayer.strokeEnd = clamped
        fingerProgressLayer.strokeColor = (ready
            ? activeTextColor
            : UIColor(red: 168.0 / 255.0, green: 196.0 / 255.0, blue: 232.0 / 255.0, alpha: 0.95)).cgColor
        fingerProgressLayer.lineWidth = ready ? 3.1 : 2.6
        fingerTrackLayer.fillColor = (ready
            ? UIColor(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0, alpha: 0.22)
            : UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 0.28)).cgColor
        CATransaction.commit()

        // Finger-local halo + ring follows touch point live (peeks cleanly outside fingertip)
        let fingerScale = 0.84 + 0.16 * eased + (ready ? 0.06 : 0.0) + (overshoot * 0.08)
        fingerContainer.center = touchPoint
        fingerContainer.alpha = min(1.0, max(0.32, clamped / 0.12))
        fingerContainer.transform = CGAffineTransform(scaleX: fingerScale, y: fingerScale)
        fingerGlowView.alpha = 0.45 + 0.55 * clamped
        fingerChevronView.alpha = ready ? 1.0 : (0.55 + 0.40 * clamped)
        fingerChevronView.tintColor = ready
            ? activeTextColor
            : UIColor(red: 168.0 / 255.0, green: 196.0 / 255.0, blue: 232.0 / 255.0, alpha: 0.95)
        fingerChevronView.transform = CGAffineTransform(translationX: 0, y: -4.0 * clamped)

        // Dock rises from below bottom edge, subtly biased toward pulled corner early in the drag
        let biasSign: CGFloat = pulledFromLeft ? -1.0 : 1.0
        let dockTx = biasSign * 22.0 * (1.0 - eased)
        let dockTy = 74.0 * (1.0 - eased) - (overshoot * 14.0)
        let baseScale = 0.88 + 0.12 * eased + (ready ? 0.02 : 0.0)
        dockShadowContainer.alpha = min(1.0, max(0.0, clamped / 0.18))
        dockShadowContainer.transform = CGAffineTransform(translationX: dockTx, y: dockTy)
            .scaledBy(x: baseScale, y: baseScale)

        // Peeking Session card trails behind the dock past ~28% pull and lands right near its final resting pose
        let cardFrac = max(0.0, min((clamped - 0.26) / 0.74, 1.0))
        let cardEased = CGFloat(pow(Double(cardFrac), 0.85))
        let cardTy = 64.0 * (1.0 - cardEased) + 10.0 - (overshoot * 10.0)
        let cardScale = 0.94 + 0.045 * cardEased
        cardShadowContainer.alpha = cardEased * (ready ? 0.92 : 0.64)
        cardShadowContainer.transform = CGAffineTransform(translationX: dockTx * 0.35, y: cardTy)
            .scaledBy(x: cardScale, y: cardScale)

        updateProgressBarGeometry(progress: clamped)

        if ready != isReadyHighlighted {
            isReadyHighlighted = ready
            if ready && animateReadyChange {
                playFingerThresholdRipple()
            }
            let applyHighlight = {
                self.dockBlurView.layer.borderWidth = ready ? 1.0 : 0.5
                self.dockBlurView.layer.borderColor = (ready ? self.activeBorderColor : self.smokedBorderColor).cgColor
                self.dockShadowContainer.layer.shadowColor = (ready
                    ? UIColor(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0, alpha: 1.0)
                    : UIColor.black).cgColor
                self.dockShadowContainer.layer.shadowOpacity = ready ? 0.52 : 0.45
                self.dockShadowContainer.layer.shadowRadius = ready ? 20 : 24
            }
            if animateReadyChange {
                UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
                    applyHighlight()
                }
            } else {
                applyHighlight()
            }
        }
    }

    private func updateProgressBarGeometry(progress: CGFloat) {
        let clamped = max(0.0, min(progress, 1.0))
        let totalWidth = dockBlurView.bounds.width
        let fillWidth = totalWidth * clamped
        let x: CGFloat = pulledFromLeft ? 0 : (totalWidth - fillWidth)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dockProgressBar.frame = CGRect(x: x, y: 0, width: fillWidth, height: 2.2)
        dockProgressGradient.frame = dockProgressBar.bounds
        dockProgressGradient.startPoint = pulledFromLeft ? CGPoint(x: 0, y: 0.5) : CGPoint(x: 1, y: 0.5)
        dockProgressGradient.endPoint = pulledFromLeft ? CGPoint(x: 1, y: 0.5) : CGPoint(x: 0, y: 0.5)
        dockProgressBar.alpha = clamped > 0.02 ? 1.0 : 0.0
        CATransaction.commit()
    }

    private func animateCancelAndHide() {
        isTrackingSession = false
        let biasSign: CGFloat = pulledFromLeft ? -1.0 : 1.0

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.24)
        scrimLayer.opacity = 0
        CATransaction.commit()

        UIView.animate(
            withDuration: 0.28,
            delay: 0,
            usingSpringWithDamping: 0.88,
            initialSpringVelocity: 0.35,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            self.dockShadowContainer.alpha = 0
            self.dockShadowContainer.transform = CGAffineTransform(translationX: biasSign * 22.0, y: 84.0)
                .scaledBy(x: 0.88, y: 0.88)
            self.cardShadowContainer.alpha = 0
            self.cardShadowContainer.transform = CGAffineTransform(translationX: biasSign * 10.0, y: 92.0)
                .scaledBy(x: 0.92, y: 0.92)
            self.fingerContainer.alpha = 0
            self.fingerContainer.transform = CGAffineTransform(scaleX: 0.65, y: 0.65)
            self.dockBlurView.layer.borderWidth = 0.5
            self.dockBlurView.layer.borderColor = self.smokedBorderColor.cgColor
            self.dockProgressBar.alpha = 0
        } completion: { _ in
            if !self.isTrackingSession {
                self.resetImmediately()
            }
        }
    }
}

final class LumaStreamMenuHostBridge: ObservableObject {
    @Published var hostDismissCount = 0
}

@objcMembers
final class LumaStreamMenuViewController: UIViewController {
    private weak var streamVC: StreamFrameViewController?
    private lazy var session: SettingsSession = SettingsSession(presentingController: self)
    private let gamepadRouter = LumaGamepadRouter()
    private let hostBridge = LumaStreamMenuHostBridge()
    private let openedFromCornerPull: Bool
    private var initialOnScreenControlsValue: Int = 0
    private var didFinishDismiss = false

    convenience init(streamFrameViewController: StreamFrameViewController) {
        self.init(streamFrameViewController: streamFrameViewController, openedFromCornerPull: false)
    }

    init(streamFrameViewController: StreamFrameViewController, openedFromCornerPull: Bool) {
        self.streamVC = streamFrameViewController
        self.openedFromCornerPull = openedFromCornerPull
        super.init(nibName: nil, bundle: nil)
        self.session.lumaMainFrameController = streamFrameViewController.mainFrameViewcontroller
        self.session.updateStreamingState(true, menuIsOpening: true)
        self.initialOnScreenControlsValue = self.session.itemRegistry.onScreenWidget.value
        modalPresentationStyle = .overFullScreen
        overrideUserInterfaceStyle = .dark
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let config = streamVC?.streamConfig
        let initialAppName = config?.appName?.isEmpty == false ? (config?.appName ?? "Streaming") : "Streaming"
        let initialWidth = Int(config?.width ?? 0)
        let initialHeight = Int(config?.height ?? 0)
        let initialFPS = Int(config?.frameRate ?? 0)
        let initialHDR = config?.enableHdr ?? false

        let rootView = LumaStreamMenuView(
            session: session,
            gamepadRouter: gamepadRouter,
            hostBridge: hostBridge,
            appName: initialAppName,
            streamWidth: initialWidth,
            streamHeight: initialHeight,
            streamFPS: initialFPS,
            isHDR: initialHDR,
            openedFromCornerPull: openedFromCornerPull,
            onResume: { [weak self] in
                self?.dismissMenu(applyChanges: true, postAction: nil)
            },
            onDisconnect: { [weak self] in
                self?.dismissMenu(applyChanges: false, resumeController: false) { stream in
                    stream.disconnectRemoteSession()
                }
            },
            onQuitApp: { [weak self] in
                self?.dismissMenu(applyChanges: false, resumeController: false) { stream in
                    stream.disconnectAndQuitApp()
                }
            },
            onOpenKeyboard: { [weak self] in
                self?.dismissMenu(applyChanges: true, resumeController: true) { stream in
                    stream.bringUpSoftKeyboard()
                }
            },
            onOpenProfiles: { [weak self] in
                self?.dismissMenu(applyChanges: true, resumeController: false) { stream in
                    stream.openWidgetProfileTable(withPickProfile: false)
                }
            },
            onEditLayout: { [weak self] in
                self?.dismissMenu(applyChanges: true, resumeController: false) { stream in
                    stream.openWidgetLayoutTool()
                }
            },
            onEnterPip: { [weak self] in
                self?.dismissMenu(applyChanges: true, resumeController: true) { stream in
                    stream.enterPip()
                }
            },
            onToggleControllerMouse: { [weak self] in
                let enabled = ControllerNavigator.toggleControllerMouseFromLuma()
                self?.dismissMenu(applyChanges: true, resumeController: true) { stream in
                    stream.updateTransientHUDText(
                        enabled ? "Controller Mouse Enabled" : "Controller Mouse Disabled",
                        position: .center,
                        duration: 1.5
                    )
                }
            },
            onSendKeyCombo: { combo in
                CommandManager.shared.sendAutoReleaseComboCommand(cmdStrings: combo, delay: 0.08)
            }
        )

        let host = UIHostingController(rootView: rootView)
        host.overrideUserInterfaceStyle = .dark
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        didFinishDismiss = false
        streamVC?.mainFrameViewcontroller?.settingsExpandedInStreamView = true
        streamVC?.setUserInteractionEnabledForStreamView(false)
        ControllerUtil.stopListeningPrimaryController(stopListenToRadialMenuButton: true)
        gamepadRouter.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        gamepadRouter.stop()
    }

    func dismissFromHost() {
        guard !didFinishDismiss else { return }
        if isViewLoaded {
            hostBridge.hostDismissCount += 1
        } else {
            dismissMenu(applyChanges: true, postAction: nil)
        }
    }

    private func dismissMenu(
        applyChanges: Bool,
        resumeController: Bool = true,
        postAction: ((StreamFrameViewController) -> Void)?
    ) {
        guard !didFinishDismiss else { return }
        didFinishDismiss = true
        gamepadRouter.stop()

        let oscToggled = session.itemRegistry.onScreenWidget.value != initialOnScreenControlsValue
        let oscEnabledNow = session.itemRegistry.onScreenWidget.value == OnScreenControlsLevel.custom.rawValue
        if applyChanges {
            session.persistSettings()
            session.applyClosingRuntimeEffects()
        }

        let stream = streamVC
        stream?.mainFrameViewcontroller?.settingsExpandedInStreamView = false
        stream?.setUserInteractionEnabledForStreamView(true)

        dismiss(animated: false) {
            if let stream {
                if applyChanges {
                    stream.reConfigStreamViewRealtimeAndReloadSettings(true, reloadOnscreenWidgets: oscToggled && oscEnabledNow)
                }
                if resumeController {
                    stream.reinitiatePrimaryControllerForLuma()
                }
                postAction?(stream)
            }
        }
    }
}
#endif
