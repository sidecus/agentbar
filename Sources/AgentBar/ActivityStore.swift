import Darwin
import Foundation

struct ActivityStore {
    let directory: URL
    private var snapshot: URL { directory.appendingPathComponent("activity.json") }

    static let local: ActivityStore = {
        let override = ProcessInfo.processInfo.environment["AGENTBAR_STATE_DIR"]
        let defaultDirectory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/AgentBar", isDirectory: true)
        let directory = override.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? defaultDirectory
        return ActivityStore(directory: directory)
    }()

    func prepare() throws {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
    }

    func read() throws -> ActivityState {
        do {
            return try JSONDecoder().decode(ActivityState.self, from: Data(contentsOf: snapshot))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return ActivityState()
        }
    }

    func update(_ change: (inout ActivityState) -> Bool) throws {
        try prepare()
        try withFileLock(directory.appendingPathComponent("activity.lock")) {
            var state = try read()
            guard change(&state) else { return }
            try JSONEncoder().encode(state).write(to: snapshot, options: .atomic)
        }
    }

    func watch(_ handler: @escaping () -> Void) throws -> DispatchSourceFileSystemObject {
        try prepare()
        let descriptor = open(directory.path, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw posixError() }
        // The snapshot file is atomically replaced. Watch its parent so the
        // subscription survives replacement and catches the first write too.
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: .write, queue: .main
        )
        source.setEventHandler(handler: handler)
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }
}

func withFileLock<T>(_ file: URL, work: () throws -> T) throws -> T {
    let descriptor = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
    guard descriptor >= 0 else { throw posixError() }
    defer { close(descriptor) }
    while flock(descriptor, LOCK_EX) != 0 {
        if errno != EINTR { throw posixError() }
    }
    return try work()
}

private func posixError() -> POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
}
