import AppKit

@MainActor
final class BorrowedWindow {
    var onFeedback: ((PetFeedback) -> Void)?
    private(set) var isSelectingRegion = false

    private let selection = ReferenceCapture()
    private let panel = ReferencePanel()
    private let store = ReferenceStore.local
    private var operation: Task<Void, Never>?

    func capture(hiding pet: NSWindow, finished: @escaping () -> Void) {
        guard operation == nil else { return }
        guard selection.requestPermission() else {
            showMessage("请在系统设置中允许「花里实乃理」录制屏幕。若系统提示重启，请退出并重新打开桌宠。",
                        offerSettings: true)
            return
        }

        let petWasVisible = pet.isVisible
        isSelectingRegion = true
        if petWasVisible { pet.orderOut(nil) }
        let referenceWasVisible = panel.hide()
        operation = Task {
            var captured: CGImage?
            var failure: String?
            defer {
                operation = nil
                if !Task.isCancelled {
                    if let captured {
                        show(captured)
                        onFeedback?(.referenceCaptured)
                    } else if referenceWasVisible {
                        panel.restore()
                    }
                    finished()
                    if let failure { showMessage(failure) }
                }
            }
            do {
                let data: Data?
                do {
                    defer {
                        isSelectingRegion = false
                        if petWasVisible { pet.orderFrontRegardless() }
                    }
                    data = try await selection.selectRegion()
                }
                if let data, !Task.isCancelled {
                    captured = try await Task.detached(priority: .userInitiated) { [store] in
                        try store.save(data)
                    }.value
                }
            } catch {
                failure = (error as? LocalizedError)?.errorDescription
                    ?? "截图失败，请重试。"
            }
        }
    }

    func openLatest() {
        guard operation == nil else { return }
        operation = Task {
            defer { operation = nil }
            do {
                let image = try await Task.detached(priority: .userInitiated) { [store] in try store.load() }.value
                guard !Task.isCancelled else { return }
                if let image {
                    show(image)
                    onFeedback?(.referenceOpened)
                } else {
                    showMessage("还没有参考图。请先选择「截取区域」。")
                }
            } catch {
                if !Task.isCancelled {
                    showMessage((error as? LocalizedError)?.errorDescription
                        ?? "无法打开参考图，请重新截图。")
                }
            }
        }
    }

    func cancel() {
        operation?.cancel()
        selection.cancel()
    }

    private func show(_ image: CGImage) {
        let size = NSSize(width: image.width, height: image.height)
        panel.show(NSImage(cgImage: image, size: size))
    }

    private func showMessage(_ message: String, offerSettings: Bool = false) {
        let alert = NSAlert()
        alert.messageText = "参考图"
        alert.informativeText = message
        if offerSettings { alert.addButton(withTitle: "打开系统设置") }
        alert.addButton(withTitle: offerSettings ? "取消" : "关闭")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn && offerSettings {
            ReferenceCapture.openPermissionSettings()
        }
    }
}
