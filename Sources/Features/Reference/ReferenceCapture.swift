import AppKit
import CoreGraphics

@MainActor
final class ReferenceCapture {
    private struct Selection {
        let directory: URL
        let process: Process
        var cancelled = false
    }

    private struct Exit {
        let status: Int32
        let signaled: Bool
    }

    private var selection: Selection?

    func requestPermission() -> Bool {
        CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
    }

    static func openPermissionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func selectRegion() async throws -> Data? {
        guard selection == nil, !Task.isCancelled else { return nil }
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: directory, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        defer {
            selection = nil
            try? files.removeItem(at: directory)
        }

        let file = directory.appending(path: "selection.png", directoryHint: .notDirectory)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-s", "-x", "-t", "png", file.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        selection = Selection(directory: directory, process: process)

        let exit: Exit? = try await withTaskCancellationHandler {
            guard !Task.isCancelled else { return nil }
            return try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = {
                    continuation.resume(returning: Exit(status: $0.terminationStatus,
                                                        signaled: $0.terminationReason == .uncaughtSignal))
                }
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: { [weak self] in
            Task { @MainActor in
                guard self?.selection?.directory == directory else { return }
                self?.cancel()
            }
        }

        guard let exit, selection?.cancelled == false, !Task.isCancelled else { return nil }
        do {
            return try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            if exit.status != 0, !CGPreflightScreenCaptureAccess() { throw CaptureError.permission }
            if exit.signaled { throw CaptureError.interrupted }
            return nil
        }
    }

    func cancel() {
        guard let selection else { return }
        self.selection?.cancelled = true
        if selection.process.isRunning { selection.process.terminate() }
        // App termination can finish before the capture task resumes.
        try? FileManager.default.removeItem(at: selection.directory)
    }

    private enum CaptureError: LocalizedError {
        case permission, interrupted

        var errorDescription: String? {
            switch self {
            case .permission: "请在系统设置中允许「花里实乃理」录制屏幕，然后重新截图。"
            case .interrupted: "截图已中断，请重新选择区域。"
            }
        }
    }
}
