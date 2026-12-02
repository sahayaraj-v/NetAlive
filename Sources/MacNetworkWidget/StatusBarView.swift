import AppKit
import NetworkWidgetCore

/// Custom native AppKit view embedded inside `NSStatusItem.button`.
///
/// Uses fixed widths per layout mode and left-aligned monospaced labels next to the
/// connectivity dot so the menu bar item never jitters or shifts when throughput changes.
@MainActor
final class StatusBarView: NSView {
    static let stackedWidth: CGFloat = 84.0
    static let inlineWidth: CGFloat = 168.0

    private let dotView = NSView()
    private let topLabel = NSTextField(labelWithString: "")
    private let bottomLabel = NSTextField(labelWithString: "")
    private let singleLineLabel = NSTextField(labelWithString: "")

    private var currentStatus: ConnectivityStatus = .checking
    private var currentLayout: MenuBarLayout = .stacked

    private let dotDiameter: CGFloat = 7.0
    private let horizontalPadding: CGFloat = 6.0
    private let dotTextSpacing: CGFloat = 5.0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupSubviews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Pass all mouse events through to NSStatusBarButton so click/highlight behavior stays native.
        nil
    }

    override var isFlipped: Bool {
        true
    }

    override func layout() {
        super.layout()
        layoutSubviews()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateDotColor()
    }

    /// Returns a constant width for the given layout mode so fluctuating speed digits
    /// never cause the menu bar item (or adjacent icons) to shift horizontally.
    static func fixedWidth(for layout: MenuBarLayout) -> CGFloat {
        switch layout {
        case .stacked:
            return stackedWidth
        case .inline:
            return inlineWidth
        }
    }

    /// Updates the displayed connectivity state and transfer speeds, returning the fixed width
    /// for `NSStatusItem.length`.
    @discardableResult
    func update(
        connectivity: ConnectivitySnapshot,
        speed: SpeedSample,
        unit: SpeedUnit,
        layout: MenuBarLayout
    ) -> CGFloat {
        currentStatus = connectivity.status
        currentLayout = layout
        updateDotColor()

        let showSpeeds = connectivity.status == .online

        if !showSpeeds {
            topLabel.isHidden = true
            bottomLabel.isHidden = true
            singleLineLabel.isHidden = false
            singleLineLabel.stringValue = connectivity.status.shortLabel
        } else {
            let down = SpeedFormatter.formatSpeed(
                bytesPerSecond: speed.downloadBytesPerSecond,
                unit: unit,
                compact: true
            )
            let up = SpeedFormatter.formatSpeed(
                bytesPerSecond: speed.uploadBytesPerSecond,
                unit: unit,
                compact: true
            )

            switch layout {
            case .stacked:
                topLabel.isHidden = false
                bottomLabel.isHidden = false
                singleLineLabel.isHidden = true
                topLabel.stringValue = "↑ \(up)"
                bottomLabel.stringValue = "↓ \(down)"
            case .inline:
                topLabel.isHidden = true
                bottomLabel.isHidden = true
                singleLineLabel.isHidden = false
                singleLineLabel.stringValue = "↓ \(down)  ↑ \(up)"
            }
        }

        needsLayout = true
        return Self.fixedWidth(for: layout)
    }

    // MARK: - Setup & Layout

    private func setupSubviews() {
        wantsLayer = true

        dotView.wantsLayer = true
        dotView.layer?.cornerRadius = dotDiameter / 2.0
        addSubview(dotView)

        let stackedFont = NSFont.monospacedDigitSystemFont(ofSize: 9.0, weight: .medium)
        let inlineFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)

        configureLabel(topLabel, font: stackedFont, alignment: .left)
        configureLabel(bottomLabel, font: stackedFont, alignment: .left)
        configureLabel(singleLineLabel, font: inlineFont, alignment: .left)

        addSubview(topLabel)
        addSubview(bottomLabel)
        addSubview(singleLineLabel)

        updateDotColor()
    }

    private func configureLabel(_ label: NSTextField, font: NSFont, alignment: NSTextAlignment) {
        label.font = font
        label.textColor = .labelColor
        label.alignment = alignment
        label.lineBreakMode = .byClipping
        label.maximumNumberOfLines = 1
        label.isEditable = false
        label.isSelectable = false
        label.isBezeled = false
        label.drawsBackground = false
    }

    private func layoutSubviews() {
        let height = bounds.height
        let dotY = floor((height - dotDiameter) / 2.0)
        dotView.frame = NSRect(x: horizontalPadding, y: dotY, width: dotDiameter, height: dotDiameter)

        let textX = horizontalPadding + dotDiameter + dotTextSpacing
        let textWidth = max(0, bounds.width - textX - horizontalPadding)

        if !singleLineLabel.isHidden {
            let lineHeight: CGFloat = 15.0
            let y = floor((height - lineHeight) / 2.0)
            singleLineLabel.frame = NSRect(x: textX, y: y, width: textWidth, height: lineHeight)
        } else {
            let lineHeight: CGFloat = 10.5
            let totalTextHeight = lineHeight * 2.0 - 1.0
            let startY = floor((height - totalTextHeight) / 2.0)
            topLabel.frame = NSRect(x: textX, y: startY, width: textWidth, height: lineHeight)
            bottomLabel.frame = NSRect(x: textX, y: startY + lineHeight - 1.0, width: textWidth, height: lineHeight)
        }
    }

    private func updateDotColor() {
        let color: NSColor
        switch currentStatus {
        case .online:
            color = .systemGreen
        case .checking:
            color = .systemGray
        case .limited:
            color = .systemOrange
        case .offline:
            color = .systemRed
        }

        effectiveAppearance.performAsCurrentDrawingAppearance {
            dotView.layer?.backgroundColor = color.cgColor
        }
    }
}
