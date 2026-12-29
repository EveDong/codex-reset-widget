import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let controller = Controller()
    app.delegate = controller
    withExtendedLifetime(controller) { app.run() }
}
