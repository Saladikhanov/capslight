import Foundation

let program = Bundle.main.executablePath ?? CommandLine.arguments[0]
func unplugged() -> Bool {
    environment["CAPSLIGHT_DIR"] != nil
        && FileManager.default.fileExists(atPath: base.appendingPathComponent("unplugged").path)
}

func hostApp() -> String {
    var pid = getppid(), found: String?
    for _ in 0..<40 where pid > 1 {
        var buffer = [CChar](repeating: 0, count: 4096)
        if proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 {
            let path = String(cString: buffer)
            if let end = path.range(of: ".app/") { found = String(path[..<end.lowerBound]) + ".app" }
        }
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0 else { break }
        pid = info.kp_eproc.e_ppid
    }
    return found ?? environment["__CFBundleIdentifier"] ?? ""
}

func sessionLink(_ id: String, app: String) -> String {
    switch environment["CLAUDE_CODE_ENTRYPOINT"] {
    case "claude-desktop": environment["CLAUDE_CODE_HOST_SESSION_ID"].map { "desktop \($0)" } ?? ""
    case "claude-vscode" where app.hasSuffix("/Visual Studio Code.app"): "vscode \(id)"
    default: ""
    }
}

func handleHook() {
    let input = FileHandle.standardInput.readDataToEndOfFile()
    guard let json = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
          let event = json["hook_event_name"] as? String,
          let session = safeName(json["session_id"]) else { return }
    let agent = safeName(json["agent_id"])
    let file = sessions.appendingPathComponent(session)
    let app = hostApp()
    let folder = environment["CLAUDE_PROJECT_DIR"] ?? json["cwd"] as? String ?? ""

    try? FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    let lock = open(base.appendingPathComponent("hook.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    if lock >= 0 { flock(lock, LOCK_EX) }
    defer { if lock >= 0 { close(lock) } }

    let record = Record(file)
    let current = record?.phase

    func write(_ phase: Phase, resume: Phase? = nil, asker: String = "") {
        let text = [phase.rawValue, app, sessionLink(session, app: app), folder, resume?.rawValue ?? "", asker]
        try? Data(text.joined(separator: "\n").utf8).write(to: file, options: .atomic)
    }
    func keepAlive() { touch(file) }
    func answered(by asker: String) -> Bool { current == .asking && record?.asker == asker }

    switch event {
    case "UserPromptSubmit":
        write(.working)
    case "PostToolUse", "PostToolUseFailure":
        if let agent {
            touch(subagentFile(session, agent))
            if answered(by: agent) { write(record?.resume ?? .working) } else if current == .working { keepAlive() }
        } else if current != .asking || answered(by: "") {
            write(.working)
        }
    case "PermissionRequest", "PreToolUse":
        let resume = current == .asking ? record?.resume : current
        write(.asking, resume: resume == .waiting ? .waiting : .working, asker: agent ?? "")
    case "SubagentStart":
        guard let agent else { return }
        let marker = subagentFile(session, agent)
        try? FileManager.default.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data().write(to: marker)
        if current == nil { write(.working) } else if current == .working || current == .waiting { keepAlive() }
    case "SubagentStop":
        guard let agent else { return }
        try? FileManager.default.removeItem(at: subagentFile(session, agent))
        if answered(by: agent) { write(record?.resume ?? .working) } else if current == .working || current == .waiting { keepAlive() }
    case "Stop", "StopFailure":
        if agent != nil { return }
        if let tasks = json["background_tasks"] as? [[String: Any]],
           !tasks.contains(where: { ["subagent", "workflow", "teammate"].contains($0["type"] as? String) }) {
            forgetSubagents(session)
        }
        let next: Phase = runningSubagents(session) > 0 ? .waiting : .done
        if next == .waiting, current == .asking, let asker = record?.asker, !asker.isEmpty {
            write(.asking, resume: .waiting, asker: asker)
        } else {
            write(next)
        }
    case "Interrupt", "SessionEnd":
        try? FileManager.default.removeItem(at: file)
        forgetSubagents(session)
        return
    default: return
    }
    startDaemonIfNeeded(program: program)
}

func safeName(_ value: Any?) -> String? {
    guard let text = value as? String else { return nil }
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
    let name = String(text.unicodeScalars.filter(allowed.contains).map(Character.init).prefix(80))
    return name.isEmpty ? nil : name
}

func touch(_ file: URL) {
    try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
}

nonisolated(unsafe) var stopping: sig_atomic_t = 0

func play() {
    var settings = Settings.load()
    led_refresh(settings.light.target, unplugged())
    defer { led_set("Auto") }
    var state: State?, pattern: Pattern?, started = Date(), shown = ""
    var checked = Date.distantPast, refreshed = Date()
    while stopping == 0 {
        let now = Date()
        if now.timeIntervalSince(checked) >= 0.2 {
            checked = now
            let latest = Settings.load()
            let lightChanged = latest.light != settings.light
            settings = latest
            guard let next = signal(settings) else { return }
            if next != state || settings.pattern(for: next) != pattern {
                state = next; pattern = settings.pattern(for: next); started = now; shown = ""
            }
            if lightChanged || now.timeIntervalSince(refreshed) >= 2 {
                refreshed = now
                led_refresh(settings.light.target, unplugged())
                shown = ""
            }
        }
        if let mode = pattern?.mode(at: now.timeIntervalSince(started)), mode != shown {
            led_set(mode)
            shown = mode
        }
        usleep(40_000)
    }
}

func runDaemon() {
    for number in [SIGTERM, SIGINT, SIGHUP] { signal(number) { _ in stopping = 1 } }
    try? FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    while stopping == 0, let lock = takeLock() {
        play()
        close(lock)
        for file in sessionFiles() where readState(file, Settings.load()) == nil && (age(file) ?? 0) > 60 {
            try? FileManager.default.removeItem(at: file)
            forgetSubagents(file.lastPathComponent)
        }
        if signal(Settings.load()) == nil { return }
    }
}

let arguments = CommandLine.arguments
switch arguments.dropFirst().first {
case "hook": handleHook()
case "daemon": runDaemon()
case "test":
    for (state, label) in [(State.working, "Working"), (.done, "Finished"), (.asking, "Needs you")] {
        print(label + "...")
        preview(state, program: program)
        sleep(5)
    }
case "status":
    let settings = Settings.load()
    for file in sessionFiles() {
        let id = file.lastPathComponent
        print(id, readState(file, settings)?.rawValue ?? "expired", "subagents: \(runningSubagents(id))")
    }
    print("Claude Code:", ClaudeCode.isConnected ? "connected" : "not connected")
    print("signal:", signal(settings)?.rawValue ?? "none", settings.enabled ? "" : "(turned off)")
    led_refresh(settings.light.target, unplugged())
    let names = connectedKeyboards().map { "\($0.name) (\($0.connection.rawValue))" }.joined(separator: ", ")
    print("light: \(settings.light.rawValue) ->", names.isEmpty ? "no keyboard found" : names)
    if let fd = takeLock() { close(fd); print("daemon: not running") } else { print("daemon: running") }
case "off":
    forgetSessions()
    usleep(400_000)
    led_refresh(LED_BOTH, false)
    led_set("Auto")
case "connect", "disconnect":
    do {
        if arguments[1] == "connect" { try ClaudeCode.connect(program: program) } else { try ClaudeCode.disconnect() }
        print("Claude Code:", ClaudeCode.isConnected ? "connected" : "not connected")
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
case "light" where arguments.count == 3 && Light(rawValue: arguments[2]) != nil:
    var settings = Settings.load()
    settings.light = Light(rawValue: arguments[2])!
    settings.save()
default:
    print("usage: capslight connect | disconnect | hook | daemon | test | status | off | light auto|external|builtin|both")
    exit(arguments.count > 1 ? 2 : 0)
}
