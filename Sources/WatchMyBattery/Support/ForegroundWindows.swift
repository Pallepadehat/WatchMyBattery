import AppKit

/// WatchMyBattery lives in the menu bar, but steps forward (a Dock icon, focus) while one of its own windows is open:
/// Settings, the welcome tour, What's New. It steps back once the last of them closes.
enum ForegroundWindows {
    /// Brings the app forward, with `window` in front, even if another app is.
    static func present(_ window: NSWindow) {
        // An accessory app has to step forward for its window to take focus.
        NSApp.setActivationPolicy(.regular)
        // macOS 14's polite activate() can be refused while another app is in front. orderFrontRegardless puts the
        // window on top even then, so it's never hidden behind other windows.
        NSApp.activate()
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }

    /// Call as `window` closes: back to living only in the menu bar, unless another of the app's windows is still open.
    static func windowWillClose(_ window: NSWindow) {
        let othersOpen = NSApp.windows.contains { other in
            other !== window && other.isVisible && (other is CardWindow || other.styleMask.contains(.titled))
        }
        if !othersOpen { NSApp.setActivationPolicy(.accessory) }
    }
}
