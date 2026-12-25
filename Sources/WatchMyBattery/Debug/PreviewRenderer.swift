#if DEBUG
    import AppKit
    import BatteryKit
    import SwiftUI

    /// Renders the panel and menu bar icons to PNG files, for checking the
    /// design without clicking around: `WatchMyBattery --render-previews <folder>`.
    ///
    /// Each part of the app has its own extension: the panel (`+Panel`), the menu bar and the AirPods card
    /// (`+MenuBar`), and the windows (`+Windows`).
    enum PreviewRenderer {
        /// Both appearances, dark first, the order every preview is drawn in.
        static let schemes: [ColorScheme] = [.dark, .light]

        static func runIfRequested() {
            guard let path = LaunchOptions.value(after: "--render-previews") else { return }
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // `--stats-only`: just Settings › Stats and the sidebar, quicker while working on them.
            if LaunchOptions.contains("--stats-only") {
                renderStats(to: folder)
            } else if LaunchOptions.contains("--panels-only") {
                // `--panels-only`: just the panel, in every state.
                renderPanels(to: folder)
            } else if LaunchOptions.contains("--setup-only") {
                // `--setup-only`: the setup, What's New, and Settings with some features off.
                renderOnboarding(to: folder)
                renderFeatures(to: folder)
                renderWhatsNew(to: folder)
            } else if LaunchOptions.contains("--vitals-only") {
                // `--vitals-only`: just Stats › Health and its pages, the longevity ones among them.
                renderVitals(to: folder)
            } else {
                render(to: folder)
            }
            exit(0)
        }

        private static func render(to folder: URL) {
            renderStats(to: folder)
            renderOnboarding(to: folder)
            renderWhatsNew(to: folder)
            renderVitals(to: folder)
            renderRulesAndWeek(to: folder)
            renderPanels(to: folder)
            renderAccessoryCards(to: folder)
            renderMenuBarIcons(to: folder)
            renderMotions(to: folder)
        }

        // MARK: - Shared helpers

        /// A model with its history in memory: previews must never open (or move) the real history.
        static func makeModel() -> AppModel {
            AppModel(settings: previewSettings(), history: HistoryRecorder(storeURL: nil, legacyFileURL: nil))
        }

        /// Settings kept apart from the real app's, so rendering previews never changes them.
        static func previewSettings() -> AppSettings {
            let defaults = UserDefaults(suiteName: "WatchMyBattery.previews")!
            defaults.removePersistentDomain(forName: "WatchMyBattery.previews")
            return AppSettings(defaults: defaults)
        }

        /// "dark" or "light", for file names.
        static func suffix(_ scheme: ColorScheme) -> String {
            scheme == .dark ? "dark" : "light"
        }

        static func save(_ view: some View, to url: URL) {
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            // The renderer hands back an HDR image; flatten it to plain sRGB so it looks right anywhere.
            guard let image = renderer.cgImage,
                let context = CGContext(
                    data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            guard let flattened = context.makeImage(),
                let png = NSBitmapImageRep(cgImage: flattened).representation(using: .png, properties: [:])
            else { return }
            try? png.write(to: url)
        }

        /// Draws `view` through AppKit in an offscreen window, which (unlike ImageRenderer) includes scroll views,
        /// scrolling the first one by `scrolledBy` points.
        static func saveInWindow(_ view: some View, scheme: ColorScheme, scrolledBy offset: CGFloat, to url: URL) {
            let hosting = NSHostingView(rootView: view)
            hosting.frame = CGRect(origin: .zero, size: hosting.fittingSize)
            let window = NSWindow(contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            if let scrollView = firstScrollView(in: hosting) {
                scrollView.contentView.scroll(to: CGPoint(x: 0, y: offset))
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
            // A turn of the run loop, so SwiftUI hears about the scroll (and fades the top edge) before drawing.
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            hosting.layoutSubtreeIfNeeded()
            guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        }

        private static func firstScrollView(in view: NSView) -> NSScrollView? {
            if let scrollView = view as? NSScrollView { return scrollView }
            return view.subviews.lazy.compactMap(firstScrollView(in:)).first
        }
    }

    extension View {
        /// On the blue-violet gradient the panel and the AirPods card are shown against, with room around them.
        func previewBackdrop() -> some View {
            padding(30)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.1, green: 0.2, blue: 0.75), Color(red: 0.25, green: 0.1, blue: 0.55)],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                )
        }
    }
#endif
