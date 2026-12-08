import AppKit
import NetworkWidgetCore

/// Custom native AppKit view embedded inside `NSStatusItem.button`.
///
/// Follows Apple's calm-menu-bar design ("Quiet When Healthy, Alert When Broken"):
/// - When online and stable, displays **only** clean monochrome speeds (no green circle dot,
///   avoiding any collision with macOS's green Camera / orange Microphone privacy indicators).
/// - When degraded (slow/unstable), offline, or without WAN access, displays a non-circular
///   SF Symbol warning/offline glyph tinted orange or red.
@MainActor
final class StatusBarView: NSView {
    static let stackedQuietWidth: CGFloat = 72.0
    static let stackedAlertWidth: CGFloat = 88.0
    static let inlineQuietWidth: CGFloat = 154.0
    static let inlineAlertWidth: CGFloat = 170.0
    static let statusAlertWidth: CGFloat = 80.0

    private let alertIconView = NSImageView()
    private let topLabel = NSTextField(labelWithString: "")
    private let bottomLabel = NSTextField(labelWithString: "")
    private let singleLineLabel = NSTextField(labelWithString: "")

    private var currentStatus: ConnectivityStatus = .checking
    private var currentQuality: ConnectionQualityAssessment = .good
    private var currentLayout: MenuBarLayout = .stacked

    private let iconSize: CGFloat = 12.0
    private let horizontalPadding: CGFloat = 6.0
    private let iconTextSpacing: CGFloat = 4.5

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
        updateAlertIcon()
    }

    /// Default fixed width for healthy online state per layout mode.
    static func fixedWidth(for layout: MenuBarLayout, hasAlertIcon: Bool = false) -> CGFloat {
        switch layout {
        case .stacked:
            return hasAlertIcon ? stackedAlertWidth : stackedQuietWidth
        case .inline:
            return hasAlertIcon ? inlineAlertWidth : inlineQuietWidth
        }
    }

    /// Updates the displayed connectivity state, quality, and transfer speeds,
    /// returning the fixed width for `NSStatusItem.length`.
    @discardableResult
    func update(
        connectivity: ConnectivitySnapshot,
        quality: ConnectionQualityAssessment,
        speed: SpeedSample,
        unit: SpeedUnit,
        layout: MenuBarLayout
    ) -> CGFloat {
        currentStatus = connectivity.status
        currentQuality = quality
        currentLayout = layout
        updateAlertIcon()

        let showSpeeds = connectivity.status == .online

        if !showSpeeds {
            topLabel.isHidden = true
            bottomLabel.isHidden = true
            singleLineLabel.isHidden = false
            singleLineLabel.stringValue = connectivity.status.shortLabel
            needsLayout = true
            return Self.statusAlertWidth
        }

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

        needsLayout = true
        return Self.fixedWidth(for: layout, hasAlertIcon: quality.isDegraded)
    }

    // MARK: - Setup & Layout

    private func setupSubviews() {
        wantsLayer = true

        alertIconView.imageScaling = .scaleProportionallyDown
        alertIconView.isHidden = true
        addSubview(alertIconView)

        let stackedFont = NSFont.monospacedDigitSystemFont(ofSize: 9.0, weight: .medium)
        let inlineFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)

        configureLabel(topLabel, font: stackedFont, alignment: .left)
        configureLabel(bottomLabel, font: stackedFont, alignment: .left)
        configureLabel(singleLineLabel, font: inlineFont, alignment: .left)

        addSubview(topLabel)
        addSubview(bottomLabel)
        addSubview(singleLineLabel)

        updateAlertIcon()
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
        let textX: CGFloat

        if alertIconView.isHidden {
            textX = horizontalPadding
        } else {
            let iconY = floor((height - iconSize) / 2.0)
            alertIconView.frame = NSRect(x: horizontalPadding, y: iconY, width: iconSize, height: iconSize)
            textX = horizontalPadding + iconSize + iconTextSpacing
        }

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

    private func updateAlertIcon() {
        let symbolName: String?
        let tintColor: NSColor

        switch currentStatus {
        case .online:
            if currentQuality.isDegraded {
                symbolName = "exclamationmark.triangle.fill"
                tintColor = .systemOrange
            } else {
                // Quiet when healthy: no icon or green dot at all.
                symbolName = nil
                tintColor = .labelColor
            }
        case .limited:
            symbolName = "exclamationmark.triangle.fill"
            tintColor = .systemOrange
        case .offline:
            symbolName = "wifi.slash"
            tintColor = .systemRed
        case .checking:
            symbolName = "ellipsis"
            tintColor = .secondaryLabelColor
        }

        guard let symbolName else {
            alertIconView.isHidden = true
            alertIconView.image = nil
            return
        }

        let config = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
        if let rawImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: currentStatus.displayTitle) {
            let configured = rawImage.withSymbolConfiguration(config) ?? rawImage
            configured.isTemplate = true
            alertIconView.image = configured
        }
        alertIconView.contentTintColor = tintColor
        alertIconView.isHidden = false
    }
}
