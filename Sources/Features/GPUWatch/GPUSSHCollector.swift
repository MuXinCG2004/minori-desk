import Darwin
import Foundation

struct GPUServerConfiguration: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var destination: String
    var port: Int
    var jump: String
    var passwordForJumps: Bool

    init(id: UUID = UUID(), name: String, destination: String, port: Int = 22, jump: String = "",
         passwordForJumps: Bool = false) {
        self.id = id
        self.name = name
        self.destination = destination
        self.port = port
        self.jump = jump
        self.passwordForJumps = passwordForJumps
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, destination, port, jump, passwordForJumps
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        destination = try values.decode(String.self, forKey: .destination)
        port = try values.decode(Int.self, forKey: .port)
        jump = try values.decode(String.self, forKey: .jump)
        passwordForJumps = try values.decodeIfPresent(Bool.self, forKey: .passwordForJumps) ?? false
    }

    var isValid: Bool {
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !displayName.isEmpty && displayName.count <= 100
            && !displayName.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            && (1...65_535).contains(port) && SSHHost(destination) != nil && SSHJump.chain(jump) != nil
    }
}

private struct SSHHost {
    private static let word = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_".utf8)
    private static let label = word.union(Set("-".utf8))
    private static let userCharacters = label.union(Set(".".utf8))

    let user: String?
    let host: String

    init?(_ input: String) {
        let parts = input.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "@", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let hostPart = parts.last, !hostPart.isEmpty else { return nil }
        if parts.count == 2 {
            let name = parts[0].utf8
            guard (1...64).contains(name.count), let first = name.first, Self.word.contains(first),
                  name.allSatisfy(Self.userCharacters.contains) else { return nil }
            user = String(parts[0])
        } else {
            user = nil
        }
        if hostPart.contains(":") {
            let address = hostPart.hasPrefix("[") && hostPart.hasSuffix("]")
                ? String(hostPart.dropFirst().dropLast()) : String(hostPart)
            var binary = in6_addr()
            guard !address.utf8.contains(0), inet_pton(AF_INET6, address, &binary) == 1 else { return nil }
            host = address
        } else {
            let domain = hostPart.hasSuffix(".") ? hostPart.dropLast() : hostPart
            guard (1...253).contains(domain.utf8.count),
                  domain.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
                      let bytes = label.utf8
                      guard (1...63).contains(bytes.count), let start = bytes.first, let end = bytes.last else { return false }
                      return Self.word.contains(start) && Self.word.contains(end) && bytes.allSatisfy(Self.label.contains)
                  }) else { return nil }
            host = String(hostPart)
        }
    }

    var arguments: [String] {
        (user.map { ["-l", $0] } ?? []) + ["--", host]
    }
}

private struct SSHJump {
    let host: SSHHost
    let port: Int?

    init?(_ input: Substring) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let separator: String.Index?
        if let closingBracket = text.lastIndex(of: "]"), text.index(after: closingBracket) < text.endIndex,
           text[text.index(after: closingBracket)] == ":" {
            separator = text.index(after: closingBracket)
        } else if text.filter({ $0 == ":" }).count == 1 {
            separator = text.lastIndex(of: ":")
        } else {
            separator = nil
        }
        if let separator {
            let value = text[text.index(after: separator)...]
            guard !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }),
                  let number = Int(value), (1...65_535).contains(number),
                  let host = SSHHost(String(text[..<separator])) else { return nil }
            self.host = host
            port = number
        } else {
            guard let host = SSHHost(text) else { return nil }
            self.host = host
            port = nil
        }
    }

    static func chain(_ input: String) -> [SSHJump]? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let hops = text.split(separator: ",", omittingEmptySubsequences: false)
        guard hops.count <= 3 else { return nil }
        let valid = hops.compactMap(SSHJump.init)
        return valid.count == hops.count ? valid : nil
    }
}

