import AppKit
import Darwin

struct CodexQuota: Decodable, Equatable {
    struct Window: Decodable, Equatable {
        let usedPercent: Int
        let windowDurationMins: Int?
        let resetsAt: TimeInterval?

        var percentRemaining: Int { 100 - min(max(usedPercent, 0), 100) }
        var resetDate: Date? { resetsAt.map(Date.init(timeIntervalSince1970:)) }
    }

    private struct Bucket: Decodable {
        let limitId: String?
        let primary: Window?
        let secondary: Window?
    }

    private enum CodingKeys: String, CodingKey {
        case rateLimits, rateLimitsByLimitId
    }

    let fiveHour: Window?
    let weekly: Window?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let buckets = try container.decodeIfPresent([String: Bucket].self, forKey: .rateLimitsByLimitId)
        let legacy = try container.decodeIfPresent(Bucket.self, forKey: .rateLimits)
        let bucket = buckets?["codex"] ?? legacy.flatMap { value in
            value.limitId == nil || value.limitId == "codex" ? value : nil
        }
        let windows = [bucket?.primary, bucket?.secondary].compactMap { $0 }
        fiveHour = windows.first { $0.windowDurationMins == 300 }
        weekly = windows.first { $0.windowDurationMins == 10_080 }
    }
}

enum CodexQuotaClient {
    enum Failure: Error {
        case executableNotFound, timedOut, invalidResponse
    }

    static func read() throws -> CodexQuota {
        let bundles = CodexHarness.bundleIdentifiers.compactMap {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        }
        let bundled = bundles.map {
            $0.appendingPathComponent("Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex")
        }
        let path = ProcessInfo.processInfo.environment["PATH", default: ""]
            .split(separator: ":").filter { $0.hasPrefix("/") }.map(String.init)
        let installed = (path + ["/opt/homebrew/bin", "/usr/local/bin"]).map {
            URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent("codex")
        }
        guard let executable = (bundled + installed).first(where: { FileManager.default.isExecutableFile(atPath: $0.path) })
        else { throw Failure.executableNotFound }
        return try read(using: executable)
    }

    static func read(using executable: URL) throws -> CodexQuota {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = ["app-server"]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let request = input.fileHandleForWriting
        _ = fcntl(request.fileDescriptor, F_SETNOSIGPIPE, 1)
        var reader = ReplyReader(handle: output.fileHandleForReading)
        var receivedQuota = false
        defer {
            try? request.close()
            if !receivedQuota && process.isRunning { process.terminate() }
        }

        try send(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"agentbar","version":"1"}}}"#, to: request)
        _ = try reader.result(for: 1)
        try send(#"{"method":"initialized"}"#, to: request)
        try send(#"{"id":2,"method":"account/rateLimits/read"}"#, to: request)
        let result = try reader.result(for: 2)
        let quota = try JSONDecoder().decode(CodexQuota.self, from: result)
        receivedQuota = true
        return quota
    }

    private static func send(_ message: String, to handle: FileHandle) throws {
        try handle.write(contentsOf: Data((message + "\n").utf8))
    }

    private struct ReplyReader {
        let handle: FileHandle
        private var buffer = Data()
        private let deadline = DispatchTime.now().uptimeNanoseconds + 12_000_000_000

        init(handle: FileHandle) {
            self.handle = handle
        }

        mutating func result(for id: Int) throws -> Data {
            while true {
                if let newline = buffer.firstIndex(of: 10) {
                    let line = buffer.prefix(upTo: newline)
                    buffer.removeSubrange(...newline)
                    guard let reply = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                          reply["id"] as? Int == id
                    else { continue }
                    guard let result = reply["result"] as? [String: Any] else { throw Failure.invalidResponse }
                    return try JSONSerialization.data(withJSONObject: result)
                }

                let now = DispatchTime.now().uptimeNanoseconds
                guard now < deadline else { throw Failure.timedOut }
                var descriptor = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
                let ready = poll(&descriptor, 1, Int32((deadline - now + 999_999) / 1_000_000))
                if ready < 0 && errno == EINTR { continue }
                if ready == 0 { throw Failure.timedOut }
                guard ready > 0 else { throw Failure.invalidResponse }
                let chunk = handle.availableData
                guard !chunk.isEmpty, buffer.count + chunk.count <= 1_048_576 else { throw Failure.invalidResponse }
                buffer.append(chunk)
            }
        }
    }
}
