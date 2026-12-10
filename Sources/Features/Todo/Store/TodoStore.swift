// Retain the legacy task file format so imported tasks keep all of their state.
import CryptoKit
import Darwin
import Foundation

private enum AutoArchiveDelay: Int, Decodable {
    case off = 0, oneDay = 1, threeDays = 3, oneWeek = 7, twoWeeks = 14, thirtyDays = 30

    func cutoff(at now: Date, calendar: Calendar) -> Date? {
        guard self != .off else { return nil }
        return calendar.date(byAdding: .day, value: -rawValue, to: now)
    }
}

struct TodoStore {
    static let changed = Notification.Name(LibraryPaths.bundleIdentifier + ".todo.changed")
    let directory: URL

    static func shared() throws -> Self {
        let store = Self(directory: LibraryPaths.todoSupport)
        try store.importLegacyTasksIfNeeded(from: LibraryPaths.legacyTodoDirectories)
        return store
    }

    var file: URL { directory.appending(path: "todos.json") }
    private var preferencesFile: URL { directory.appending(path: "preferences.json") }
    private var migrationMarker: URL { directory.appending(path: ".legacy-import-complete", directoryHint: .notDirectory) }

    private func importLegacyTasksIfNeeded(from legacyDirectories: () throws -> [URL]) throws {
        let files = FileManager.default
        guard !files.fileExists(atPath: migrationMarker.path) else { return }
        try withLock {
            guard !files.fileExists(atPath: migrationMarker.path) else { return }
            // An earlier launch may have published the task file before writing the marker.
            if try readFile() == nil {
                for directory in try legacyDirectories() {
                    let source = directory.appending(path: "todos.json", directoryHint: .notDirectory)
                    let data: Data
                    let decoded: (tasks: [Todo], migrated: Bool)
                    do {
                        guard let contents = try readFile(at: source) else { continue }
                        data = contents
                        decoded = try Self.validated(data)
                    } catch {
                        throw LegacyImportError(file: source, detail: (error as? Recovery)?.errorDescription)
                    }
                    if decoded.migrated {
                        _ = try backup(data)
                        try write(decoded.tasks)
                    } else {
                        try data.write(to: file, options: .atomic)
                    }
                    break
                }
            }
            try Data().write(to: migrationMarker, options: .atomic)
        }
    }

    func load() throws -> [Todo] {
        guard let raw = try readFile() else { return [] }
        let decoded = try Self.validated(raw)
        guard decoded.migrated else { return decoded.tasks }

        // A reader may have seen an old atomic snapshot while another process was writing.
        return try withLock { try loadLocked() }
    }

