import AppKit

/// Meter ballistics for one channel: instant attack, smooth fall, and a peak-hold tick.
/// Values are normalized 0...1 on a dB scale (see `normalize`).
struct ChannelLevel {
    private(set) var level: Float = 0
    private(set) var hold: Float = 0
    private var holdAge: TimeInterval = 0

    static let floorDB: Float = -60
    static let fallPerSecond: Float = 1.2     // full scale in ~0.8 s
    static let holdTime: TimeInterval = 1.0

    /// Maps a linear peak (0...1) to 0...1 across `floorDB`...0 dBFS.
    static func normalize(_ linear: Float) -> Float {
        guard linear > 0 else { return 0 }
        let db = 20 * log10(linear)
        return min(max((db - floorDB) / -floorDB, 0), 1)
    }

    mutating func update(peak linear: Float, dt: TimeInterval) {
        let target = Self.normalize(linear)
        level = max(target, level - Self.fallPerSecond * Float(dt))
        if level >= hold {
            hold = level
            holdAge = 0
        } else {
            holdAge += dt
            if holdAge > Self.holdTime { hold = max(level, hold - Self.fallPerSecond * Float(dt)) }
        }
    }

    mutating func reset() { self = ChannelLevel() }
}

/// L/R bar meter shown as a menu item's view.
final class MeterView: NSView {
    var levels: (ChannelLevel, ChannelLevel) = (ChannelLevel(), ChannelLevel()) {
        didSet { needsDisplay = true }
    }

    private let leftInset: CGFloat = 20     // lines up with menu item titles
    private let rightInset: CGFloat = 14
    private let labelWidth: CGFloat = 14
    private let barHeight: CGFloat = 6
    private let barGap: CGFloat = 5

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 280, height: 30))
        autoresizingMask = [.width]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let total = 2 * barHeight + barGap
        let top = (bounds.height + total) / 2
        drawBar(label: "L", level: levels.0, y: top - barHeight)
        drawBar(label: "R", level: levels.1, y: top - total)
    }

    private func drawBar(label: String, level: ChannelLevel, y: CGFloat) {
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize - 1, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        let size = (label as NSString).size(withAttributes: attrs)
        (label as NSString).draw(at: NSPoint(x: leftInset, y: y + (barHeight - size.height) / 2),
                                 withAttributes: attrs)

        let track = NSRect(x: leftInset + labelWidth, y: y,
                           width: bounds.width - leftInset - labelWidth - rightInset, height: barHeight)
        let radius = barHeight / 2
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius).fill()

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius).addClip()

        // Fill, colored by zone: green below -12 dB, yellow to -3 dB, red above.
        let yellowAt = CGFloat(ChannelLevel.normalize(pow(10, -12 / 20)))
        let redAt = CGFloat(ChannelLevel.normalize(pow(10, -3 / 20)))
        let filled = CGFloat(level.level)
        let zones: [(from: CGFloat, to: CGFloat, color: NSColor)] = [
            (0, yellowAt, .systemGreen), (yellowAt, redAt, .systemYellow), (redAt, 1, .systemRed),
        ]
        for zone in zones where filled > zone.from {
            zone.color.setFill()
            NSRect(x: track.minX + track.width * zone.from, y: track.minY,
                   width: track.width * (min(filled, zone.to) - zone.from), height: track.height).fill()
        }

        // Peak-hold tick.
        if level.hold > 0.01 {
            let x = track.minX + track.width * CGFloat(level.hold)
            let hold = CGFloat(level.hold)
            (hold >= redAt ? NSColor.systemRed : hold >= yellowAt ? .systemYellow : .systemGreen).setFill()
            NSRect(x: min(x, track.maxX) - 2, y: track.minY, width: 2, height: track.height).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// Menu-bar icon with live bars: a filled circle with three bars cut out (L, louder of both, R),
/// matching the look of the "waveform.circle.fill" symbol used when the menu is closed.
enum LevelIcon {
    static func image(left: Float, right: Float) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let circle = rect.insetBy(dx: 1, dy: 1)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillEllipse(in: circle)

            ctx.setBlendMode(.destinationOut)
            let heights = [left, max(left, right), right].map { CGFloat($0) }
            let barWidth: CGFloat = 2
            let spacing: CGFloat = 2
            let maxHeight: CGFloat = 10
            let minHeight: CGFloat = 2
            let startX = rect.midX - (3 * barWidth + 2 * spacing) / 2
            for (i, level) in heights.enumerated() {
                let h = minHeight + (maxHeight - minHeight) * level
                let bar = CGRect(x: startX + CGFloat(i) * (barWidth + spacing),
                                 y: rect.midY - h / 2, width: barWidth, height: h)
                ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 1, cornerHeight: 1, transform: nil))
            }
            ctx.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "LoopbackMic level"
        return image
    }
}
