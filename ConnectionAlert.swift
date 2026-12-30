import AppKit

@MainActor
enum ConnectionAlert {
    static var connect: NSAlert {
        let alert = make("Connect Capslight to Claude Code?", """
            Claude Code will tell Capslight when it works, finishes or needs you. Capslight does not store your prompts or answers.

            Capslight adds the hooks below to ~/.claude/settings.json. It saves a backup first and keeps your other settings.
            """, buttons: ["Connect", "Cancel"])
        alert.accessoryView = changes
        return alert
    }

    static var disconnect: NSAlert {
        make("Disconnect Capslight from Claude Code?", """
            Capslight will stop showing signals. It removes only its own hooks from ~/.claude/settings.json and saves a backup first.
            """, buttons: ["Disconnect", "Cancel"])
    }

    static var move: NSAlert {
        make("Move Capslight to Applications first", """
            Quit Capslight, drag it to the Applications folder, and open it there. Then connect it to Claude Code.
            """, buttons: ["OK"])
    }

    static func failed(_ error: Error) -> NSAlert {
        let alert = make("Capslight could not change the connection", error.localizedDescription, buttons: ["OK"])
        alert.alertStyle = .warning
        return alert
    }

    private static func make(_ title: String, _ text: String, buttons: [String]) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        buttons.forEach { alert.addButton(withTitle: $0) }
        return alert
    }

    private static var changes: NSView {
        let events = ClaudeCode.events.map { event in
            event.matcher.map { "\(event.name) (\($0))" } ?? event.name
        }
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 300, height: 130)
        scroll.borderType = .bezelBorder
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
            view.string = "Events:\n" + events.joined(separator: "\n") + "\n\nCommand for each event:\n" + ClaudeCode.command
        }
        return scroll
    }
}