    private func readFile(at url: URL? = nil) throws -> Data? {
        do { return try Data(contentsOf: url ?? file) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    private func loadLocked() throws -> [Todo] {
        guard let raw = try readFile() else { return [] }
        let decoded = try Self.validated(raw)
        if decoded.migrated {
            _ = try backup(raw)
            try write(decoded.tasks)
        }
        return decoded.tasks
    }

    private func write(_ tasks: [Todo]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var value = encoder.singleValueContainer()
            try value.encode(Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(date))
        }
        try encoder.encode(tasks).write(to: file, options: .atomic)
    }

    private func backup(_ data: Data) throws -> URL {
        let destination = directory.appending(path: "todos-original-\(Self.fingerprint(data)).json")
        if !FileManager.default.fileExists(atPath: destination.path) { try data.write(to: destination, options: .atomic) }
        return destination
    }

    struct Recovery: LocalizedError {
        let issues: [String]
        var errorDescription: String? { issues.prefix(4).joined(separator: "\n") }
    }

    private struct LegacyImportError: LocalizedError {
        let file: URL
        let detail: String?

        var errorDescription: String? {
            "无法导入旧待办。请检查文件后重试。\n\(file.path)\n\(detail ?? "文件无法读取或格式有误。")"
        }
    }

    private struct Preferences: Decodable {
        let autoArchive: AutoArchiveDelay?
    }

    private func archiveDelay() -> AutoArchiveDelay? {
        guard let data = try? Data(contentsOf: preferencesFile),
              let preferences = try? JSONDecoder().decode(Preferences.self, from: data) else { return nil }
        return preferences.autoArchive
    }

    func loadApplyingAutoArchive(at now: Date = .now, calendar: Calendar = .current) throws -> (tasks: [Todo], archived: Int) {
        guard let delay = archiveDelay(), delay != .off else {
            return (try load(), 0)
        }
        return try change { tasks in
            // The settings can change between the initial read and acquisition of the task lock.
            guard let cutoff = archiveDelay()?.cutoff(at: now, calendar: calendar) else {
                return (tasks, 0)
            }
            let archived = TodoList.archiveCompleted(in: &tasks, by: cutoff, now: now)
            return (tasks, archived)
        }
    }

    private func withLock<Result>(_ work: () throws -> Result) throws -> Result {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let descriptor = open(directory.appending(path: "todos.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw TodoError.lockFailed }
        defer { close(descriptor) }
        while flock(descriptor, LOCK_EX) != 0 {
            guard errno == EINTR else { throw TodoError.lockFailed }
        }
        defer { flock(descriptor, LOCK_UN) }
        return try work()
    }

    @discardableResult
    func change<Result>(_ edit: (inout [Todo]) throws -> Result) throws -> Result {
        let (result, changed) = try withLock {
            let original = try loadLocked()
            var tasks = original
            let result = try edit(&tasks)
            guard tasks != original else { return (result, false) }
            try write(tasks)
            return (result, true)
        }
        if changed { notifyChanged() }
        return result
    }

    private func notifyChanged() {
        DistributedNotificationCenter.default().postNotificationName(Self.changed, object: nil)
    }

    private static func fingerprint(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func validated(_ data: Data) throws -> (tasks: [Todo], migrated: Bool) {
        let decoder = taskDecoder()
        do {
            var tasks = try decoder.decode([Todo].self, from: data)
            var issues: [String] = []
            let migrated = repairIDs(&tasks, data: data, issues: &issues)
            if !issues.isEmpty { throw Recovery(issues: issues) }
            return (tasks, migrated)
        } catch let error as DecodingError {
            guard let records = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { throw error }
            var issues: [String] = []
            func recoverRecords(_ records: [Any], at path: String) -> [Todo] {
                records.enumerated().flatMap { index, record -> [Todo] in
                    let location = "\(path)[\(index + 1)]"
                    guard var fields = record as? [String: Any] else {
                        issues.append("\(location) · 待办必须是 JSON 对象。")
                        return []
                    }
                    var children: [Todo] = []
                    if let rawChildren = fields.removeValue(forKey: "children"), !(rawChildren is NSNull) {
                        if let childRecords = rawChildren as? [Any] {
                            children = recoverRecords(childRecords, at: location + ".children")
                        } else {
                            issues.append("\(location).children · 子任务必须是列表。")
                        }
                    }
                    do {
                        var task = try decoder.decode(Todo.self, from: JSONSerialization.data(withJSONObject: fields))
                        task.children = children
                        return [task]
                    } catch {
                        issues.append(location + Self.describe(error))
                        return children
                    }
                }
            }
            var recovered = recoverRecords(records, at: "待办")
            _ = repairIDs(&recovered, data: data, issues: &issues)
            throw Recovery(issues: issues)
        }
    }

    private static func describe(_ error: Error) -> String {
        let context: DecodingError.Context
        var missing: String?
        let detail: String
        switch error {
        case DecodingError.dataCorrupted(let value):
            context = value
            detail = "数据格式有误。"
        case DecodingError.typeMismatch(_, let value):
            context = value
            detail = "数据类型有误。"
        case DecodingError.valueNotFound(_, let value):
            context = value
            detail = "缺少必填值。"
        case DecodingError.keyNotFound(let key, let value):
            context = value
            missing = key.stringValue
            detail = "缺少必填字段。"
        default:
            return " · 无法读取待办数据。"
        }
        let fields = context.codingPath.map(\.stringValue) + [missing].compactMap { $0 }
        return (fields.isEmpty ? "" : "." + fields.joined(separator: ".")) + " · " + detail
    }

    private static func repairIDs(_ tasks: inout [Todo], data: Data, issues: inout [String]) -> Bool {
        var counts: [String: Int] = [:]
        func collect(_ items: [Todo]) {
            for task in items {
                counts[task.id, default: 0] += 1
                collect(task.children)
            }
        }
        collect(tasks)
        let duplicates = Set(counts.compactMap { id, count in count > 1 && !id.isEmpty ? id : nil })
        guard counts[""] != nil || !duplicates.isEmpty else { return false }

        let namespace = fingerprint(data)
        var reserved = Set(counts.keys)
        var seen = Set<String>()
        var oldIDs: [String: String] = [:]
        func assign(_ items: inout [Todo], at parent: String) {
            for index in items.indices {
                let path = "\(parent)[\(index + 1)]"
                let id = items[index].id
                if id.isEmpty || !seen.insert(id).inserted {
                    var replacement = "legacy-\(namespace)-\(path)"
                    while !reserved.insert(replacement).inserted { replacement += "-" }
                    items[index].id = replacement
                }
                oldIDs[items[index].id] = id
                assign(&items[index].children, at: path + ".children")
            }
        }
        func updateReferences(_ items: inout [Todo], at parent: String) {
            for index in items.indices {
                let path = "\(parent)[\(index + 1)]"
                if let next = items[index].nextOccurrenceID, duplicates.contains(next) || next.isEmpty {
                    // Recurrence always inserts an occurrence as a sibling of its predecessor.
                    let candidates = items.indices.filter { $0 != index && oldIDs[items[$0].id] == next }
                    if candidates.count == 1, let sibling = candidates.first {
                        items[index].nextOccurrenceID = items[sibling].id
                    } else {
                        issues.append("待办\(path).nextOccurrenceID · 无法找到下一次重复待办「\(next)」。恢复时将清除这条关联，并保留所有待办。")
                        items[index].nextOccurrenceID = nil
                    }
                }
                if let members = items[index].widgetCompletion?.members,
                   members.contains(where: { duplicates.contains($0) || $0.isEmpty }) {
                    issues.append("待办\(path).widgetCompletion · 撤销目标的 ID 重复。恢复时将清除这条撤销记录。")
                    items[index].widgetCompletion = nil
                }
                updateReferences(&items[index].children, at: path + ".children")
            }
        }
        assign(&tasks, at: "")
        updateReferences(&tasks, at: "")
        return true
    }

    private static func taskDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer()
            let text = try value.decode(String.self)
            if let result = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) { return result }
            if let result = try? Date.ISO8601FormatStyle().parse(text) { return result }
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "无效的日期时间「\(text)」")
        }
        return decoder
    }
}
