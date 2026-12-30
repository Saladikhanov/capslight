import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    private var island: Island?
    func applicationDidFinishLaunching(_ notification: Notification) {
        island = Island(model)
        DispatchQueue.main.async { [model] in model.offerConnectionOnce() }
    }
}

@main
struct CapslightApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            Panel(model: delegate.model)
        } label: {
            MenuIcon(model: delegate.model)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuIcon: View {
    @ObservedObject var model: Model
    var body: some View {
        Image(systemName: model.icon).accessibilityLabel("Capslight: \(model.status)")
    }
}
