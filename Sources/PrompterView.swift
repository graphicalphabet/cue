import AppKit
import QuartzCore

/// Draws the script, scrolled so that `contentOffset` sits on the eye line.
@MainActor
final class PrompterView: NSView {
    var onClick: (() -> Void)?
    var onScroll: ((CGFloat) -> Void)?
    var onFrame: (() -> Void)?
    private var displayLinkRef: CADisplayLink?

    var contentOffset: CGFloat = 0 { didSet { if contentOffset != oldValue { needsDisplay = true } } }
    var isNotch = true { didSet { needsDisplay = true } }
    var topInset: CGFloat = 0 { didSet { needsDisplay = true } }
    var notchWidth: CGFloat = 0 { didSet { needsDisplay = true } }
    var mirror = false { didSet { needsDisplay = true } }
    var eyeLineFraction: CGFloat = 0.3 { didSet { needsDisplay = true } }
    var title = "" { didSet { if title != oldValue { needsDisplay = true } } }
    var status = "" { didSet { if status != oldValue { needsDisplay = true } } }
    var progress: Double = 0 { didSet { if abs(progress - oldValue) > 0.0005 { needsDisplay = true } } }

    private(set) var layoutGeneration = 0
    private(set) var lineStarts: [Int] = []
    private var positions: [CGFloat] = []
    private var wordRanges: [NSRange] = []
    private var wordColors: [NSColor] = []
    private var spokenUpTo = 0
    private var fontSize: CGFloat = 28
    private var script = ParsedScript()

    private let storage: NSTextStorage
    private let layoutManager: NSLayoutManager
    private let container: NSTextContainer

    private let padding: CGFloat = 22
    private let statusHeight: CGFloat = 20

    private var dragStart: NSPoint?
    private var originAtDragStart: NSPoint = .zero
    private var dragged = false
    private var ready = false

    override init(frame frameRect: NSRect) {
        storage = NSTextStorage()
        layoutManager = NSLayoutManager()
        container = NSTextContainer(size: NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude))
        super.init(frame: frameRect)
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        ready = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var backgroundColor: NSColor {
        isNotch ? .black : NSColor(white: 0.07, alpha: 0.94)
    }

    private var textArea: NSRect {
        NSRect(x: bounds.minX + padding,
               y: bounds.minY + topInset + 8,
               width: max(10, bounds.width - padding * 2),
               height: max(10, bounds.height - topInset - 8 - statusHeight))
    }

    private var eyeY: CGFloat { textArea.minY + textArea.height * eyeLineFraction }

    // MARK: - Script

    func setScript(_ s: ParsedScript, fontSize size: CGFloat) {
        script = s
        fontSize = size
        rebuild()
    }

    func setFontSize(_ size: CGFloat) {
        guard size != fontSize else { return }
        fontSize = size
        rebuild()
    }

    static func cueColor(_ label: String) -> NSColor {
        let u = label.uppercased()
        if u.contains("PAUSE") || u.contains("BREATH") || u.contains("BEAT") { return .systemYellow }
        if u.contains("SLIDE") || u.contains("CLICK") || u.contains("NEXT") { return .systemTeal }
        return .systemOrange
    }

    private func rebuild() {
        let out = NSMutableAttributedString()
        var ranges: [NSRange] = []
        var colors: [NSColor] = []

        let para = NSMutableParagraphStyle()
        para.lineSpacing = fontSize * 0.22
        para.paragraphSpacing = fontSize * 0.7
        let headingPara = NSMutableParagraphStyle()
        headingPara.paragraphSpacing = fontSize * 0.3
        headingPara.paragraphSpacingBefore = fontSize * 0.3

        let regular = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        let heavy = NSFont.systemFont(ofSize: fontSize, weight: .heavy)
        let textColor = NSColor(white: 0.96, alpha: 1)
        let emphasisColor = NSColor(calibratedRed: 1.0, green: 0.84, blue: 0.38, alpha: 1)
        let base: [NSAttributedString.Key: Any] = [.font: regular, .foregroundColor: textColor, .paragraphStyle: para]

        for (bi, block) in script.blocks.enumerated() {
            if bi > 0 { out.append(NSAttributedString(string: "\n", attributes: base)) }
            switch block {
            case .heading(let text):
                out.append(NSAttributedString(string: text.uppercased(), attributes: [
                    .font: NSFont.systemFont(ofSize: max(10, fontSize * 0.5), weight: .bold),
                    .foregroundColor: NSColor(white: 1, alpha: 0.4),
                    .kern: 1.4,
                    .paragraphStyle: headingPara,
                ]))
            case .paragraph(let segments):
                for (si, segment) in segments.enumerated() {
                    if si > 0 { out.append(NSAttributedString(string: " ", attributes: base)) }
                    switch segment {
                    case .word(let wi):
                        let word = script.words[wi]
                        let color = word.emphasis ? emphasisColor : textColor
                        var attrs = base
                        attrs[.foregroundColor] = color
                        if word.emphasis { attrs[.font] = heavy }
                        let start = out.length
                        out.append(NSAttributedString(string: word.text, attributes: attrs))
                        ranges.append(NSRange(location: start, length: out.length - start))
                        colors.append(color)
                    case .text(let t):
                        out.append(NSAttributedString(string: t, attributes: base))
                    case .cue(let label):
                        out.append(NSAttributedString(string: "\u{00A0}" + label.uppercased() + "\u{00A0}", attributes: [
                            .font: NSFont.systemFont(ofSize: max(9, fontSize * 0.48), weight: .heavy),
                            .foregroundColor: NSColor.black,
                            .backgroundColor: PrompterView.cueColor(label),
                            .baselineOffset: fontSize * 0.14,
                            .paragraphStyle: para,
                        ]))
                    }
                }
            }
        }

        storage.setAttributedString(out)
        wordRanges = ranges
        wordColors = colors
        spokenUpTo = 0
        relayout()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged { relayout() }
    }

