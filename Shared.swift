import Foundation

let environment = ProcessInfo.processInfo.environment
let base = environment["CAPSLIGHT_DIR"].map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/capslight")
let sessions = base.appendingPathComponent("sessions")
let previewFile = base.appendingPathComponent("preview")
let settingsFile = base.appendingPathComponent("settings.json")
let lockPath = base.appendingPathComponent("lock").path

enum Light: String, Codable, CaseIterable {
    case auto, external, builtin, both
    var target: led_target {
        switch self { case .auto: LED_AUTO; case .external: LED_EXTERNAL; case .builtin: LED_BUILTIN; case .both: LED_BOTH }
    }
}

enum Pattern: String, Codable, CaseIterable {
    case slow, double, rapid, steady, none

    func mode(at time: Double) -> String {
        switch self {
        case .slow: return time.truncatingRemainder(dividingBy: 2) < 0.7 ? "On" : "Off"
        case .double:
            let t = time.truncatingRemainder(dividingBy: 1.8)
            return t < 0.15 || (t >= 0.3 && t < 0.45) ? "On" : "Off"
        case .rapid: return time.truncatingRemainder(dividingBy: 0.4) < 0.2 ? "On" : "Off"
        case .steady: return "On"
        case .none: return "Auto"
        }
    }
}

struct Settings: Codable, Equatable {
    var enabled = true
    var light = Light.auto
    var working = Pattern.slow
    var asking = Pattern.double
    var done = Pattern.double
    var doneSeconds = 60.0
    var island = true

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        enabled = get(.enabled, enabled); light = get(.light, light)
        working = get(.working, working); asking = get(.asking, asking)
        done = get(.done, done); doneSeconds = get(.doneSeconds, doneSeconds)
        island = get(.island, island)
    }

    static func load() -> Settings {
        (try? Data(contentsOf: settingsFile)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }
    func save() {
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(self).write(to: settingsFile, options: .atomic)
    }
    func pattern(for state: State) -> Pattern {
        switch state { case .working: working; case .asking: asking; case .done: done }
    }
}

enum State: String { case working, asking, done }

func age(_ file: URL) -> TimeInterval? {
    ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date)
        .map { Date().timeIntervalSince($0) }
}

private func lines(_ file: URL) -> [String] {
    ((try? String(contentsOf: file, encoding: .utf8)) ?? "").components(separatedBy: "\n")
}

struct Place: Equatable {
    var app: String
    var link: String?
    var folder: String?

    fileprivate init?(_ parts: [String]) {
        guard parts.count > 1, !parts[1].isEmpty else { return nil }
        app = parts[1]
        guard parts.count > 3 else { return }
        let words = parts[2].components(separatedBy: " ")
        guard words.count == 2, words[1].range(of: "^[A-Za-z0-9_-]{8,80}$", options: .regularExpression) != nil else { return }
        if words[0] == "desktop" {
            link = "claude://code/continue?session=\(words[1])"
        } else if words[0] == "vscode" {
            link = "vscode://anthropic.claude-code/open?session=\(words[1])"
            if parts[3].hasPrefix("/") { folder = parts[3] }
        }
    }
}

func sessionPlace(_ state: State?, _ settings: Settings) -> Place? {
    let known = sessionFiles().compactMap { file -> (place: Place, matches: Bool, age: TimeInterval)? in
        guard let place = Place(lines(file)), let age = age(file) else { return nil }
        return (place, readState(file, settings) == state, age)
    }
    return known.min { $0.matches != $1.matches ? $0.matches : $0.age < $1.age }?.place
}

func clearFinished(_ place: Place?, _ settings: Settings) {
    try? FileManager.default.removeItem(at: previewFile)
    for file in sessionFiles() where readState(file, settings) == .done {
        let other = Place(lines(file))
        if place == nil || other == nil || other == place { try? FileManager.default.removeItem(at: file) }
    }
}

enum Phase: String { case working, asking, done, waiting }

struct Record {
    let phase: Phase
    let resume: Phase?
    let asker: String

