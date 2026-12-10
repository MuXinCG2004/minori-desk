// Adapted from Mac Widget Library's shared todo model. Keep the persisted fields and task operations compatible.
import Foundation

enum Priority: String, CaseIterable, Codable, Hashable {
    case none, low, medium, high

    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

enum RepeatMode: String, CaseIterable, Codable, Hashable {
    case none, daily, weekly, monthly

    func nextDeadline(after deadline: Date, now: Date, anchor: Int?, calendar: Calendar) -> Date? {
        guard self != .none else { return nil }
        let base = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: deadline)
        let component: Calendar.Component = self == .monthly ? .month : .day
        let interval = self == .weekly ? 7 : 1
        let baseStart = self == .monthly
            ? calendar.dateInterval(of: .month, for: deadline)?.start ?? deadline
            : calendar.startOfDay(for: deadline)
        let nowStart = self == .monthly
            ? calendar.dateInterval(of: .month, for: now)?.start ?? now
            : calendar.startOfDay(for: now)
        let elapsed = calendar.dateComponents([component], from: baseStart, to: nowStart).value(for: component) ?? 0
        var step = max(1, elapsed / interval)
        while let target = calendar.date(byAdding: component, value: step * interval, to: baseStart) {
            var dateParts = calendar.dateComponents([.year, .month, .day], from: target)
            if self == .monthly, let days = calendar.range(of: .day, in: .month, for: target) {
                dateParts.day = min(max(anchor ?? base.day ?? 1, 1), days.count)
            }
            dateParts.hour = base.hour
            dateParts.minute = base.minute
            dateParts.second = base.second
            guard let candidate = calendar.date(from: dateParts) else { return nil }
            if candidate > now, candidate > deadline { return candidate }
            step += 1
        }
        return nil
    }
}

struct WidgetCompletion: Codable, Equatable {
    let id: String
    let expiresAt: Date

    var members: [String]?

    init(now: Date) {
        id = UUID().uuidString
        expiresAt = now.addingTimeInterval(5 * 60)
    }
}

struct Todo: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var title = ""
    var notes = ""
    var done = false
    var deadline: Date?
    var repeatMode: RepeatMode = .none
    var priority: Priority = .none
    var tags: [String] = []
    var createdAt = Date()
    var archivedAt: Date?
    var deletedAt: Date?
    var children: [Todo] = []
    var repeatAnchorDay: Int?
    var nextOccurrenceID: String?
    var widgetCompletion: WidgetCompletion?
    var completionRetentionStartedAt: Date?
    var completionOperationID: String?

    private enum CodingKeys: String, CodingKey {
        case id, title, notes, done, deadline, priority, tags, createdAt, archivedAt, deletedAt, children
        case repeatMode = "repeat"
        case repeatAnchorDay, nextOccurrenceID, widgetCompletion, completionRetentionStartedAt, completionOperationID
    }

    init(title: String, now: Date = .now) {
        self.title = title
        self.createdAt = now
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(String.self, forKey: .id) ?? ""
        title = try values.decodeIfPresent(String.self, forKey: .title) ?? "未命名待办"
        notes = try values.decodeIfPresent(String.self, forKey: .notes) ?? ""
        done = try values.decodeIfPresent(Bool.self, forKey: .done) ?? false
        deadline = try values.decodeIfPresent(Date.self, forKey: .deadline)
        repeatMode = try values.decodeIfPresent(String.self, forKey: .repeatMode).flatMap(RepeatMode.init) ?? .none
        priority = try values.decodeIfPresent(String.self, forKey: .priority).flatMap(Priority.init) ?? .none
        tags = try values.decodeIfPresent([String].self, forKey: .tags) ?? []
        createdAt = try values.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
        archivedAt = try values.decodeIfPresent(Date.self, forKey: .archivedAt)
        deletedAt = try values.decodeIfPresent(Date.self, forKey: .deletedAt)
        children = try values.decodeIfPresent([Todo].self, forKey: .children) ?? []
        repeatAnchorDay = try values.decodeIfPresent(Int.self, forKey: .repeatAnchorDay)
        nextOccurrenceID = try values.decodeIfPresent(String.self, forKey: .nextOccurrenceID)
        widgetCompletion = try values.decodeIfPresent(WidgetCompletion.self, forKey: .widgetCompletion)
        completionRetentionStartedAt = try values.decodeIfPresent(Date.self, forKey: .completionRetentionStartedAt)
        completionOperationID = try values.decodeIfPresent(String.self, forKey: .completionOperationID)
    }

    var available: Bool { archivedAt == nil && deletedAt == nil }

    var hasOpenChildren: Bool {
        children.contains { $0.available && (!$0.done || $0.hasOpenChildren) }
    }

    mutating func reopen() {
        done = false
        widgetCompletion = nil
        completionOperationID = nil
        completionRetentionStartedAt = nil
    }

    func repeated(with deadline: Date?, now: Date, anchor: Int?, calendar: Calendar,
                  shiftingBy inheritedDays: Int? = nil) -> Todo {
        var copy = self
        copy.id = UUID().uuidString
        copy.reopen()
        copy.createdAt = now
        copy.deadline = deadline
        copy.archivedAt = nil
        copy.deletedAt = nil
        copy.repeatAnchorDay = anchor
        copy.nextOccurrenceID = nil
        let active = children.filter(\.available)
        let activeIDs = Set(active.map(\.id))
        let days = inheritedDays ?? self.deadline.flatMap { previous in
            deadline.flatMap {
                calendar.dateComponents([.day], from: calendar.startOfDay(for: previous),
                                        to: calendar.startOfDay(for: $0)).day
            }
        }
        copy.children = active.filter { child in
            child.nextOccurrenceID.map { !activeIDs.contains($0) } ?? true
        }.map { child in
            let shifted = child.deadline.flatMap { original in
                days.flatMap { calendar.date(byAdding: .day, value: $0, to: original) }
            }
            return child.repeated(with: shifted ?? child.deadline, now: now,
                                  anchor: child.repeatAnchorDay, calendar: calendar, shiftingBy: days)
        }
        return copy
    }
}

