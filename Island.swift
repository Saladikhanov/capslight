import Combine
import SwiftUI

struct Notch: Equatable {
    var width: CGFloat = 0
    var height: CGFloat = 32

    init(width: CGFloat, height: CGFloat) { self.width = width; self.height = height }
    init(_ screen: NSScreen) {
        guard screen.safeAreaInsets.top > 0,
              let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return }
        width = screen.frame.width - left.width - right.width
        height = screen.safeAreaInsets.top
    }
}

enum IslandSize { case hidden, small, large }

@MainActor
final class IslandModel: ObservableObject {
    @Published var size = IslandSize.hidden
    @Published var state = State.working
    @Published var notch = Notch(width: 0, height: 32)
    @Published var started: Date?
    @Published var ended: Date?
    @Published var appName: String?
    @Published var subagentCount = 0
    var showsCount: Bool { state == .working && subagentCount > 0 }
}

struct IslandShape: Shape {
    var ear: CGFloat
    var corner: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(ear, corner) }
        set { ear = newValue.first; corner = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let ear = min(ear, r.height / 2), corner = min(corner, r.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX - ear, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + ear), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - corner))
        p.addQuadCurve(to: CGPoint(x: r.minX + corner, y: r.maxY), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - corner, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY - corner), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + ear))
        p.addQuadCurve(to: CGPoint(x: r.maxX + ear, y: r.minY), control: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct IslandView: View {
    @ObservedObject var model: IslandModel
    var frozenAt: Double?
    static let canvas = CGSize(width: 480, height: 150)

    private var notch: Notch { model.notch }
    private var island: CGSize { Self.size(model.size, notch, showsCount: model.showsCount) }
    static func size(_ size: IslandSize, _ notch: Notch, showsCount: Bool) -> CGSize {
        switch size {
        case .hidden: CGSize(width: max(notch.width, 60), height: notch.width > 0 ? notch.height : 0)
        case .small: CGSize(width: max(notch.width + 116, 150) + (showsCount ? 48 : 0), height: notch.height)
        case .large: CGSize(width: max(notch.width + 130, 320), height: notch.height + 66)
        }
    }

    var body: some View {
        let large = model.size == .large
        let mascotHeight: CGFloat = large ? 50 : 22
        let mascotWidth = mascotHeight * Mascot.aspect
        ZStack(alignment: .topLeading) {
            IslandShape(ear: 6, corner: large ? 26 : 12).fill(.black)
            Mascot(state: model.state, frozenAt: frozenAt)
                .frame(width: mascotWidth, height: mascotHeight)
                .offset(x: large ? 22 : 16, y: large ? notch.height + 4 : (notch.height - mascotHeight) / 2)
                .opacity(model.size == .hidden ? 0 : 1)
            if large {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    subtitle.font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                }
                .offset(x: 22 + mascotWidth + 14, y: notch.height + 12)
                .transition(.opacity)
            }
            if model.size == .small, model.showsCount {
                Text(model.subagentCount > 99 ? "99+" : "\(model.subagentCount)")
                    .font(.system(size: 11, weight: .bold)).monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .frame(minWidth: 18, minHeight: 18)
                    .padding(.horizontal, model.subagentCount > 9 ? 4 : 0)
                    .background(Color(red: 0.85, green: 0.47, blue: 0.34).opacity(0.55), in: Capsule())
                    .fixedSize()
                    .offset(x: 16 + mascotWidth + 5, y: (notch.height - 18) / 2)
                    .transition(.scale.combined(with: .opacity))
            }
            if model.size == .small {
                corner
                    .frame(width: 46, height: notch.height)
                    .offset(x: island.width - 54)
                    .transition(.opacity)
            }
        }
        .frame(width: island.width, height: island.height, alignment: .topLeading)
        .frame(width: Self.canvas.width, height: Self.canvas.height, alignment: .top)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }

    @ViewBuilder private var corner: some View {
        switch model.state {
        case .working:
            if let started = model.started {
                Text(timerInterval: started...Date.distantFuture, countsDown: false)
                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
            }
        case .done: Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.green)
        case .asking: Image(systemName: "exclamationmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.orange)
        }
    }

    private var title: String {
        switch model.state {
        case .working: "Claude is working"
        case .asking: "Claude needs you"
        case .done: "Claude has finished"
        }
    }

    private var subtitle: Text {
        if model.state == .done, let started = model.started, let ended = model.ended {
            let seconds = max(0, Int(ended.timeIntervalSince(started)))
            return Text(seconds < 60 ? "Took \(seconds) s" : "Took \(seconds / 60) min \(seconds % 60) s")
        }
        return Text(model.appName.map { "Click to open \($0)" } ?? "Waiting for your answer")
    }
}

final class ClickPanel: NSPanel {
    final class Area: NSView {
        var clicked: (() -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) {
            if bounds.contains(convert(event.locationInWindow, from: nil)) { clicked?() }
        }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .button }
        override func accessibilityLabel() -> String? { "Open the app where Claude is running" }
        override func accessibilityPerformPress() -> Bool { clicked?(); return true }
    }
    let area = Area()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = NSColor(white: 0, alpha: 0.02)
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = false
        contentView = area
    }
}

