import Foundation

/// The same desk change can run in both directions when the Pomodoro phase changes.
final class DeskActivity {
    static let duration: TimeInterval = 3.87
    static let teaDuration: TimeInterval = 3.65
    private static let writingPeriod: TimeInterval = 1.02
    private static let diaryWritingDuration = writingPeriod * 8
    static let diaryDuration: TimeInterval = duration * 2 + diaryWritingDuration

    private static let deskStops: [TimeInterval] = [
        0.26, 0.61, 0.99, 1.35, 1.80, 2.20, 2.69, 3.14, 3.52, duration
    ]
    private static let teaStops: [TimeInterval] = [
        0.22, 0.41, 0.63, 0.82, 1.08, 2.22, 2.48, 2.70, 2.96, 3.23, teaDuration
    ]

    private let deskPoses: [ArtFrame]
    private let teaPoses: [ArtFrame]
    private let writing: QuietCels

    init(book: ArtFrame, work: [ArtFrame], tea: [ArtFrame]) {
        precondition(work.count == 9 && tea.count == 5)
        deskPoses = [book] + work
        teaPoses = [book] + tea + Array(tea.dropLast().reversed()) + [book]
        writing = QuietCels(work[8], depth: 2.1, penCenter: CGPoint(x: 204, y: 274))
    }

    func workStartFrame(at time: TimeInterval) -> ArtFrame {
        deskPoses.frame(at: time, before: Self.deskStops)
    }

    func breakStartFrame(at time: TimeInterval) -> ArtFrame {
        workStartFrame(at: Self.duration - max(0, time))
    }

    func studyFrame(at time: TimeInterval) -> ArtFrame {
        writing.frame(at: max(0, time), period: Self.writingPeriod)
    }

    func canLeaveStudy(at time: TimeInterval) -> Bool {
        writing.isAtRest(at: max(0, time), period: Self.writingPeriod)
    }

    func diaryFrame(at time: TimeInterval) -> ArtFrame {
        let progress = focusProgressDuringDiary(at: time)
        if progress < Self.duration { return workStartFrame(at: progress) }
        return studyFrame(at: progress - Self.duration)
    }

    func focusProgressDuringDiary(at time: TimeInterval) -> TimeInterval {
        let closingStart = Self.duration + Self.diaryWritingDuration
        if time <= closingStart { return max(0, time) }
        return max(0, Self.duration - (time - closingStart))
    }

    func teaFrame(at time: TimeInterval) -> ArtFrame {
        teaPoses.frame(at: time, before: Self.teaStops)
    }
}

private extension Array where Element == ArtFrame {
    func frame(at time: TimeInterval, before stops: [TimeInterval]) -> ArtFrame {
        let index = stops.firstIndex(where: { time < $0 }) ?? count - 1
        return self[index]
    }
}