    init?(_ file: URL) {
        let parts = lines(file)
        guard let phase = Phase(rawValue: parts[0]) else { return nil }
        self.phase = phase
        resume = parts.count > 4 ? Phase(rawValue: parts[4]) : nil
        asker = parts.count > 5 ? parts[5] : ""
    }
}

let silenceLimit = 20.0 * 60
let resumeGrace = 10.0

func readState(_ file: URL, _ settings: Settings) -> State? {
    guard let record = Record(file), let age = age(file) else { return nil }
    let busy = runningSubagents(file.lastPathComponent) > 0
    switch record.phase {
    case .working: return busy || age < silenceLimit ? .working : nil
    case .asking: return age < 60 * 60 ? .asking : nil
    case .done: return age < settings.doneSeconds ? .done : nil
    case .waiting:
        if busy || age < resumeGrace { return .working }
        return age < resumeGrace + settings.doneSeconds ? .done : nil
    }
}

let subagents = base.appendingPathComponent("subagents")

func subagentFile(_ session: String, _ agent: String) -> URL {
    subagents.appendingPathComponent(session).appendingPathComponent(agent)
}

func runningSubagents(_ session: String) -> Int {
    let folder = subagents.appendingPathComponent(session)
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    return files.filter { (age($0) ?? .infinity) < silenceLimit }.count
}

func forgetSubagents(_ session: String) {
    try? FileManager.default.removeItem(at: subagents.appendingPathComponent(session))
}

func workingSubagents(_ settings: Settings) -> Int {
    sessionFiles().filter { readState($0, settings) == .working }
        .map { runningSubagents($0.lastPathComponent) }.reduce(0, +)
}

func sessionFiles() -> [URL] {
    (try? FileManager.default.contentsOfDirectory(at: sessions, includingPropertiesForKeys: nil,
                                                  options: .skipsHiddenFiles)) ?? []
}

func sessionState(_ settings: Settings) -> State? {
    let states = Set(sessionFiles().compactMap { readState($0, settings) })
    return [.asking, .done, .working].first(where: states.contains)
}

func previewState() -> State? {
    guard let age = age(previewFile), age < 5 else { return nil }
    return (try? String(contentsOf: previewFile, encoding: .utf8)).flatMap(State.init)
}

func signal(_ settings: Settings) -> State? {
    previewState() ?? (settings.enabled ? sessionState(settings) : nil)
}

func forgetSessions() {
    for file in sessionFiles() + [previewFile, subagents] { try? FileManager.default.removeItem(at: file) }
}

func takeLock() -> Int32? {
    let fd = open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard fd >= 0 else { return nil }
    if flock(fd, LOCK_EX | LOCK_NB) == 0 { return fd }
    close(fd)
    return nil
}

func preview(_ state: State, program: String) {
    try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    try? Data(state.rawValue.utf8).write(to: previewFile, options: .atomic)
    startDaemonIfNeeded(program: program)
}

func startDaemonIfNeeded(program: String) {
    guard signal(Settings.load()) != nil, let fd = takeLock() else { return }
    close(fd)
    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    for descriptor in Int32(0)...2 {
        posix_spawn_file_actions_addopen(&actions, descriptor, "/dev/null", O_RDWR, 0)
    }
    var arguments: [UnsafeMutablePointer<CChar>?] = [strdup(program), strdup("daemon"), nil]
    var pid: pid_t = 0
    posix_spawn(&pid, program, &actions, &attributes, &arguments, environ)
    arguments.forEach { free($0) }
}

enum Connection: String {
    case builtIn = "Built in"
    case usb = "USB"
    case bluetooth = "Bluetooth"
    case other = "Other connection"

    init(transport: String) {
        if transport.hasPrefix("Bluetooth") { self = .bluetooth }
        else if transport == "USB" { self = .usb }
        else { self = .other }
    }
}

struct Keyboard: Hashable {
    let name: String
    let connection: Connection
}

func connectedKeyboards() -> [Keyboard] {
    String(cString: led_names()).split(separator: "\n").map { line in
        let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
        let name = parts[0].trimmingCharacters(in: .whitespaces)
        return Keyboard(name: name, connection: parts.count == 2 ? Connection(transport: String(parts[1])) : .builtIn)
    }
}