struct GPUSSHCollector: Sendable {
    private static let ssh = URL(fileURLWithPath: "/usr/bin/ssh")
    private static let query = "LC_ALL=C nvidia-smi --query-gpu=index,name,utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits"
    private static let timeout: TimeInterval = 12
    private static let outputLimit = 128 * 1024
    private static let options = [
        "-T", "-oRequestTTY=no", "-oStrictHostKeyChecking=yes", "-oUpdateHostKeys=no",
        "-oConnectTimeout=6", "-oConnectionAttempts=1", "-oServerAliveInterval=3", "-oServerAliveCountMax=1",
        "-oClearAllForwardings=yes", "-oPermitLocalCommand=no", "-oForwardAgent=no", "-oForwardX11=no",
        "-oControlMaster=no", "-oControlPath=none", "-oRemoteCommand=none"
    ]
    private static let noPassword = ["-oBatchMode=yes", "-oNumberOfPasswordPrompts=0"]
    private static let passwordAuthentication = [
        "-oBatchMode=no", "-oNumberOfPasswordPrompts=1", "-oPreferredAuthentications=password,keyboard-interactive",
        "-oPasswordAuthentication=yes", "-oKbdInteractiveAuthentication=yes", "-oPubkeyAuthentication=no"
    ]

    func collect(_ server: GPUServerConfiguration, password: String? = nil) async -> Result<GPUSample, GPUWatchIssue> {
        guard server.isValid, let target = SSHHost(server.destination), let jumps = SSHJump.chain(server.jump)
        else { return .failure(.query) }
        let authentication = password == nil ? Self.noPassword : Self.passwordAuthentication
        let passwordForJumps = password != nil && server.passwordForJumps
        var arguments = Self.options + authentication + ["-n", "-p", String(server.port)]
        if !jumps.isEmpty {
            arguments.append("-oProxyCommand=\(Self.proxyCommand(for: jumps[...], usePassword: passwordForJumps))")
        } else if password != nil {
            // A configured implicit proxy must not get the destination's one-shot password.
            arguments.append("-oProxyCommand=none")
        }
        arguments += target.arguments + [Self.query]
        let result = await Self.execute(arguments: arguments, password: password,
                                        passwordHops: passwordForJumps ? jumps.count : 0)
        switch result {
        case .completed(let status, let output, let diagnostics):
            if status == 0, let sample = Self.parseSample(output) { return .success(sample) }
            return .failure(Self.issue(status: status, diagnostics: diagnostics, hasJump: !jumps.isEmpty))
        case .tooMuchOutput: return .failure(.query)
        case .unavailable: return .failure(.unreachable)
        case .passwordSetup: return .failure(.setup)
        case .cancelled: return .failure(.unknown)
        }
    }

    private static let askPassFIFO = "MINORI_GPU_ASKPASS_FIFO"

    private static func proxyCommand(for jumps: ArraySlice<SSHJump>, usePassword: Bool) -> String {
        guard let jump = jumps.last else { return "none" }
        let prefix: String
        if usePassword {
            // Each hop gets only its own one-shot password reader, leaving the target FIFO untouched.
            prefix = "'/usr/bin/env' \"\(askPassFIFO)=$\(askPassFIFO)_\(jumps.count)\""
        } else {
            prefix = ["/usr/bin/env", "-u", askPassFIFO, "-u", "SSH_ASKPASS", "-u", "SSH_ASKPASS_REQUIRE"]
                .map(shellQuote).joined(separator: " ")
        }
        // SSH expands %h/%p in the outer command. Preserve placeholders until their own hop.
        let earlier = proxyCommand(for: jumps.dropLast(), usePassword: usePassword)
            .replacingOccurrences(of: "%", with: "%%")
        let port = jump.port.map { ["-p", String($0)] } ?? []
        let forwarding = ["-oProxyCommand=\(earlier)", "-W", "[%h]:%p"]
        let securityOptions = options + (usePassword ? passwordAuthentication : noPassword)
        let arguments = [ssh.path] + securityOptions + port + forwarding + jump.host.arguments
        return prefix + " " + arguments.map(shellQuote).joined(separator: " ")
    }

