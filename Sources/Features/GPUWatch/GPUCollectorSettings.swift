import AppKit
import LocalAuthentication
import Security

struct GPUCollectorSettings: Codable {
    static let defaultsKey = "gpuCollectorSettings"
    var servers: [GPUServerConfiguration] = []
    var passwordIDs: Set<UUID> = []
    var pendingRouteIDs: Set<UUID> = []

    @MainActor
    static func load(from defaults: UserDefaults) throws -> Self {
        if let data = defaults.data(forKey: defaultsKey) {
            return try JSONDecoder().decode(Self.self, from: data)
        }
        let imported = try importLegacy()
        try imported.save(to: defaults)
        return imported
    }

    func save(to defaults: UserDefaults) throws {
        defaults.set(try JSONEncoder().encode(self), forKey: Self.defaultsKey)
    }

    private struct LegacySettings: Decodable {
        struct Server: Decodable {
            var id: UUID
            var name: String
            var destination: String
            var clusterNode: String?
        }
        var servers: [Server]
    }

    private struct LegacyRoute: Decodable {
        var user: String
        var jumpHost: String
        var gatewayHost: String
        var gatewayPort: Int
        var hosts: [String: String]

        func routing(for node: String, destination: String) -> (port: Int, jump: String)? {
            let isGateway = node.caseInsensitiveCompare("H100") == .orderedSame
            guard let host = isGateway ? gatewayHost : hosts[node], destination == "\(user)@\(host)" else { return nil }
            let firstHop = "\(user)@\(jumpHost)"
            if isGateway { return (gatewayPort, firstHop) }
            return (22, "\(firstHop),\(user)@\(gatewayHost):\(gatewayPort)")
        }
    }

    @MainActor
    private static func importLegacy() throws -> Self {
        let support = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support", directoryHint: .isDirectory)
        let directory = support.appending(path: "GPUWatch", directoryHint: .isDirectory)
        let legacyFile = directory.appending(path: "settings.json")
        let data: Data
        do {
            data = try Data(contentsOf: legacyFile)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Self()
        }

        let legacy = try JSONDecoder().decode(LegacySettings.self, from: data)
        let knownApp = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "local.hit.gpuwatch")
        let bundleID = Bundle.main.bundleIdentifier ?? "local.hanasato.minori.pet"
        let routeFiles = [
            support.appending(path: "\(bundleID)/GPU/cluster-route.json"),
            directory.appending(path: "Widget/cluster-route.json"),
            directory.appending(path: "cluster-route.json"),
            knownApp.flatMap { Bundle(url: $0)?.url(forResource: "GPUCluster", withExtension: "json", subdirectory: "Local") }
        ].compactMap { $0 }
        let route = routeFiles.lazy.compactMap { path in
            (try? Data(contentsOf: path)).flatMap { try? JSONDecoder().decode(LegacyRoute.self, from: $0) }
        }.first
        var result = Self()
        var seen = Set<UUID>()
        for old in legacy.servers where seen.insert(old.id).inserted {
            var server = GPUServerConfiguration(id: old.id, name: old.name, destination: old.destination)
            if let node = old.clusterNode {
                if let connection = route?.routing(for: node, destination: old.destination) {
                    var candidate = server
                    candidate.port = connection.port
                    candidate.jump = connection.jump
                    if candidate.isValid { server = candidate }
                }
                // Confirm imported cluster routing and authentication before the first connection.
                result.pendingRouteIDs.insert(old.id)
            }
            if !server.isValid { result.pendingRouteIDs.insert(old.id) }
            result.servers.append(server)
        }
        return result
    }
}

enum GPUCredentialChange {
    case unchanged
    case set(String)
    case remove
}

enum GPUCredentials {
    private struct KeychainError: LocalizedError {
        var errorDescription: String? { "无法访问钥匙串中的 SSH 密码，请重新保存密码后再试。" }
    }

    private static func item(for id: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "local.hanasato.minori.pet") + ".gpu.ssh",
            kSecAttrAccount as String: id.uuidString
        ]
    }

    static func load(for id: UUID) throws -> String {
        var query = item(for: id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let authentication = LAContext()
        authentication.interactionNotAllowed = true
        query[kSecUseAuthenticationContext as String] = authentication
        var value: CFTypeRef?
        let result = SecItemCopyMatching(query as CFDictionary, &value)
        guard result == errSecSuccess, let data = value as? Data,
              let password = String(data: data, encoding: .utf8) else { throw KeychainError() }
        return password
    }

    static func save(_ password: String, for id: UUID) throws {
        guard !password.isEmpty, password.utf8.count <= 4_096,
              !password.unicodeScalars.contains(where: { $0.value == 0 || CharacterSet.newlines.contains($0) })
        else { throw KeychainError() }

        let query = item(for: id)
        let data = Data(password.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var row = query
            row[kSecValueData as String] = data
            guard SecItemAdd(row as CFDictionary, nil) == errSecSuccess else { throw KeychainError() }
        } else if status != errSecSuccess {
            throw KeychainError()
        }
    }

    static func remove(for id: UUID) throws {
        let status = SecItemDelete(item(for: id) as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound { throw KeychainError() }
    }
}
