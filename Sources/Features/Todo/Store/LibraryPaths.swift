import Foundation

enum LibraryPaths {
    static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "local.hanasato.minori.pet"
    static let todoSupport = URL.applicationSupportDirectory
        .appending(path: bundleIdentifier, directoryHint: .isDirectory)
        .appending(path: "Todo", directoryHint: .isDirectory)

    static func legacyTodoDirectories() throws -> [URL] {
        let files = FileManager.default
        let standalone = files.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/MikuTodo", directoryHint: .isDirectory)
        guard let group = Bundle.main.object(forInfoDictionaryKey: "TodoAppGroup") as? String, !group.isEmpty else {
            return [standalone]
        }
        guard let container = files.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw TodoError.unavailableGroup
        }
        return [container.appending(path: "MikuTodo", directoryHint: .isDirectory), standalone]
    }
}
