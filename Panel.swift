import Combine
import ServiceManagement
import SwiftUI

@MainActor
final class Model: ObservableObject {
    @Published var settings = Settings.load() {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            startDaemonIfNeeded(program: helper)
            if settings.light != oldValue.light { updateKeyboards() }
        }
    }
    @Published var state: State?
    @Published var display: State?
    @Published var subagentCount = 0
    @Published var keyboards: [Keyboard] = []
    @Published var capsPulseRunning = false
    @Published var opensAtLogin = SMAppService.mainApp.status == .enabled
    @Published var problem: String?
    @Published var isConnected = ClaudeCode.isConnected
    let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/capslight").path
    private var timer: Timer?

    init() {
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateState() }
        }
    }

    func updateState() {
        let latest = sessionState(settings)
        if latest != state { state = latest }
        let next = previewState() ?? latest
        if next != display { display = next }
        let count = workingSubagents(settings)
        if count != subagentCount { subagentCount = count }
    }

    func update() {
        updateState()
        let saved = Settings.load()
        if saved != settings { settings = saved }
        updateKeyboards()
        isConnected = ClaudeCode.isConnected
        capsPulseRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "local.caps-pulse").isEmpty
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private var isInApplications: Bool {
        let folder = Bundle.main.bundleURL.deletingLastPathComponent().path
        return ["/Applications", NSHomeDirectory() + "/Applications"].contains(folder)
    }

    func offerConnectionOnce() {
        let key = "offeredConnection"
        guard !isConnected, !UserDefaults.standard.bool(forKey: key) else { return }
        if isInApplications { UserDefaults.standard.set(true, forKey: key) }
        connect()
    }

    func connect() {
        guard isInApplications else {
            show(ConnectionAlert.move)
            return
        }
        guard show(ConnectionAlert.connect) else { return }
        change { try ClaudeCode.connect(program: helper) }
    }

    func disconnect() {
        guard show(ConnectionAlert.disconnect) else { return }
        change {
            try ClaudeCode.disconnect()
            forgetSessions()
        }
    }

    private func change(_ action: () throws -> Void) {
        do { try action() } catch { show(ConnectionAlert.failed(error)) }
        update()
    }

    @discardableResult
    private func show(_ alert: NSAlert) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    func updateKeyboards() {
        led_refresh(settings.light.target, false)
        keyboards = connectedKeyboards()
    }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = nil
        } catch { problem = "macOS didn’t allow that: \(error.localizedDescription)" }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    var icon: String {
        guard settings.enabled else { return "capslock" }
        return switch state {
        case .working: "capslock.fill"
        case .asking: "exclamationmark.circle.fill"
        case .done: "checkmark.circle.fill"
        case nil: "capslock"
        }
    }

    var status: String {
        guard isConnected else { return "Not connected" }
        guard settings.enabled else { return "Light is turned off" }
        return switch state {
        case .working: subagentCount == 0 ? "Claude is working" : "Working, \(subagentCount) \(subagentCount == 1 ? "subagent" : "subagents")"
        case .asking: "Claude needs you"
        case .done: "Claude has finished"
        case nil: "Nothing running"
        }
    }

    var sharesBuiltInLight: Bool { capsPulseRunning && keyboards.contains { $0.connection == .builtIn } }
}

struct BluetoothSymbol: Shape {
    func path(in rect: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)] = [(0, 0.27), (1, 0.73), (0.5, 1), (0.5, 0), (1, 0.27), (0, 0.73)]
        var path = Path()
        path.addLines(points.map { CGPoint(x: rect.minX + $0.0 * rect.width, y: rect.minY + $0.1 * rect.height) })
        return path
    }
}

struct ConnectionIcon: View {
    let connection: Connection