    private static func shellQuote(_ argument: String) -> String {
        "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func parseSample(_ data: Data, now: Date = .now) -> GPUSample? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        var seen = Set<Int>()
        var devices: [GPUReading] = []
        for line in text.split(whereSeparator: \.isNewline) {
            guard let fields = csvFields(line), fields.count == 6,
                  let index = Int(fields[0]), index >= 0, !fields[1].isEmpty, seen.insert(index).inserted else { continue }
            let utilization = Int(fields[2]).flatMap { (0...100).contains($0) ? $0 : nil }
            devices.append(GPUReading(index: index, name: fields[1], utilization: utilization,
                                      memoryUsed: nonnegative(fields[3]), memoryTotal: nonnegative(fields[4]),
                                      temperature: Int(fields[5]), computeActive: nil))
        }
        let output = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if devices.isEmpty && output != "No devices were found" { return nil }
        return GPUSample(date: now, devices: devices)
    }

    private static func nonnegative(_ text: String) -> Int? {
        Int(text).flatMap { $0 >= 0 ? $0 : nil }
    }

    private static func csvFields(_ line: Substring) -> [String]? {
        var fields: [String] = []
        var value = ""
        var quoted = false
        var cursor = line.startIndex
        while cursor < line.endIndex {
            let character = line[cursor]
            cursor = line.index(after: cursor)
            if character == "\"" {
                if quoted && cursor < line.endIndex && line[cursor] == "\"" {
                    value.append(character)
                    cursor = line.index(after: cursor)
                } else {
                    quoted.toggle()
                }
            } else if character == "," && !quoted {
                fields.append(value.trimmingCharacters(in: .whitespaces))
                value = ""
            } else {
                value.append(character)
            }
        }
        guard !quoted else { return nil }
        fields.append(value.trimmingCharacters(in: .whitespaces))
        return fields
    }

    private static func issue(status: Int32, diagnostics: Data, hasJump: Bool) -> GPUWatchIssue {
        let text = String(decoding: diagnostics, as: UTF8.self).lowercased()
        if text.contains("host key verification failed") || text.contains("no host key is known")
            || text.contains("host identification has changed") { return .hostKey }
        if status != 255 { return .query }
        if text.contains("permission denied") || text.contains("authentication failed")
            || text.contains("too many authentication failures") { return .authentication }
        return hasJump ? .gateway : .unreachable
    }

    private enum Execution: Sendable {
        case completed(Int32, Data, Data)
        case tooMuchOutput, unavailable, passwordSetup, cancelled
    }

    private final class Cancellation: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false

        var isCancelled: Bool { lock.withLock { cancelled } }