    private func relayout() {
        guard ready else { return }
        container.size = NSSize(width: textArea.width, height: CGFloat.greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: container)
        computePositions()
        layoutGeneration += 1
        needsDisplay = true
    }

    /// For each word, a y position that moves smoothly along its line,
    /// so scrolling glides instead of jumping line by line.
    private func computePositions() {
        var tops: [CGFloat] = []
        var heights: [CGFloat] = []
        tops.reserveCapacity(wordRanges.count)
        heights.reserveCapacity(wordRanges.count)
        for range in wordRanges {
            let glyph = layoutManager.glyphIndexForCharacter(at: range.location)
            let rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            tops.append(rect.minY)
            heights.append(rect.height)
        }

        var newPositions: [CGFloat] = []
        var newLineStarts: [Int] = []
        var i = 0
        while i < tops.count {
            var j = i
            while j + 1 < tops.count && tops[j + 1] == tops[i] { j += 1 }
            let n = j - i + 1
            newLineStarts.append(i)
            // Weight by word length, so long words take longer to pass the eye line.
            let weights = (i...j).map { CGFloat(wordRanges[$0].length + 1) }
            let total = weights.reduce(0, +)
            var done: CGFloat = 0
            for w in weights {
                newPositions.append(tops[i] + heights[i] * done / total)
                done += w
            }
            i = j + 1
        }
        if let lastTop = tops.last, let lastHeight = heights.last {
            newPositions.append(lastTop + lastHeight)
        }
        positions = newPositions
        lineStarts = newLineStarts
    }

    /// Average height of script per word, used to turn words per minute into a steady scroll.
    var pointsPerWord: CGFloat {
        guard positions.count > 1 else { return 0 }
        return (positions[positions.count - 1] - positions[0]) / CGFloat(positions.count - 1)
    }

    /// Content y for a fractional word index.
    func y(at index: Double) -> CGFloat {
        guard !positions.isEmpty else { return 0 }
        let i = min(max(0, index), Double(positions.count - 1))
        let i0 = Int(i.rounded(.down))
        if i0 >= positions.count - 1 { return positions[positions.count - 1] }
        let f = CGFloat(i - Double(i0))
        return positions[i0] + (positions[i0 + 1] - positions[i0]) * f
    }

