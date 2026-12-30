import Foundation

struct ClaudeCodeError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

enum ClaudeCode {
    static let command = #"[ -x "$HOME/.local/bin/capslight" ] && "$HOME/.local/bin/capslight" hook || true"#
    static let events: [(name: String, matcher: String?)] = [
        ("UserPromptSubmit", nil), ("PostToolUse", nil), ("PostToolUseFailure", nil),
        ("PreToolUse", "AskUserQuestion|ExitPlanMode"), ("PermissionRequest", nil),
        ("Stop", nil), ("StopFailure", nil), ("Interrupt", nil), ("SessionEnd", nil),
        ("SubagentStart", nil), ("SubagentStop", nil),
    ]

    private static let files = FileManager.default
    private static let home = environment["CAPSLIGHT_HOME"].map { URL(fileURLWithPath: $0) } ?? files.homeDirectoryForCurrentUser
    private static let link = home.appendingPathComponent(".local/bin/capslight")
    private static let folder = home.appendingPathComponent(".claude")
    private static var settings: URL { folder.appendingPathComponent("settings.json").resolvingSymlinksInPath() }

    static var isConnected: Bool {
        guard files.isExecutableFile(atPath: link.path), let current = try? read() else { return false }
        return hasHooks(current)
    }

    static func connect(program: String) throws {
        guard files.fileExists(atPath: folder.path) else {
            throw ClaudeCodeError("Claude Code was not found. Install it, start it once, then try again.")
        }
        let current = try read()
        let changed = hasHooks(current) ? current : try adding(current)
        try makeLink(to: program)
        if changed != current { try write(changed) }
    }

    static func disconnect() throws {
        let current = try read()
        let changed = try removing(current)
        if changed != current { try write(changed) }
        if ownsLink { try files.removeItem(at: link) }
    }

    private static func isOurs(_ hook: JSON) -> Bool { hook["command"]?.string == command }

    private static func hasHooks(_ settings: JSON) -> Bool {
        events.allSatisfy { event in
            (settings["hooks"]?[event.name]?.items ?? []).contains { group in
                group["matcher"]?.string == event.matcher && (group["hooks"]?.items ?? []).contains(where: isOurs)
            }
        }
    }

    private static func removing(_ settings: JSON) throws -> JSON {
        guard let hooks = settings["hooks"] else { return settings }
        guard let members = hooks.members, members.allSatisfy({ $0.value.items != nil }) else {
            throw ClaudeCodeError("The hooks in \(self.settings.path) have an unknown form. Nothing was changed.")
        }
        let kept = members.compactMap { member -> JSON.Member? in
            let groups = member.value.items ?? []
            let left = groups.compactMap { group -> JSON? in
                guard let entries = group["hooks"]?.items, entries.contains(where: isOurs) else { return group }
                let others = entries.filter { !isOurs($0) }
                guard !others.isEmpty else { return nil }
                var smaller = group
                smaller["hooks"] = .array(others)
                return smaller
            }
            return left.isEmpty && !groups.isEmpty ? nil : JSON.Member(key: member.key, value: .array(left))
        }
        var result = settings
        result["hooks"] = kept.isEmpty && !members.isEmpty ? nil : .object(kept)
        return result
    }

    private static func adding(_ settings: JSON) throws -> JSON {
        var result = try removing(settings)
        var hooks = result["hooks"] ?? .object([])
        for event in events {
            var group = JSON.object([])
            if let matcher = event.matcher { group["matcher"] = JSON(matcher) }
            group["hooks"] = .array([.object([
                .init(key: "type", value: JSON("command")),
                .init(key: "command", value: JSON(command)),
                .init(key: "timeout", value: .scalar("5")),
            ])])
            hooks[event.name] = .array((hooks[event.name]?.items ?? []) + [group])
        }
        result["hooks"] = hooks
        return result
    }

    private static func read() throws -> JSON {
        guard files.fileExists(atPath: settings.path) else { return .object([]) }
        guard let current = JSON(try Data(contentsOf: settings)), current.members != nil else {
            throw ClaudeCodeError("\(settings.path) is not valid JSON. Correct it, then try again. Nothing was changed.")
        }
        return current
    }

    private static func write(_ changed: JSON) throws {
        let target = settings
        let temporary = target.deletingLastPathComponent().appendingPathComponent(".capslight-\(UUID().uuidString)")
        defer { try? files.removeItem(at: temporary) }
        try Data((changed.text() + "\n").utf8).write(to: temporary)
        if files.fileExists(atPath: target.path) {
            try files.copyItem(at: target, to: backup(of: target))
            let mode = try files.attributesOfItem(atPath: target.path)[.posixPermissions]
            try files.setAttributes([.posixPermissions: mode ?? 0o600], ofItemAtPath: temporary.path)
        } else {
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        }
        guard rename(temporary.path, target.path) == 0 else {
            throw ClaudeCodeError("\(target.path) could not be changed: \(String(cString: strerror(errno)))")
        }
    }

    private static func backup(of file: URL) -> URL {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyyMMdd-HHmmss"
        let path = "\(file.path).before-capslight-\(format.string(from: Date()))"
        var candidate = path, number = 2
        while files.fileExists(atPath: candidate) {
            candidate = "\(path)-\(number)"
            number += 1
        }
        return URL(fileURLWithPath: candidate)
    }

    private static var linkTarget: String? { try? files.destinationOfSymbolicLink(atPath: link.path) }
    private static var ownsLink: Bool { linkTarget?.hasSuffix("/Capslight.app/Contents/Helpers/capslight") ?? false }

    private static func makeLink(to program: String) throws {
        if linkTarget == program { return }
        if ownsLink {
            try files.removeItem(at: link)
        } else if linkTarget != nil || files.fileExists(atPath: link.path) {
            throw ClaudeCodeError("Another program already uses \(link.path). Nothing was changed.")
        }
        try files.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createSymbolicLink(atPath: link.path, withDestinationPath: program)
    }
}