        func cancel() { lock.withLock { cancelled = true } }
    }

    private static func execute(arguments: [String], password: String?, passwordHops: Int) async -> Execution {
        let cancellation = Cancellation()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(returning: run(arguments: arguments, password: password, passwordHops: passwordHops,
                                                       cancellation: cancellation))
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    private static func run(arguments: [String], password: String?, passwordHops: Int,
                            cancellation: Cancellation) -> Execution {
        guard !cancellation.isCancelled else { return .cancelled }
        var environment = ProcessInfo.processInfo.environment
        environment["LC_ALL"] = "C"
        environment[askPassFIFO] = nil
        for index in 1...3 { environment["\(askPassFIFO)_\(index)"] = nil }
        environment["SSH_ASKPASS"] = nil
        environment["SSH_ASKPASS_REQUIRE"] = "never"
        var passwordPipes: [PasswordPipe] = []
        defer { passwordPipes.forEach { $0.remove() } }
        if let password {
            guard let helper = Bundle.main.resourceURL?.appendingPathComponent("GPUAskPass"),
                  FileManager.default.isExecutableFile(atPath: helper.path) else { return .passwordSetup }
            for index in 0...passwordHops {
                guard let pipe = PasswordPipe(password: password) else { return .passwordSetup }
                passwordPipes.append(pipe)
                let key = index == 0 ? askPassFIFO : "\(askPassFIFO)_\(index)"
                environment[key] = pipe.path.path
            }
            environment["SSH_ASKPASS"] = helper.path
            environment["SSH_ASKPASS_REQUIRE"] = "force"
        }
        let output = Pipe()
        let diagnostics = Pipe()
        let outputFD = output.fileHandleForReading.fileDescriptor
        let diagnosticsFD = diagnostics.fileHandleForReading.fileDescriptor
        guard makeNonblocking(outputFD), makeNonblocking(diagnosticsFD) else { return .unavailable }
        let process = Process()
        process.executableURL = ssh
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = diagnostics
        do { try process.run() } catch { return .unavailable }
        let pid = process.processIdentifier
        let hasOwnGroup = getpgid(pid) == pid
        try? output.fileHandleForWriting.close()
        try? diagnostics.fileHandleForWriting.close()

        var completed = false
        defer {
            // Foundation's Process normally assigns a new group. Signal only our subprocesses.
            if !completed {
                if hasOwnGroup { _ = kill(-pid, SIGKILL) }
                else if process.isRunning { _ = kill(pid, SIGKILL) }
            }
        }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var bytes = Data()
        var errors = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            guard !cancellation.isCancelled else { return .cancelled }
            guard ProcessInfo.processInfo.systemUptime < deadline else { return .unavailable }
            for index in passwordPipes.indices {
                guard passwordPipes[index].deliverIfRequested() else { return .passwordSetup }
            }
            let out = read(outputFD, into: &bytes, using: &buffer)
            let err = read(diagnosticsFD, into: &errors, using: &buffer)
            if out == .limit || err == .limit { return .tooMuchOutput }
            if out == .failed || err == .failed { return .unavailable }
            if !process.isRunning && out == .closed && err == .closed {
                completed = true
                return .completed(process.terminationStatus, bytes, errors)
            }
            Thread.sleep(forTimeInterval: 0.025)
        }
    }

    private struct PasswordPipe {
        let directory: URL
        let path: URL
        private var pending: Data

        init?(password: String) {
            // A line fits in the minimum POSIX PIPE_BUF, so a nonblocking write is atomic.
            guard (1...511).contains(password.utf8.count),
                  !password.utf8.contains(where: { $0 == 0 || $0 == 10 || $0 == 13 }) else { return nil }
            let files = FileManager.default
            directory = files.temporaryDirectory.appendingPathComponent("minori-gpu-\(UUID().uuidString)", isDirectory: true)
            path = directory.appendingPathComponent("password", isDirectory: false)
            do {
                try files.createDirectory(at: directory, withIntermediateDirectories: false,
                                          attributes: [.posixPermissions: 0o700])
            } catch { return nil }
            guard mkfifo(path.path, 0o600) == 0 else {
                try? files.removeItem(at: directory)
                return nil
            }
            pending = Data(password.utf8)
            pending.append(10)
        }

        mutating func deliverIfRequested() -> Bool {
            guard !pending.isEmpty else { return true }
            let descriptor = open(path.path, O_WRONLY | O_NONBLOCK | O_NOFOLLOW)
            if descriptor < 0 { return errno == ENXIO || errno == EINTR }
            defer { _ = close(descriptor) }
            guard fcntl(descriptor, F_SETNOSIGPIPE, 1) == 0 else { return false }
            let count = pending.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
            if count < 0 && (errno == EAGAIN || errno == EINTR) { return true }
            guard count == pending.count else { return false }
            pending.resetBytes(in: 0..<pending.count)
            pending.removeAll()
            _ = unlink(path.path)
            return true
        }

        func remove() { try? FileManager.default.removeItem(at: directory) }
    }

    private static func makeNonblocking(_ fd: Int32) -> Bool {
        let flags = fcntl(fd, F_GETFL)
        return flags >= 0 && fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0
    }

    private enum ReadState { case open, closed, failed, limit }

    private static func read(_ fd: Int32, into data: inout Data, using buffer: inout [UInt8]) -> ReadState {
        for _ in 0..<4 {
            let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if count == 0 { return .closed }
            if count < 0 {
                if errno == EINTR { continue }
                return errno == EAGAIN || errno == EWOULDBLOCK ? .open : .failed
            }
            guard data.count + count <= outputLimit else { return .limit }
            data.append(contentsOf: buffer.prefix(count))
        }
        return .open
    }
}
