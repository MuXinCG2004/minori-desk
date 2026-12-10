import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ReferenceStore: Sendable {
    static let local = Self(directory: URL.applicationSupportDirectory
        .appending(path: Bundle.main.bundleIdentifier ?? "local.hanasato.minori.pet", directoryHint: .isDirectory)
        .appending(path: "Reference", directoryHint: .isDirectory))

    let directory: URL

    private var file: URL { directory.appending(path: "latest.png", directoryHint: .notDirectory) }

    func load() throws -> CGImage? {
        do {
            return try Self.decode(Data(contentsOf: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    func save(_ data: Data) throws -> CGImage {
        let image = try Self.decode(data)
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        let pending = directory.appending(path: ".reference-\(UUID().uuidString).png", directoryHint: .notDirectory)
        defer { try? files.removeItem(at: pending) }
        guard files.createFile(atPath: pending.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        guard rename(pending.path, file.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return image
    }

    private static func decode(_ data: Data) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              CGImageSourceGetStatus(source) == .statusComplete,
              let image = CGImageSourceCreateImageAtIndex(source, 0, [
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else {
            throw InvalidImage()
        }
        return image
    }

    private struct InvalidImage: LocalizedError {
        var errorDescription: String? { "无法读取参考图，请重新截图。" }
    }
}
