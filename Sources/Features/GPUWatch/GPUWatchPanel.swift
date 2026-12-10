import SwiftUI

@MainActor
final class GPUWatchPanel {
    private static let intervalMinutes = 1
    private let defaults = UserDefaults.standard
    private let collector = GPUSSHCollector()
    private let display = GPUWatchDisplay()
    private var settings = GPUCollectorSettings()
    private var settingsLoaded = false
    private var samples: [UUID: GPUSample] = [:]
    private var issues: [UUID: GPUWatchIssue] = [:]
    private var isVisible = false
    private var timer: Timer?
    private var collection: Task<Void, Never>?
    private var collectionID: UUID?
    var onFeedback: ((PetFeedback) -> Void)?

    func deskContent() -> some View {
        GPUWatchContent(display: display, refresh: { [weak self] in
            self?.refresh(manual: true)
        }, openConfiguration: { [weak self] in
            self?.openConfiguration()
        }, closeConfiguration: { [weak self] in
            self?.closeConfiguration()
        }, save: { [weak self] server, credential in
            self?.save(server, credential: credential) ?? false
        }, remove: { [weak self] id in
            self?.remove(id) ?? false
        })
        .onAppear { [weak self] in self?.startUpdates() }
        .onDisappear { [weak self] in self?.stopUpdates() }
    }

