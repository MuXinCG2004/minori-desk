import Foundation

/// Resting with a book alternates quiet reading and one complete, unhurried page turn.
final class BookTurn {
    private enum Pose: Int, CaseIterable {
        case read, gaze, blink
        case reach, pinch, curl, lift, upright, cross, land, release, returnHand

        var breathingDepth: Double {
            switch self {
            case .read, .gaze, .blink: return 3
            default: return 1.2
            }
        }
    }

    static let duration: TimeInterval = 15
    private static let turn = 7.00..<9.03
    private static let timeline: [(end: TimeInterval, pose: Pose)] = [
        (2.45, .read),
        (3.94, .gaze),
        (4.11, .blink),
        (6.66, .gaze),
        (turn.lowerBound, .read),
        (7.20, .reach),
        (7.39, .pinch),
        (7.60, .curl),
        (7.82, .lift),
        (8.02, .upright),
        (8.23, .cross),
        (8.47, .land),
        (8.74, .release),
        (turn.upperBound, .returnHand),
        (12.36, .read),
        (13.05, .gaze),
        (13.22, .blink),
        (duration, .read),
    ]

    private let poses: [QuietCels]

    init(frames: [ArtFrame]) {
        precondition(frames.count == Pose.allCases.count)
        poses = zip(Pose.allCases, frames).map { pose, frame in
            QuietCels(frame, depth: pose.breathingDepth)
        }
    }

    func frame(at time: TimeInterval) -> ArtFrame {
        let beat = Self.phase(at: time)
        let pose = Self.timeline.first(where: { beat < $0.end })?.pose ?? .read
        return poses[pose.rawValue].frame(at: beat, period: Self.duration / 4)
    }

    static func isTurning(at time: TimeInterval) -> Bool {
        turn.contains(phase(at: time))
    }

    private static func phase(at time: TimeInterval) -> TimeInterval {
        max(0, time).truncatingRemainder(dividingBy: duration)
    }
}
