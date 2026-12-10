import AppKit

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class PetView: NSView {
    private final class ToolsButton: NSButton {
        static let designFrame = CGRect(x: 110, y: 117, width: 29, height: 11)
        private(set) var isTrackingPress = false

        override var isFlipped: Bool { true }
        override var isOpaque: Bool { false }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(bounds, cursor: .pointingHand)
        }

        override func mouseDown(with event: NSEvent) {
            isTrackingPress = true
            defer { isTrackingPress = false }
            super.mouseDown(with: event)
        }

        override func rightMouseDown(with event: NSEvent) {
            nextResponder?.rightMouseDown(with: event)
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            context.saveGState()
            defer { context.restoreGState() }
            context.scaleBy(x: bounds.width / Self.designFrame.width,
                            y: bounds.height / Self.designFrame.height)
            context.setShouldAntialias(false)
            let p = PixelPainter(ctx: context)
            p.poly(0x422820, [6,1, 23,1, 23,2, 25,2, 25,9, 23,9, 23,10, 6,10,
                              6,9, 4,9, 4,2, 6,2])
            p.rect(isHighlighted ? 0x985b43 : 0x714235, 5, 3, 19, 5)
            p.rect(0xd3a273, 6, 2, 17, 1)
            p.rect(0xae7954, 6, 8, 17, 1)
            for x in [9, 14, 19] {
                p.rect(0xffe7bd, x, 5, 2, 2)
            }
        }
    }

    private struct PointerSample: Equatable {
        let position: CGPoint
        let windowFrame: CGRect
        let viewBounds: CGRect
        let sprite: ObjectIdentifier?
    }

    let art: PetArt
    var onTap: ((PetPart) -> Void)?
    var onMove: (() -> Void)?
    var onMenu: (() -> NSMenu)?
    var onTools: (() -> Void)? {
        didSet {
            toolsButton.isHidden = onTools == nil
            lastPointerSample = nil
            updatePointer()
        }
    }
    var sprite: ArtFrame?
    var line: String?
    var bubbleOpacity: CGFloat = 1
    var waveTime: TimeInterval?
    private(set) var feedback: (kind: PetFeedback, startedAt: TimeInterval)?
    private var mouseDownPoint: NSPoint?
    private var windowOrigin: NSPoint?
    private var dragging = false
    private var menuOpen = false
    private var hovered: PetPart?
    private var lastPointerSample: PointerSample?
    private let toolsButton = ToolsButton(frame: .zero)

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    init(art: PetArt) {
        self.art = art
        super.init(frame: CGRect(origin: .zero, size: PetArt.designSize))
        autoresizingMask = [.width, .height]
        setAccessibilityRole(.group)
        setAccessibilityLabel("花里实乃理桌宠")
        toolsButton.title = ""
        toolsButton.isBordered = false
        toolsButton.isHidden = true
        toolsButton.toolTip = "打开功能面板"
        toolsButton.setAccessibilityLabel("功能面板")
        toolsButton.target = self
        toolsButton.action = #selector(openTools)
        addSubview(toolsButton)
        positionToolsButton()
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var zoom: CGFloat { bounds.width / CGFloat(PetArt.width) }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        positionToolsButton()
    }

    private func positionToolsButton() {
        toolsButton.frame = ToolsButton.designFrame.applying(.init(scaleX: zoom, y: zoom))
    }

    @objc private func openTools() { onTools?() }

    private func designPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x / zoom, y: point.y / zoom)
    }

    private func part(at point: CGPoint) -> PetPart? {
        sprite.flatMap { art.part(at: designPoint(point), frame: $0) }
    }

    func updatePointer() {
        guard let window, window.isVisible else { return }
        if mouseDownPoint != nil || menuOpen || toolsButton.isTrackingPress {
            window.ignoresMouseEvents = false
            lastPointerSample = nil
            return
        }
        let screen = NSEvent.mouseLocation
        let sample = PointerSample(position: screen, windowFrame: window.frame, viewBounds: bounds,
                                   sprite: sprite.map { ObjectIdentifier($0.image) })
        guard sample != lastPointerSample else { return }
        lastPointerSample = sample
        let local = convert(window.convertPoint(fromScreen: screen), from: nil)
        let isOverTools = !toolsButton.isHidden && toolsButton.frame.contains(local)
        let target = isOverTools ? nil : part(at: local)
        let shouldIgnore = target == nil && !isOverTools
        if window.ignoresMouseEvents != shouldIgnore {
            window.ignoresMouseEvents = shouldIgnore
        }
        if target != hovered {
            hovered = target
            window.invalidateCursorRects(for: self)
        }
    }

    func playFeedback(_ kind: PetFeedback, at time: TimeInterval) {
        feedback = (kind, time)
        needsDisplay = true
    }

    func updateFeedback(at time: TimeInterval) {
        guard let feedback else { return }
        if time - feedback.startedAt >= feedback.kind.duration {
            self.feedback = nil
        }
        needsDisplay = true
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if let hovered, hovered != .scenery { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, let sprite else { return }
        context.setBlendMode(.clear)
        context.fill(dirtyRect)
        context.setBlendMode(.normal)
        context.saveGState()
        context.scaleBy(x: zoom, y: zoom)
        let time = ProcessInfo.processInfo.systemUptime
        let effect = feedback.map { (kind: $0.kind, elapsed: time - $0.startedAt) }
        Self.draw(sprite, line: line, opacity: bubbleOpacity, waveTime: waveTime, feedback: effect, in: context)
        context.restoreGState()
    }

    static func draw(
        _ sprite: ArtFrame, line: String?, opacity: CGFloat = 1,
        waveTime: TimeInterval? = nil, feedback: (kind: PetFeedback, elapsed: TimeInterval)? = nil,
        in ctx: CGContext
    ) {
        let p = PixelPainter(ctx: ctx)
        p.draw(sprite.image, in: PetArt.drawingBounds)
        if let waveTime { drawSparkles(p, at: waveTime) }
        if let feedback { feedback.kind.draw(on: p, elapsed: feedback.elapsed) }
        if let line, opacity > 0 { drawBubble(line, opacity: opacity, in: ctx) }
    }

    private static func drawSparkles(_ p: PixelPainter, at time: TimeInterval) {
        let sparks: [(x: Int, y: Int, lift: Double, start: Double, life: Double, size: Double)] = [
            (47, 71, 10, 0.23, 0.49, 3), (40, 81, 9, 0.36, 0.61, 4),
            (53, 66, 9, 0.42, 0.54, 2), (46, 86, 13, 0.54, 0.64, 2),
            (35, 70, 10, 0.63, 0.53, 3), (52, 73, 8, 0.72, 0.49, 3),
            (40, 82, 12, 0.88, 0.63, 4), (32, 84, 9, 1.03, 0.49, 2),
            (48, 76, 12, 1.12, 0.47, 3), (37, 90, 14, 1.27, 0.41, 2)
        ]
        for spark in sparks {
            let progress = (time - spark.start) / spark.life
            guard progress > 0, progress < 1 else { continue }
            let glow = sin(progress * .pi)
            let y = spark.y - Int(progress * spark.lift)
            p.sparkle(spark.x, y, radius: max(1, Int((spark.size * glow).rounded())), alpha: glow)
        }
    }

    private static func drawBubble(_ line: String, opacity: CGFloat, in ctx: CGContext) {
        let p = PixelPainter(ctx: ctx)
        let border: UInt32 = 0x875b56
        ctx.saveGState()
        ctx.setAlpha(opacity)
        ctx.translateBy(x: 0, y: -2)
        p.poly(border, [12,4, 129,4, 129,6, 132,6, 132,8, 134,8, 134,27, 132,27,
                        132,29, 129,29, 129,31, 91,31, 83,37, 80,37, 80,31, 12,31,
                        12,29, 9,29, 9,27, 7,27, 7,8, 9,8, 9,6, 12,6])
        p.poly(0xffedce, [12,5, 129,5, 129,7, 132,7, 132,9, 133,9, 133,26, 131,26,
                           131,28, 128,28, 128,30, 90,30, 82,35, 82,30, 12,30,
                           12,28, 10,28, 10,26, 8,26, 8,9, 10,9, 10,7, 12,7])
        p.rect(0xfff6df, 13, 7, 115, 1)
        p.rect(0xf1cba5, 13, 28, 115, 1)
        p.flower(17, 17, petals: 0xf2a48f, center: 0xffe9a7)
        ctx.setShouldAntialias(true)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.alignment = .left
        func styled(_ size: CGFloat) -> NSAttributedString {
            NSAttributedString(string: line, attributes: [
            .font: NSFont(name: "PingFangSC-Medium", size: size) ?? NSFont.systemFont(ofSize: size, weight: .medium),
            .foregroundColor: NSColor(cgColor: PixelPainter.color(0x603f45))!,
            .paragraphStyle: paragraph
            ])
        }
        let width: CGFloat = 101
        let measurement = CGSize(width: width, height: .greatestFiniteMagnitude)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        var text = styled(6.6)
        var height = text.boundingRect(with: measurement, options: options).height.rounded(.up)
        if height > 22 {
            text = styled(5.7)
            height = text.boundingRect(with: measurement, options: options).height.rounded(.up)
        }
        text.draw(with: CGRect(x: 25, y: (35 - height) / 2, width: width, height: max(height, 22)),
                  options: [.usesLineFragmentOrigin, .usesFontLeading])
        ctx.restoreGState()
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = NSEvent.mouseLocation
        windowOrigin = window?.frame.origin
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint, let origin = windowOrigin else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - start.x
        let dy = current.y - start.y
        if !dragging && hypot(dx, dy) < 4 { return }
        dragging = true
        window?.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            mouseDownPoint = nil
            windowOrigin = nil
            dragging = false
            updatePointer()
        }
        if dragging {
            onMove?()
        } else if let target = part(at: convert(event.locationInWindow, from: nil)) {
            onTap?(target)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = onMenu?() else { return }
        menuOpen = true
        NSMenu.popUpContextMenu(menu, with: event, for: self)
        menuOpen = false
        updatePointer()
    }
}
