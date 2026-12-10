import Foundation

struct PomodoroSettings: Equatable {
    var focusMinutes: Int
    var restMinutes: Int
    var rounds: Int

    static let standard = Self(focusMinutes: 25, restMinutes: 5, rounds: 4)
    static let focusRange = 1...180
    static let restRange = 1...120
    static let roundRange = 1...24

    var isValid: Bool {
        Self.focusRange.contains(focusMinutes) && Self.restRange.contains(restMinutes)
            && Self.roundRange.contains(rounds)
    }
}

enum PomodoroPhase {
    case focus, rest, completed
}

struct FocusRecord: Codable, Equatable {
    let endedAt: Date
    let minutes: Int
}

struct Pomodoro {
    let settings: PomodoroSettings
    private(set) var phase = PomodoroPhase.focus
    private(set) var round = 1
    private var deadline: Date
    private var pausedRemaining: TimeInterval?
    private var completedFocus: [FocusRecord] = []

    var isPaused: Bool { pausedRemaining != nil }

    init(settings: PomodoroSettings, now: Date) {
        self.settings = settings.isValid ? settings : .standard
        deadline = now.addingTimeInterval(TimeInterval(self.settings.focusMinutes * 60))
    }

    func remaining(at now: Date) -> Int {
        guard phase != .completed else { return 0 }
        return Int(max(0, pausedRemaining ?? deadline.timeIntervalSince(now)).rounded(.up))
    }

    @discardableResult
    mutating func update(at now: Date) -> Bool {
        guard !isPaused else { return false }
        var changed = false
        while phase != .completed && now >= deadline {
            if phase == .focus {
                completedFocus.append(FocusRecord(endedAt: deadline, minutes: settings.focusMinutes))
            }
            advance(from: deadline)
            changed = true
        }
        return changed
    }

    mutating func togglePause(at now: Date) {
        if let pausedRemaining {
            deadline = now.addingTimeInterval(pausedRemaining)
            self.pausedRemaining = nil
        } else {
            update(at: now)
            guard phase != .completed else { return }
            pausedRemaining = deadline.timeIntervalSince(now)
        }
    }

    mutating func skip(at now: Date) {
        guard phase != .completed else { return }
        if update(at: now) { return }
        let wasPaused = isPaused
        advance(from: now)
        pausedRemaining = wasPaused && phase != .completed ? deadline.timeIntervalSince(now) : nil
    }

    mutating func takeCompletedFocus() -> [FocusRecord] {
        let records = completedFocus
        completedFocus.removeAll()
        return records
    }

    private mutating func advance(from start: Date) {
        switch phase {
        case .focus where round == settings.rounds:
            phase = .completed
        case .focus:
            phase = .rest
            deadline = start.addingTimeInterval(TimeInterval(settings.restMinutes * 60))
        case .rest:
            phase = .focus
            round += 1
            deadline = start.addingTimeInterval(TimeInterval(settings.focusMinutes * 60))
        case .completed:
            break
        }
    }
}