struct TodoRow: Identifiable {
    let task: Todo
    let depth: Int
    let parentTitle: String?
    var id: String { task.id }
}

enum TodoList {
    static func task(_ id: String, in tasks: [Todo]) -> Todo? {
        for task in tasks {
            if task.id == id { return task }
            if let match = Self.task(id, in: task.children) { return match }
        }
        return nil
    }

    static func availableTask(_ id: String, in tasks: [Todo]) -> Todo? {
        for task in tasks where task.available {
            if task.id == id { return task }
            if let match = availableTask(id, in: task.children) { return match }
        }
        return nil
    }

    static func checklist(_ parent: Todo) -> [TodoRow] {
        var result = [TodoRow(task: parent, depth: 0, parentTitle: nil)]
        func append(_ parent: Todo, depth: Int) {
            for child in parent.children where child.available {
                result.append(.init(task: child, depth: depth, parentTitle: parent.title))
                append(child, depth: depth + 1)
            }
        }
        append(parent, depth: 1)
        return result
    }

    private static func rows(_ tasks: [Todo], done: Bool) -> [TodoRow] {
        var rows: [TodoRow] = []
        func append(_ items: [Todo], depth: Int, parent: String?) {
            for task in items where task.available {
                if task.done == done {
                    rows.append(.init(task: task, depth: depth, parentTitle: parent))
                }
                append(task.children, depth: depth + 1, parent: task.title)
            }
        }
        append(tasks, depth: 0, parent: nil)
        return rows
    }

    static func overview(_ tasks: [Todo], now: Date = .now, calendar: Calendar = .current) -> [TodoRow] {
        func rank(_ task: Todo) -> Int {
            guard let deadline = task.deadline else { return 3 }
            if deadline < now { return 0 }
            return calendar.isDate(deadline, inSameDayAs: now) ? 1 : 2
        }
        return rows(tasks, done: false).sorted {
            let a = $0.task
            let b = $1.task
            if rank(a) != rank(b) { return rank(a) < rank(b) }
            if a.priority != b.priority { return a.priority.rank > b.priority.rank }
            if a.deadline != b.deadline { return (a.deadline ?? .distantFuture) < (b.deadline ?? .distantFuture) }
            return a.createdAt == b.createdAt ? a.id < b.id : a.createdAt < b.createdAt
        }
    }

    @discardableResult
    static func update(_ id: String, in tasks: inout [Todo], _ edit: (inout Todo) -> Void) -> Bool {
        for index in tasks.indices {
            if tasks[index].id == id {
                edit(&tasks[index])
                return true
            }
            if update(id, in: &tasks[index].children, edit) { return true }
        }
        return false
    }

