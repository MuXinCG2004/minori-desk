import Foundation

enum GPUWatchSnapshotState: Equatable, Sendable {
    case missing, empty, unreadable, ready(GPUWatchSnapshot)
}

struct GPUWatchSnapshot: Decodable, Equatable, Sendable {
    let intervalMinutes: Int
    let servers: [GPUServerSnapshot]

    private enum CodingKeys: String, CodingKey {
        case intervalMinutes, servers
    }

    init(intervalMinutes: Int, servers: [GPUServerSnapshot]) {
        self.intervalMinutes = intervalMinutes
        self.servers = servers
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let interval = try values.decode(Int.self, forKey: .intervalMinutes)
        // The collector supports 0 (manual) through 60 minutes.
        intervalMinutes = (0...60).contains(interval) ? interval : 10
        servers = try values.decode([GPUServerSnapshot].self, forKey: .servers).removingDuplicateIDs()
    }

    var staleAfter: TimeInterval {
        TimeInterval(max(3, intervalMinutes * 3) * 60)
    }
}

struct GPUServerSnapshot: Decodable, Equatable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let sample: GPUSample?
    let failed: Bool
    let issue: GPUWatchIssue?

    var warning: String? {
        issue?.label ?? (failed ? "采集失败" : nil)
    }

    func isStale(at now: Date, staleAfter: TimeInterval) -> Bool {
        guard let sample else { return false }
        return now.timeIntervalSince(sample.date) >= staleAfter
    }
}

struct GPUSample: Decodable, Equatable, Sendable {
    let date: Date
    let devices: [GPUReading]

    private enum CodingKeys: String, CodingKey {
        case date, devices
    }

    init(date: Date, devices: [GPUReading]) {
        self.date = date
        self.devices = devices.removingDuplicateIDs()
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        date = try values.decode(Date.self, forKey: .date)
        devices = try values.decode([GPUReading].self, forKey: .devices).removingDuplicateIDs()
    }
}

struct GPUReading: Decodable, Equatable, Identifiable, Sendable {
    let index: Int
    let name: String
    let utilization: Int?
    let memoryUsed: Int?
    let memoryTotal: Int?
    let temperature: Int?
    let computeActive: Bool?

    var id: Int { index }

    var utilizationText: String {
        utilization.map { "\($0)%" } ?? "—"
    }

    var memoryText: String {
        guard let memoryUsed, let memoryTotal else { return "—" }
        return String(format: "%.1f / %.1f GiB", Double(memoryUsed) / 1024, Double(memoryTotal) / 1024)
    }

    var occupancy: GPUOccupancy {
        if computeActive == true || (utilization ?? 0) > 0 { return .occupied }
        if computeActive == false, utilization == 0 { return .idle }
        return .unknown
    }
}

enum GPUOccupancy: String, Sendable {
    case occupied, idle, unknown

    var label: String {
        switch self {
        case .occupied: "使用中"
        case .idle: "空闲"
        case .unknown: "未知"
        }
    }

    var symbol: String {
        switch self {
        case .occupied: "circle.fill"
        case .idle: "circle"
        case .unknown: "questionmark.circle"
        }
    }
}

enum GPUWatchIssue: String, Decodable, Error, Sendable {
    case unreachable, gateway, hostKey, authentication, query, setup, unknown

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .unknown
    }

    var label: String {
        switch self {
        case .unreachable: "无法连接"
        case .gateway: "采集网关连接已断开"
        case .hostKey: "等待确认主机密钥"
        case .authentication: "身份验证失败"
        case .query: "采集失败"
        case .setup: "待配置 SSH"
        case .unknown: "采集状态未知"
        }
    }
}

private extension Array where Element: Identifiable {
    func removingDuplicateIDs() -> Self {
        var seen = Set<Element.ID>()
        return filter { seen.insert($0.id).inserted }
    }
}