    var body: some View {
        switch connection {
        case .bluetooth:
            BluetoothSymbol()
                .stroke(style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                .frame(width: 6.5, height: 12)
        case .usb: Image(systemName: "cable.connector").font(.system(size: 14))
        case .builtIn: Image(systemName: "laptopcomputer").font(.caption)
        case .other: Image(systemName: "keyboard").font(.caption)
        }
    }
}

struct Panel: View {
    @ObservedObject var model: Model
    private let refresh = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: model.icon).font(.title2).frame(width: 24)
                Text(model.status).font(.headline)
                Spacer()
                Toggle("Light", isOn: $model.settings.enabled).labelsHidden().toggleStyle(.switch)
            }
            if !model.isConnected {
                VStack(alignment: .leading, spacing: 8) {
                    note("Capslight can’t show signals until you connect it to Claude Code.")
                    Button("Connect to Claude Code…", action: model.connect).buttonStyle(.borderedProminent)
                }
            }
            Divider()
            row("Keyboard") {
                Picker("Keyboard", selection: $model.settings.light) {
                    Text("Automatic").tag(Light.auto)
                    Text("External only").tag(Light.external)
                    Text("MacBook only").tag(Light.builtin)
                    Text("Both").tag(Light.both)
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                if model.keyboards.isEmpty { note("No matching keyboard connected") }
                ForEach(model.keyboards, id: \.self) { keyboard in
                    HStack(spacing: 6) {
                        ConnectionIcon(connection: keyboard.connection)
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 14)
                        note(keyboard.name)
                    }
                    .help(keyboard.connection.rawValue)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(keyboard.name), \(keyboard.connection.rawValue)")
                }
            }
            if model.sharesBuiltInLight {
                note("Caps Pulse is also controlling the MacBook’s light. Quit it to avoid mixed signals.")
            }
            Divider()
            signalRow("Working", .working, $model.settings.working)
            signalRow("Needs you", .asking, $model.settings.asking)
            signalRow("Finished", .done, $model.settings.done)
            row("Show finished for") {
                Picker("Show finished for", selection: $model.settings.doneSeconds) {
                    Text("15 seconds").tag(15.0)
                    Text("1 minute").tag(60.0)
                    Text("5 minutes").tag(300.0)
                }
            }
            Divider()
            row("Island with mascot") {
                Toggle("Island with mascot", isOn: $model.settings.island).toggleStyle(.switch).controlSize(.small)
            }
            Toggle("Open at login", isOn: Binding(get: { model.opensAtLogin }, set: model.setOpensAtLogin))
            if let problem = model.problem { note(problem) }
            if model.isConnected {
                VStack(alignment: .leading, spacing: 4) {
                    row("Connected to Claude Code") { Button("Disconnect…", action: model.disconnect) }
                    note("Disconnect before you delete Capslight.")
                }
            }
            HStack {
                Button("Clear light") { forgetSessions(); model.update() }
                    .help("Use this if the light is stuck")
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .help("The light keeps working without this menu, but the island doesn’t")
            }
        }
        .padding(14)
        .frame(width: 310)
        .onAppear { model.update() }
        .onReceive(refresh) { _ in if NSApp.keyWindow != nil { model.update() } }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func row<Control: View>(_ title: String, @ViewBuilder _ control: () -> Control) -> some View {
        HStack {
            Text(title)
            Spacer()
            control().labelsHidden().fixedSize()
        }
    }

    private func signalRow(_ title: String, _ state: State, _ choice: Binding<Pattern>) -> some View {
        row(title) {
            HStack(spacing: 6) {
                Picker(title, selection: choice) {
                    Text("Slow blink").tag(Pattern.slow)
                    Text("Double blink").tag(Pattern.double)
                    Text("Rapid blink").tag(Pattern.rapid)
                    Text("Steady").tag(Pattern.steady)
                    Text("None").tag(Pattern.none)
                }
                Button { preview(state, program: model.helper) } label: { Image(systemName: "play.fill") }
                    .help("Show this for 5 seconds")
                    .accessibilityLabel("Preview \(title)")
            }
        }
    }
}