    /// Fractional word index for a content y.
    func index(forY y: CGFloat) -> Double {
        guard positions.count > 1 else { return 0 }
        if y <= positions[0] { return 0 }
        if y >= positions[positions.count - 1] { return Double(positions.count - 1) }
        var lo = 0
        var hi = positions.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if positions[mid] <= y { lo = mid } else { hi = mid }
        }
        let span = positions[hi] - positions[lo]
        return Double(lo) + (span > 0 ? Double((y - positions[lo]) / span) : 0)
    }

    /// Dims words that have already been read.
    func setSpoken(_ count: Int) {
        let n = max(0, min(count, wordRanges.count))
        guard n != spokenUpTo else { return }
        storage.beginEditing()
        if n > spokenUpTo {
            for i in spokenUpTo..<n {
                storage.addAttribute(.foregroundColor, value: wordColors[i].withAlphaComponent(0.35), range: wordRanges[i])
            }
        } else {
            for i in n..<spokenUpTo {
                storage.addAttribute(.foregroundColor, value: wordColors[i], range: wordRanges[i])
            }
        }
        storage.endEditing()
        spokenUpTo = n
        needsDisplay = true
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds
        let bg = backgroundColor
        bg.setFill()

        if isNotch {
            // Square top edge that meets the notch, rounded bottom corners.
            NSBezierPath(roundedRect: r, xRadius: 18, yRadius: 18).fill()
            NSRect(x: r.minX, y: r.minY, width: r.width, height: 20).fill()
        } else {
            NSBezierPath(roundedRect: r, xRadius: 14, yRadius: 14).fill()
        }

        let area = textArea
        let eye = eyeY

        if wordRanges.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 14, weight: .medium),
                .foregroundColor: NSColor(white: 1, alpha: 0.6),
            ]
            let message = "No script yet. Choose one from the Cue menu." as NSString
            let size = message.size(withAttributes: attrs)
            message.draw(at: NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2), withAttributes: attrs)
        } else {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: area).addClip()
            if mirror {
                let t = NSAffineTransform()
                t.translateX(by: r.midX, yBy: 0)
                t.scaleX(by: -1, yBy: 1)
                t.translateX(by: -r.midX, yBy: 0)
                t.concat()
            }
            let scale = window?.backingScaleFactor ?? 2
            let origin = NSPoint(x: area.minX, y: ((eye - contentOffset) * scale).rounded() / scale)
            let visible = NSRect(x: 0,
                                 y: contentOffset - (eye - area.minY) - fontSize,
                                 width: container.size.width,
                                 height: area.height + fontSize * 2)
            let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: container)
            layoutManager.drawBackground(forGlyphRange: glyphs, at: origin)
            layoutManager.drawGlyphs(forGlyphRange: glyphs, at: origin)
            NSGraphicsContext.restoreGraphicsState()

            // Fade out text that has been read, and text far below.
            let clear = bg.withAlphaComponent(0)
            if let fade = NSGradient(starting: bg, ending: clear) {
                let topFade = NSRect(x: area.minX - padding, y: area.minY, width: area.width + padding * 2, height: min(max(1, eye - area.minY), fontSize * 0.9))
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(rect: topFade).addClip()
                fade.draw(from: NSPoint(x: 0, y: topFade.minY), to: NSPoint(x: 0, y: topFade.maxY), options: [])
                NSGraphicsContext.restoreGraphicsState()

                let bottomHeight = min(area.height * 0.25, fontSize * 1.5)
                let bottomFade = NSRect(x: area.minX - padding, y: area.maxY - bottomHeight, width: area.width + padding * 2, height: bottomHeight)
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(rect: bottomFade).addClip()
                fade.draw(from: NSPoint(x: 0, y: bottomFade.maxY), to: NSPoint(x: 0, y: bottomFade.minY), options: [])
                NSGraphicsContext.restoreGraphicsState()
            }

            // Eye-line markers on both edges.
            let m: CGFloat = 6
            let marker = NSBezierPath()
            marker.move(to: NSPoint(x: r.minX + 6, y: eye - m))
            marker.line(to: NSPoint(x: r.minX + 6 + m, y: eye))
            marker.line(to: NSPoint(x: r.minX + 6, y: eye + m))
            marker.close()
            marker.move(to: NSPoint(x: r.maxX - 6, y: eye - m))
            marker.line(to: NSPoint(x: r.maxX - 6 - m, y: eye))
            marker.line(to: NSPoint(x: r.maxX - 6, y: eye + m))
            marker.close()
            NSColor.systemGreen.withAlphaComponent(0.85).setFill()
            marker.fill()
        }

        // Status bar: progress line, script name, state.
        let barY = r.maxY - statusHeight
        let barWidth = r.width - padding * 2
        NSColor(white: 1, alpha: 0.12).setFill()
        NSRect(x: r.minX + padding, y: barY + 1, width: barWidth, height: 2).fill()
        NSColor.systemGreen.withAlphaComponent(0.8).setFill()
        NSRect(x: r.minX + padding, y: barY + 1, width: barWidth * CGFloat(min(max(progress, 0), 1)), height: 2).fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor(white: 1, alpha: 0.5),
        ]
        let statusString = status as NSString
        let statusSize = statusString.size(withAttributes: attrs)
        statusString.draw(at: NSPoint(x: r.maxX - padding - statusSize.width, y: barY + 5), withAttributes: attrs)
        let shortTitle = title.count > 32 ? String(title.prefix(31)) + "…" : title
        (shortTitle as NSString).draw(at: NSPoint(x: r.minX + padding, y: barY + 5), withAttributes: attrs)
    }

    // MARK: - Frames

    func startFrames() {
        guard displayLinkRef == nil else { return }
        let link = displayLink(target: self, selector: #selector(displayFrame(_:)))
        link.add(to: .main, forMode: .common)
        displayLinkRef = link
    }

    @objc private func displayFrame(_ link: CADisplayLink) {
        onFrame?()
    }

    // MARK: - Mouse

    override func scrollWheel(with event: NSEvent) {
        var dy = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas { dy *= fontSize }
        onScroll?(dy)
    }

    override func mouseDown(with event: NSEvent) {
        dragStart = NSEvent.mouseLocation
        originAtDragStart = window?.frame.origin ?? .zero
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !isNotch, let start = dragStart, let w = window else { return }
        let p = NSEvent.mouseLocation
        let dx = p.x - start.x
        let dy = p.y - start.y
        if abs(dx) + abs(dy) > 3 { dragged = true }
        if dragged { w.setFrameOrigin(NSPoint(x: originAtDragStart.x + dx, y: originAtDragStart.y + dy)) }
    }

    override func mouseUp(with event: NSEvent) {
        if dragStart != nil && !dragged { onClick?() }
        dragStart = nil
    }
}