    static func complete(_ id: String, in tasks: inout [Todo], now: Date = .now,
                         calendar: Calendar = .current, includeOpenChildren: Bool = false,
                         widgetCompletion: WidgetCompletion? = nil) throws {
        guard let target = availableTask(id, in: tasks), !target.done else { return }
        guard !target.hasOpenChildren || includeOpenChildren else { throw TodoError.openChildren }
        var action = widgetCompletion
        var changed: [String] = []

        func nextOccurrence(for task: inout Todo) -> Todo? {
            guard task.nextOccurrenceID == nil, let deadline = task.deadline else { return nil }
            let anchor = task.repeatAnchorDay ?? calendar.component(.day, from: deadline)
            guard let upcoming = task.repeatMode.nextDeadline(
                after: deadline, now: now, anchor: anchor, calendar: calendar
            ) else { return nil }
            let occurrence = task.repeated(with: upcoming, now: now, anchor: anchor, calendar: calendar)
            task.nextOccurrenceID = occurrence.id
            return occurrence
        }

        func markDone(_ task: inout Todo, coveredByRepeatingParent: Bool) -> Todo? {
            guard task.available else { return nil }
            let wasOpen = !task.done
            if wasOpen {
                changed.append(task.id)
                task.done = true
                task.completionRetentionStartedAt = now
                task.completionOperationID = action?.id
                task.widgetCompletion = nil
            }

            // A repeating checklist supplies the next copy of every child in that checklist.
            let coversChildren = coveredByRepeatingParent || (task.repeatMode != .none && task.deadline != nil)
            if includeOpenChildren {
                let futureIDs = Set(task.children.filter { $0.available && !$0.done }.compactMap(\.nextOccurrenceID))
                for index in task.children.indices.reversed() where !futureIDs.contains(task.children[index].id) {
                    if let next = markDone(&task.children[index], coveredByRepeatingParent: coversChildren) {
                        task.children.insert(next, at: index + 1)
                    }
                }
            }
            return wasOpen && !coveredByRepeatingParent ? nextOccurrence(for: &task) : nil
        }

        var next: Todo?
        update(id, in: &tasks) { task in
            next = markDone(&task, coveredByRepeatingParent: false)
            action?.members = changed
            task.widgetCompletion = action
        }
        if let next { insert(next, after: id, in: &tasks) }
    }

    static func undoWidgetCompletion(_ completionID: String, taskID: String,
                                     in tasks: inout [Todo], at now: Date = .now) {
        guard let task = availableTask(taskID, in: tasks), task.done,
              let action = task.widgetCompletion, action.id == completionID, now < action.expiresAt else { return }
        // An independently reopened or recompleted member no longer belongs to this operation.
        let members = Set(action.members ?? [taskID])
        func reopen(_ items: inout [Todo]) {
            for index in items.indices where items[index].available {
                let item = items[index]
                if members.contains(item.id), item.done,
                   item.completionOperationID == completionID || (action.members == nil && item.id == taskID) {
                    items[index].reopen()
                }
                reopen(&items[index].children)
            }
        }
        reopen(&tasks)
    }

    static func recentWidgetCompletion(in tasks: [Todo], at date: Date) -> (task: Todo, action: WidgetCompletion)? {
        rows(tasks, done: true).compactMap { row -> (task: Todo, action: WidgetCompletion)? in
            guard let action = row.task.widgetCompletion, action.expiresAt > date else { return nil }
            return (row.task, action)
        }.max { ($0.action.expiresAt, $0.action.id) < ($1.action.expiresAt, $1.action.id) }
    }

    @discardableResult
    static func archiveCompleted(in tasks: inout [Todo], by cutoff: Date, now: Date) -> Int {
        var candidates = Set<String>()
        func qualifies(_ task: inout Todo) -> Bool {
            guard task.available else { return true }
            if task.done, task.completionRetentionStartedAt == nil {
                task.completionRetentionStartedAt = now
            }
            var ready = task.done && task.completionRetentionStartedAt.map { $0 <= cutoff } == true
            for index in task.children.indices {
                if !qualifies(&task.children[index]) { ready = false }
            }
            if ready { candidates.insert(task.id) }
            return ready
        }

        // Archive eligible parents as a group so their children are restored together.
        func archive(_ items: inout [Todo]) -> Int {
            var count = 0
            for index in items.indices where items[index].available {
                if candidates.contains(items[index].id) {
                    items[index].archivedAt = now
                    count += 1
                } else if items[index].repeatMode == .none {
                    // A recurring task needs its full checklist when it creates the next occurrence.
                    count += archive(&items[index].children)
                }
            }
            return count
        }

        for index in tasks.indices { _ = qualifies(&tasks[index]) }
        return archive(&tasks)
    }

    private static func insert(_ task: Todo, after id: String, in tasks: inout [Todo]) {
        if let index = tasks.firstIndex(where: { $0.id == id }) {
            tasks.insert(task, at: index + 1)
            return
        }
        for index in tasks.indices where Self.task(id, in: tasks[index].children) != nil {
            insert(task, after: id, in: &tasks[index].children)
            return
        }
    }
}

enum TodoError: LocalizedError {
    case openChildren, lockFailed, unavailableGroup, unavailableTask

    var errorDescription: String? {
        switch self {
        case .openChildren: "请先完成子任务。"
        case .lockFailed: "无法锁定待办文件，请重试。"
        case .unavailableGroup: "无法打开旧版待办的共享数据文件夹，请检查读取权限后重试。"
        case .unavailableTask: "这条待办已不在列表中。"
        }
    }
}