    private func startUpdates() {
        guard timer == nil else { return }
        isVisible = true
        loadSettings()
        refresh()
        let pulse = Timer(timeInterval: TimeInterval(Self.intervalMinutes * 60), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        pulse.tolerance = 5
        RunLoop.main.add(pulse, forMode: .common)
        timer = pulse
    }

    private func stopUpdates() {
        isVisible = false
        timer?.invalidate()
        timer = nil
        stopCollection()
        display.showsConfiguration = false
    }

    private func stopCollection() {
        collectionID = nil
        collection?.cancel()
        collection = nil
        display.isCollecting = false
    }

    func loadSettings() {
        guard !settingsLoaded else { return }
        do {
            settings = try GPUCollectorSettings.load(from: defaults)
            settingsLoaded = true
            display.configurationError = nil
            publish()
        } catch {
            display.reading = (.unreadable, .now)
            display.configurationError = "无法读取服务器设置。可以重试，或在设置中添加服务器。"
        }
    }

    private func refresh(manual: Bool = false) {
        guard isVisible, !display.showsConfiguration, collection == nil else { return }
        loadSettings()
        guard settingsLoaded else { return }
        publish()
        let servers = settings.servers.filter { server in
            guard !settings.pendingRouteIDs.contains(server.id) else { return false }
            if manual { return true }
            switch issues[server.id] {
            case .authentication, .hostKey, .setup: return false
            default: return true
            }
        }
        guard !servers.isEmpty else { return }
        let passwordIDs = settings.passwordIDs
        let collector = collector
        let runID = UUID()
        collectionID = runID
        display.isCollecting = true
        collection = Task { [weak self] in
            let sample: @Sendable (GPUServerConfiguration) async -> PollResult = { server in
                let password: String?
                do {
                    password = passwordIDs.contains(server.id) ? try GPUCredentials.load(for: server.id) : nil
                } catch {
                    return PollResult(id: server.id, value: .failure(.authentication))
                }
                guard !Task.isCancelled else { return PollResult(id: server.id, value: .failure(.unreachable)) }
                return PollResult(id: server.id, value: await collector.collect(server, password: password))
            }
            let receivedData = await withTaskGroup(of: PollResult.self) { group in
                var queue = servers.makeIterator()
                for _ in 0..<min(4, servers.count) {
                    if let server = queue.next() { group.addTask { await sample(server) } }
                }
                var receivedData = false
                for await result in group {
                    guard !Task.isCancelled, let self, self.collectionID == runID else {
                        group.cancelAll()
                        break
                    }
                    receivedData = self.receive(result) || receivedData
                    if let next = queue.next() { group.addTask { await sample(next) } }
                }
                return receivedData
            }
            guard let self, self.collectionID == runID, !Task.isCancelled else { return }
            self.collectionID = nil
            self.collection = nil
            self.display.isCollecting = false
            if manual && receivedData { self.onFeedback?(.gpuRefreshed) }
        }
    }

    private func receive(_ result: PollResult) -> Bool {
        switch result.value {
        case .success(let sample):
            samples[result.id] = sample
            issues[result.id] = nil
            publish()
            return !sample.devices.isEmpty
        case .failure(let issue):
            issues[result.id] = issue
            publish()
            return false
        }
    }

    private func publish() {
        display.servers = settings.servers
        display.passwordIDs = settings.passwordIDs
        display.hasPendingSetup = !settings.pendingRouteIDs.isEmpty
        let rows = settings.servers.map { server in
            let issue = settings.pendingRouteIDs.contains(server.id) ? .setup : issues[server.id]
            return GPUServerSnapshot(id: server.id, name: server.name, sample: samples[server.id],
                                     failed: issue != nil, issue: issue)
        }
        let state: GPUWatchSnapshotState = rows.isEmpty ? .empty
            : .ready(GPUWatchSnapshot(intervalMinutes: Self.intervalMinutes, servers: rows))
        display.reading = (state, .now)
    }

    private func openConfiguration() {
        stopCollection()
        display.configurationError = nil
        display.showsConfiguration = true
    }

    private func closeConfiguration() {
        display.showsConfiguration = false
        display.configurationError = nil
        refresh()
    }

    private func save(_ server: GPUServerConfiguration, credential: GPUCredentialChange) -> Bool {
        guard server.isValid else {
            display.configurationError = "请检查 SSH 地址、端口和跳板格式。"
            return false
        }
        var updated = settings
        let point = updated.servers.firstIndex { $0.id == server.id }
        let previous = point.map { updated.servers[$0] }
        if let point {
            updated.servers[point] = server
        } else {
            updated.servers.append(server)
        }
        updated.pendingRouteIDs.remove(server.id)
        do {
            switch credential {
            case .unchanged: break
            case .set(let password):
                try GPUCredentials.save(password, for: server.id)
                updated.passwordIDs.insert(server.id)
            case .remove:
                try GPUCredentials.remove(for: server.id)
                updated.passwordIDs.remove(server.id)
            }
            try updated.save(to: defaults)
            settings = updated
            settingsLoaded = true
            if let previous, previous.destination != server.destination || previous.port != server.port
                || previous.jump != server.jump {
                samples[server.id] = nil
            }
            issues[server.id] = nil
            display.configurationError = nil
            publish()
            return true
        } catch {
            display.configurationError = (error as? LocalizedError)?.errorDescription ?? "无法保存服务器设置。"
            return false
        }
    }

    private func remove(_ id: UUID) -> Bool {
        var updated = settings
        updated.servers.removeAll { $0.id == id }
        updated.pendingRouteIDs.remove(id)
        do {
            if updated.passwordIDs.remove(id) != nil { try GPUCredentials.remove(for: id) }
            try updated.save(to: defaults)
            settings = updated
            samples[id] = nil
            issues[id] = nil
            display.configurationError = nil
            publish()
            return true
        } catch {
            display.configurationError = (error as? LocalizedError)?.errorDescription ?? "无法移除服务器。"
            return false
        }
    }
}

private struct PollResult: Sendable {
    let id: UUID
    let value: Result<GPUSample, GPUWatchIssue>
}

private final class GPUWatchDisplay: ObservableObject {
    @Published var reading: (state: GPUWatchSnapshotState?, now: Date) = (nil, .now)
    @Published var servers: [GPUServerConfiguration] = []
    @Published var passwordIDs: Set<UUID> = []
    @Published var configurationError: String?
    @Published var showsConfiguration = false
    @Published var isCollecting = false
    @Published var hasPendingSetup = false
}

private struct GPUWatchContent: View {
    @ObservedObject var display: GPUWatchDisplay
    let refresh: () -> Void
    let openConfiguration: () -> Void
    let closeConfiguration: () -> Void
    let save: (GPUServerConfiguration, GPUCredentialChange) -> Bool
    let remove: (UUID) -> Bool

    var body: some View {
        if display.showsConfiguration {
            GPUWatchConfigurationView(servers: display.servers, passwordIDs: display.passwordIDs,
                                      error: display.configurationError, onBack: closeConfiguration,
                                      onSave: save, onDelete: remove)
        } else {
            GPUWatchPanelView(state: display.reading.state, now: display.reading.now, isCollecting: display.isCollecting,
                              configurationError: display.configurationError ?? (display.hasPendingSetup
                                  ? "旧服务器已导入。到「设置」确认 SSH 路线和登录方式后保存。" : nil),
                              refresh: refresh, openConfiguration: openConfiguration)
        }
    }
}
