// Insight Touch Bar

import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        TouchBarController.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        TouchBarController.shared.stop()
    }
}

let bundleID = Bundle.main.bundleIdentifier ?? "marketing.insight360.touchbar"
if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).count > 1 {
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    signal(SIGPIPE, SIG_IGN) // o codex pode fechar o pipe no meio da pergunta
    signal(SIGTERM, SIG_IGN)
    let sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    sigterm.setEventHandler { NSApp.terminate(nil) }
    sigterm.resume()
    withExtendedLifetime((delegate, sigterm)) { app.run() }
}
