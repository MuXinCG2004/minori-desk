import AppKit

@MainActor
final class ReferencePanel {
    private let imageView = DraggableReferenceImageView(frame: .zero)
    private lazy var window = makeWindow()
    private var imageSize: NSSize?

    func show(_ image: NSImage) {
        let firstImage = imageSize == nil
        let screen = (firstImage ? nil : window.screen) ?? screenUnderPointer
        if image.size != imageSize {
            let area = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1_000, height: 700)
            let center = firstImage ? area.center : window.frame.center
            let ratio = min(max(image.size.width / image.size.height, 0.35), 4)
            let minimumHeight = max(70, 132 / ratio)
            let maximumHeight = min(area.height * 0.62, area.width * 0.60 / ratio, 760 / ratio)
            let naturalHeight = max(image.size.height, image.size.width / ratio)
            let height = min(maximumHeight, max(minimumHeight, naturalHeight))
            window.contentAspectRatio = NSSize(width: ratio, height: 1)
            window.setContentSize(NSSize(width: height * ratio, height: height))
            positionWindow(centeredAt: center, in: area)
        }
        imageView.image = image
        imageSize = image.size
        restore()
    }

    @discardableResult
    func hide() -> Bool {
        guard imageSize != nil, window.isVisible else { return false }
        window.orderOut(nil)
        return true
    }

    func restore() {
        guard imageSize != nil else { return }
        if let screen = window.screen ?? screenUnderPointer {
            let area = screen.visibleFrame
            let frame = window.frame
            if !area.contains(frame) {
                let content = window.contentRect(forFrameRect: frame)
                let chromeHeight = frame.height - content.height
                let scale = min(1, area.width / frame.width, (area.height - chromeHeight) / content.height)
                if scale > 0 && scale < 1 {
                    window.setContentSize(NSSize(width: content.width * scale, height: content.height * scale))
                }
                positionWindow(centeredAt: frame.center, in: area)
            }
        }
        window.orderFrontRegardless()
    }

    private var screenUnderPointer: NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
    }

    private func positionWindow(centeredAt center: NSPoint, in area: NSRect) {
        let frame = window.frame
        let x = min(max(center.x - frame.width / 2, area.minX), max(area.minX, area.maxX - frame.width))
        let y = min(max(center.y - frame.height / 2, area.minY), max(area.minY, area.maxY - frame.height))
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func makeWindow() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
                            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = "参考图"
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentMinSize = NSSize(width: 132, height: 70)
        panel.animationBehavior = .none
        panel.standardWindowButton(.closeButton)?.setAccessibilityLabel("关闭参考图")
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.setAccessibilityLabel("参考图")
        panel.contentView = imageView
        return panel
    }
}

private final class DraggableReferenceImageView: NSImageView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private extension NSRect {
    var center: NSPoint { NSPoint(x: midX, y: midY) }
}