func isOpenInCode(_ folder: String) -> Bool {
    let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Code/User/globalStorage/storage.json")
    guard let data = try? Data(contentsOf: file),
          let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let state = json["windowsState"] as? [String: Any] else { return false }
    let windows = (state["openedWindows"] as? [[String: Any]] ?? []) + [state["lastActiveWindow"] as? [String: Any] ?? [:]]
    let wanted = URL(fileURLWithPath: folder).standardizedFileURL.path
    return windows.contains { ($0["folder"] as? String).flatMap(URL.init(string:))?.standardizedFileURL.path == wanted }
}

@MainActor
final class Island {
    let model = IslandModel()
    private let panel: NSPanel
    let clicks = ClickPanel()
    private let source: Model
    private var watching: Set<AnyCancellable> = []
    private var shown: State?
    private var pending: Task<Void, Never>?

    init(_ source: Model) {
        self.source = source
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: IslandView.canvas),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: IslandView(model: model))
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host
        clicks.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
        clicks.collectionBehavior = panel.collectionBehavior
        clicks.area.clicked = { [weak self] in self?.openApp() }

        source.$display.combineLatest(source.$settings.map(\.island))
            .map { $1 ? $0 : nil }
            .removeDuplicates()
            .sink { [weak self] in self?.show($0) }
            .store(in: &watching)
        source.$subagentCount.removeDuplicates()
            .sink { [weak self] count in
                guard let self else { return }
                withAnimation(.spring(response: 0.42, dampingFraction: 0.74)) { self.model.subagentCount = count }
                self.placeClicks()
            }
            .store(in: &watching)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.place() }
            .store(in: &watching)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] _ in self?.place() }
            .store(in: &watching)
    }

    private func place() {
        guard shown != nil, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let notch = Notch(screen)
        if notch != model.notch { model.notch = notch }
        panel.setFrame(NSRect(x: screen.frame.midX - IslandView.canvas.width / 2,
                              y: screen.frame.maxY - IslandView.canvas.height,
                              width: IslandView.canvas.width, height: IslandView.canvas.height), display: true)
        placeClicks()
    }

    private func placeClicks() {
        guard model.size != .hidden else { clicks.orderOut(nil); return }
        let size = IslandView.size(model.size, model.notch, showsCount: model.showsCount), top = panel.frame.maxY
        clicks.setFrame(NSRect(x: panel.frame.midX - size.width / 2, y: top - size.height,
                               width: size.width, height: size.height), display: true)
        clicks.orderFrontRegardless()
    }

    func app(_ place: Place? = nil) -> NSRunningApplication? {
        guard let name = (place ?? sessionPlace(shown, source.settings))?.app else { return nil }
        return NSWorkspace.shared.runningApplications.first {
            $0.activationPolicy == .regular && ($0.bundleURL?.path == name || $0.bundleIdentifier == name)
        }
    }

    private func openApp() {
        let place = sessionPlace(shown, source.settings), url = app(place)?.bundleURL
        if shown == .done {
            clearFinished(place, source.settings)
            source.updateState()
        } else if shown == .asking {
            resize(.small)
        }
        guard let place, let url else { return }
        Task { await open(place, url) }
    }

    var open: (Place, URL) async -> Void = { place, app in
        let how = NSWorkspace.OpenConfiguration()
        how.activates = true
        guard let link = place.link.flatMap(URL.init(string:)) else {
            _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: how)
            return
        }
        if let folder = place.folder, isOpenInCode(folder) {
            _ = try? await NSWorkspace.shared.open([URL(fileURLWithPath: folder)], withApplicationAt: app, configuration: how)
            try? await Task.sleep(for: .seconds(0.5))
        }
        _ = try? await NSWorkspace.shared.open([link], withApplicationAt: app, configuration: how)
    }

    private func show(_ state: State?) {
        let before = shown
        shown = state
        pending?.cancel()
        guard let state else {
            resize(.hidden)
            pending = Task { [panel] in
                try? await Task.sleep(for: .seconds(0.6))
                if !Task.isCancelled { panel.orderOut(nil) }
            }
            return
        }
        if state == .working, before == nil || before == .done { model.started = Date(); model.ended = nil }
        if state == .asking, before == nil || before == .done { model.started = nil }
        if state == .done {
            if before == nil { model.started = nil }
            model.ended = Date()
        }
        place()
        panel.orderFrontRegardless()
        model.state = state
        model.appName = app()?.bundleURL?.deletingPathExtension().lastPathComponent
        resize(state == .working ? .small : .large)
        if state == .done {
            pending = Task { [weak self] in
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled { self?.resize(.small) }
            }
        }
    }

    private func resize(_ size: IslandSize) {
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(calm ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.74)) {
            model.size = size
        }
        placeClicks()
    }
}
