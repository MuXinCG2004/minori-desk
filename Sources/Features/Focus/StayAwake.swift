import Foundation
import IOKit.pwr_mgt

final class StayAwake {
    private var assertion: IOPMAssertionID?

    var isEnabled: Bool { assertion != nil }

    func setEnabled(_ enabled: Bool) throws {
        guard enabled != isEnabled else { return }
        if let assertion {
            let result = IOPMAssertionRelease(assertion)
            guard result == kIOReturnSuccess else { throw AssertionError.release(result) }
            self.assertion = nil
        } else {
            var id: IOPMAssertionID = 0
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "花里实乃理 · 防止休眠" as CFString,
                &id
            )
            guard result == kIOReturnSuccess else { throw AssertionError.create(result) }
            assertion = id
        }
    }

    deinit {
        if let assertion { IOPMAssertionRelease(assertion) }
    }

    private enum AssertionError: LocalizedError {
        case create(IOReturn)
        case release(IOReturn)

        var errorDescription: String? {
            switch self {
            case .create(let code): "无法启用防止休眠（系统错误 \(code)）。"
            case .release(let code): "无法解除防止休眠（系统错误 \(code)）。"
            }
        }
    }
}
