#if DEBUG
    import AppKit
    import BatteryKit
    import SwiftUI

    /// The panel, in each state worth a look, and the made-up history and apps it's shown with.
    extension PreviewRenderer {
        // MARK: - Panel

        /// Each state the panel is drawn in, by name, for the file name (`panel-<name>-dark.png`).
        private static let panelStates: [(String, BatterySnapshot)] = [
            ("discharging", BatterySnapshot(percentage: 64, powerSource: .battery, chargeState: .discharging, timeRemaining: 4 * 3600 + 50 * 60)),
            ("low", BatterySnapshot(percentage: 12, powerSource: .battery, chargeState: .discharging, timeRemaining: 52 * 60)),
            ("charging", BatterySnapshot(percentage: 81, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 35 * 60)),
            ("half", BatterySnapshot(percentage: 41, powerSource: .battery, chargeState: .discharging, timeRemaining: 2 * 3600 + 5 * 60)),
            ("full", BatterySnapshot(percentage: 100, powerSource: .powerAdapter, chargeState: .charged, timeRemaining: nil)),
            // Optimized Battery Charging: on its way to 80%, and held there.
            ("optimized", BatterySnapshot(percentage: 64, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 22 * 60, chargeTarget: 80)),
            ("holding", BatterySnapshot(percentage: 80, powerSource: .powerAdapter, chargeState: .notCharging, timeRemaining: nil, chargeTarget: 80)),
            // 0.2.5: the insights, and the history's ten days.
            ("insights", BatterySnapshot(percentage: 23, powerSource: .battery, chargeState: .discharging, timeRemaining: 70 * 60)),
            ("tendays", BatterySnapshot(percentage: 64, powerSource: .battery, chargeState: .discharging, timeRemaining: 4 * 3600 + 50 * 60)),
            // 0.3.0: held at a charge limit, and a slice's processes with the last sleep.
            (
                "limit",
                BatterySnapshot(
                    percentage: 85, powerSource: .powerAdapter, chargeState: .notCharging, timeRemaining: nil, chargeTarget: 85,
                    targetReason: .chargeLimit)
            ),
            ("care", BatterySnapshot(percentage: 58, powerSource: .battery, chargeState: .discharging, timeRemaining: 3 * 3600 + 40 * 60)),
            // A screen too short for all of it, so the middle scrolls (scrolled a little, to show the fades).
            ("short", BatterySnapshot(percentage: 9, powerSource: .battery, chargeState: .discharging, timeRemaining: 11 * 3600 + 31 * 60)),
            // 0.4.0: why charging is paused or slow, with the charger.
            ("weakcharger", BatterySnapshot(percentage: 47, powerSource: .powerAdapter, chargeState: .notCharging, timeRemaining: nil)),
            ("slowcharger", BatterySnapshot(percentage: 47, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 3 * 3600)),
            ("hot", BatterySnapshot(percentage: 62, powerSource: .powerAdapter, chargeState: .notCharging, timeRemaining: nil)),
            ("nearlyfull", BatterySnapshot(percentage: 97, powerSource: .powerAdapter, chargeState: .notCharging, timeRemaining: nil)),
            // 0.4.4: commands and background programs get slices of their own.
            ("tools", BatterySnapshot(percentage: 58, powerSource: .battery, chargeState: .discharging, timeRemaining: 3 * 3600 + 10 * 60)),
            ("toolsspotlight", BatterySnapshot(percentage: 58, powerSource: .battery, chargeState: .discharging, timeRemaining: 3 * 3600 + 10 * 60)),
            ("toolssystem", BatterySnapshot(percentage: 58, powerSource: .battery, chargeState: .discharging, timeRemaining: 3 * 3600 + 10 * 60)),
            // 0.4.4: a big charger giving the Mac too little, so the battery makes up the rest.
            ("underpowered", BatterySnapshot(percentage: 95, powerSource: .powerAdapter, chargeState: .notCharging, timeRemaining: nil)),
            // 0.4.3: an app's history opened in the last day, and a day picked in the last ten.
            ("historyapp", BatterySnapshot(percentage: 64, powerSource: .battery, chargeState: .discharging, timeRemaining: 4 * 3600 + 50 * 60)),
            ("historyday", BatterySnapshot(percentage: 64, powerSource: .battery, chargeState: .discharging, timeRemaining: 4 * 3600 + 50 * 60)),
            // 0.5.0: the forecast, from a month of history.
            ("forecast", BatterySnapshot(percentage: 71, powerSource: .battery, chargeState: .discharging, timeRemaining: 6 * 3600 + 10 * 60)),
            // 0.6.0: the time left as a range, from a month of history; charging, with where it slows down.
            ("range", BatterySnapshot(percentage: 71, powerSource: .battery, chargeState: .discharging, timeRemaining: 3 * 3600 + 20 * 60)),
            ("chargingslows", BatterySnapshot(percentage: 46, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 80 * 60)),
            (
                "charginglimit",
                BatterySnapshot(
                    percentage: 62, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 40 * 60, chargeTarget: 85,
                    targetReason: .chargeLimit)
            ),
            // 0.8.1: being edited, pared down to the minimum, and rearranged with sections above rows.
            ("editing", BatterySnapshot(percentage: 64, powerSource: .battery, chargeState: .discharging, timeRemaining: 4 * 3600 + 50 * 60)),
            ("minimal", BatterySnapshot(percentage: 64, powerSource: .battery, chargeState: .discharging, timeRemaining: 4 * 3600 + 50 * 60)),
            ("rearranged", BatterySnapshot(percentage: 64, powerSource: .battery, chargeState: .discharging, timeRemaining: 4 * 3600 + 50 * 60)),
        ]

        /// The charger in each 0.4.0 state, what the Mac draws, and what comes in from the charger.
        private static let chargers: [String: (adapter: PowerAdapter, systemWatts: Double, chargerWatts: Double)] = [
            "weakcharger": (PowerAdapter(watts: 30, name: "30W USB-C Power Adapter"), 34, 29),
            "slowcharger": (PowerAdapter(watts: 30, name: "30W USB-C Power Adapter"), 24, 29),
            "hot": (PowerAdapter(watts: 96, name: "96W USB-C Power Adapter"), 14, 14),
            "nearlyfull": (PowerAdapter(watts: 96, name: "96W USB-C Power Adapter"), 9, 9),
            "charging": (PowerAdapter(watts: 70, name: "70W USB-C Power Adapter"), 14, 42),
            "chargingslows": (PowerAdapter(watts: 70, name: "70W USB-C Power Adapter"), 12, 58),
            "charginglimit": (PowerAdapter(watts: 70, name: "70W USB-C Power Adapter"), 12, 40),
            "underpowered": (PowerAdapter(watts: 100, name: "100W USB-C Power Adapter"), 6.6, 4.5),
        ]

        private static let sampleApps: [(path: String, watts: Double)] = [
            ("/Applications/Xcode.app", 2.6),
            ("/System/Applications/Music.app", 1.4),
            ("/Applications/Safari.app", 0.9),
            ("/System/Applications/Messages.app", 0.3),
            ("/System/Applications/Notes.app", 0.1),
        ]

        /// Every panel state, in dark and light, on the gradient it's shown against.
        static func renderPanels(to folder: URL) {
            let apps = sampleApps.enumerated().map { index, sample in
                let icon = NSWorkspace.shared.icon(forFile: sample.path)
                return AppUsage(
                    id: pid_t(1000 + index), name: InstalledApp.name(atPath: sample.path),
                    bundleIdentifier: nil, icon: icon, tint: IconTint.color(of: icon), watts: sample.watts)
            }
            for (name, snapshot) in panelStates {
                for scheme in schemes {
                    let model = panelModel(name, snapshot: snapshot, apps: apps)
                    let view = BatteryPanelView(model: model, close: {})
                        .background(scheme == .dark ? Color(white: 0.16) : Color(white: 0.94))
                        .clipShape(.rect(cornerRadius: 16))
                        .previewBackdrop()
                        .environment(\.colorScheme, scheme)
                    let url = folder.appending(path: "panel-\(name)-\(suffix(scheme)).png")
                    // ImageRenderer can't draw a scroll view, so the capped panel is drawn in a window instead.
                    if model.panelMaxHeight.isFinite {
                        saveInWindow(view, scheme: scheme, scrolledBy: name == "short" ? 120 : 0, to: url)
                    } else {
                        save(view, to: url)
                    }
                }
            }
        }

        /// A model showing the panel state `name`, with its estimates worked out from the history set up for it.
        private static func panelModel(_ name: String, snapshot: BatterySnapshot, apps: [AppUsage]) -> AppModel {
            let model = makeModel()
            model.settings.showsReplaceTip = false
            model.lowPowerMode.preview(isSupported: true)
            let charger = chargers[name]
            model.battery.preview(
                snapshot,
                health: name == "low"
                    ? BatteryHealth(condition: .serviceRecommended, maximumCapacity: 0.74, cycleCount: 1012)
                    : BatteryHealth(condition: .normal, maximumCapacity: 0.88, cycleCount: 564),
                readings: BatteryReadings(
                    temperature: name == "hot" ? 42.3 : name == "charging" ? 36.4 : 29.6, voltage: 12.41,
                    current: snapshot.isCharging ? 2.35 : name == "weakcharger" || name == "underpowered" ? -0.4 : snapshot.isPluggedIn ? 0 : -1.12),
                adapter: charger?.adapter)
            model.chargeLimit.preview(limit: name == "limit" || name == "charginglimit" ? 85 : name == "charging" || name == "chargingslows" ? 100 : 80)
            model.usage.preview(
                apps: Array((name.hasPrefix("tools") ? sampleTools() + apps : apps).prefix(model.settings.maximumApps)),
                systemWatts: charger?.systemWatts ?? 14,
                chargerWatts: charger?.chargerWatts,
                refusal: name == "half" ? QuitRefusal(id: apps[1].id, name: apps[1].name, icon: apps[1].icon) : nil)

            let history = sampleHistory(apps: sampleApps.map(\.path), now: snapshot)
            model.history.preview(history, profile: sampleProfile(history: history))
            if name == "tendays" { model.settings.historyRange = .tenDays }
            HistorySection.previewState = (nil, nil)
            if name == "forecast" || name == "range" {
                let made = PretendHistory.make(days: 30)
                model.history.preview(made.history, profile: made.profile)
            }
            if name == "chargingslows" || name == "charginglimit" { model.history.preview(chargeCurve: PretendHistory.makeChargeCurve()) }
            if name == "historyapp" || name == "historyday" {
                let made = PretendHistory.make(days: 30)
                model.history.preview(made.history, profile: made.profile)
                let calendar = Calendar.current
                let day = calendar.date(byAdding: .day, value: -2, to: calendar.startOfDay(for: Date()))
                if name == "historyday" { model.settings.historyRange = .tenDays }
                HistorySection.previewState = (name == "historyday" ? day : nil, "com.apple.dt.Xcode")
            }
            if name == "insights" { previewInsights(model.insights, history: history) }

            previewAccessories(name, in: model.accessories)
            if name == "short" { model.panelMaxHeight = 560 }
            if name == "short" || name == "care" || name == "limit" { previewSleep(model.sleep, now: Date()) }
            previewProcesses(name, in: model.usage, apps: apps)
            previewLayout(name, in: model)
            // The estimates, from the history just set up.
            model.battery.reestimate()
            return model
        }

        /// The arrangements of 0.8.1's panel states.
        private static func previewLayout(_ name: String, in model: AppModel) {
            switch name {
            case "editing":
                // Drawn in a window, as ImageRenderer can't draw the switches.
                model.panelMaxHeight = 800
                model.isEditingPanel = true
                model.settings.panelLayout.setShows(.voltage, false)
                model.settings.panelLayout.setShows(.sleep, false)
            case "minimal":
                model.settings.panelLayout.apply(.minimal)
            case "rearranged":
                model.accessories.preview(AccessoryMonitor.samples)
                previewSleep(model.sleep, now: Date())
                model.settings.panelLayout = PanelLayout(
                    order: [.sleep, .health, .temperature, .battery, .timeLeft, .accessories, .lowPowerMode, .history],
                    hidden: [.voltage, .chargeLimit])
            default:
                break
            }
        }

        /// The accessories each panel state shows.
        private static func previewAccessories(_ name: String, in accessories: AccessoryMonitor) {
            if name == "discharging" || name == "charging" || name == "short" { accessories.preview(AccessoryMonitor.samples) }
            switch name {
            case "discharging":
                // An iPhone out of reach with a long name: its last reading, from a while ago.
                accessories.preview(
                    AccessoryMonitor.samples.dropLast() + [
                        Accessory(
                            id: "device:iphone", name: "Kim’s iPhone 17 Pro Max", kind: .phone,
                            parts: [.init(role: .single, percentage: 71)], vendorID: 0x004C)
                    ],
                    readDates: ["device:iphone": Date.now.addingTimeInterval(-31 * 60)])
            case "half":
                // A refresh reading the iPad.
                accessories.preview(
                    [
                        Accessory(
                            id: "device:ipad", name: "iPad Air", kind: .tablet,
                            parts: [.init(role: .single, percentage: 38)], vendorID: 0x004C)
                    ],
                    readDates: ["device:ipad": Date.now.addingTimeInterval(-3 * 60 * 60)])
                accessories.preview(refreshing: true)
            case "charging":
                // A refresh that couldn't reach the iPhone, as it says so in the row.
                accessories.preview(
                    AccessoryMonitor.samples.dropLast() + [
                        Accessory(
                            id: "device:iphone", name: "iPhone", kind: .phone,
                            parts: [.init(role: .single, percentage: 54)], vendorID: 0x004C)
                    ],
                    readDates: ["device:iphone": Date.now.addingTimeInterval(-2 * 60 * 60)])
                accessories.preview(unreachable: ["device:iphone"])
            default:
                break
            }
        }

        /// The card of processes open in the panel states that show one.
        private static func previewProcesses(_ name: String, in usage: AppUsageMonitor, apps: [AppUsage]) {
            switch name {
            case "care":
                usage.preview(
                    inspecting: apps[0].id,
                    processes: [
                        ProcessEnergy(pid: 1000, name: "Xcode", watts: 1.1, isApp: true),
                        ProcessEnergy(pid: 2001, name: "SourceKitService", watts: 0.8, isApp: false),
                        ProcessEnergy(pid: 2002, name: "swift-frontend", watts: 0.5, isApp: false),
                        ProcessEnergy(pid: 2003, name: "com.apple.dt.SKAgent", watts: 0.2, isApp: false),
                    ])
            case "toolsspotlight":
                usage.preview(
                    inspecting: 2002,
                    processes: [
                        ProcessEnergy(pid: 2002, name: "mds_stores", watts: 0.9, isApp: true, isEstimated: true),
                        ProcessEnergy(pid: 2003, name: "mdworker_shared", watts: 0.5, isApp: true),
                        ProcessEnergy(pid: 2006, name: "mds", watts: 0.2, isApp: true, isEstimated: true),
                    ])
            case "toolssystem":
                usage.preview(
                    system: SystemBreakdown(
                        processes: [
                            ProcessEnergy(pid: 398, name: "runningboardd", watts: 0.21, isApp: true, isEstimated: true),
                            ProcessEnergy(pid: 325, name: "launchd", watts: 0.06, isApp: true, isEstimated: true),
                            ProcessEnergy(pid: 330, name: "fseventsd", watts: 0.04, isApp: true, isEstimated: true),
                        ], hardwareWatts: 5.4))
            default:
                break
            }
        }

        // MARK: - Made-up data

        /// 0.4.4: what a busy developer's Mac shows: a command in a terminal, Spotlight indexing, Docker's engine and a
        /// server with no icon of its own.
        private static func sampleTools() -> [AppUsage] {
            let terminal = NSWorkspace.shared.icon(forFile: "/System/Applications/Utilities/Terminal.app")
            let program = NSWorkspace.shared.icon(forFile: "/bin/zsh")
            let spotlight = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Spotlight.app")
            // Docker's icon where it's installed; Xcode's otherwise, to show an app's icon on a program.
            let docker = NSWorkspace.shared.icon(
                forFile: FileManager.default.fileExists(atPath: "/Applications/Docker.app") ? "/Applications/Docker.app" : "/Applications/Xcode.app")
            return [
                AppUsage(
                    id: 2001, name: "cargo", bundleIdentifier: nil, icon: terminal, tint: ProgramTint.color(for: "cargo"), watts: 3.1,
                    kind: .program, isCommand: true, detail: "Running in Terminal. Quit stops it, like Ctrl-C."),
                AppUsage(
                    id: 2002, name: String(localized: "Spotlight"), bundleIdentifier: nil, icon: spotlight,
                    tint: IconTint.color(of: spotlight), watts: 1.6, kind: .macOS,
                    detail: MacOSServices.all.first?.detail, members: [2002, 2003]),
                AppUsage(
                    id: 2004, name: "Docker", bundleIdentifier: nil, icon: docker, tint: IconTint.color(of: docker), watts: 1.1,
                    kind: .program),
                AppUsage(
                    id: 2005, name: "postgres", bundleIdentifier: nil, icon: program, tint: ProgramTint.color(for: "postgres"), watts: 0.6,
                    kind: .program),
            ]
        }

        /// Last night's sleep, a few before it, and Music keeping the Mac awake.
        static func previewSleep(_ sleep: SleepMonitor, now: Date) {
            let morning = Calendar.current.startOfDay(for: now).addingTimeInterval(7 * 3600 + 20 * 60)
            var log = SleepLog()
            for (day, used) in [(3, 6), (2, 5), (1, 21)] {
                let end = morning.addingTimeInterval(-Double(day - 1) * 24 * 3600)
                log.record(
                    SleepSession(
                        start: end.addingTimeInterval(-8.2 * 3600), end: end, startLevel: 92, endLevel: 92 - used, wasPluggedIn: false,
                        wakes: PretendHistory.makeWakes(from: end.addingTimeInterval(-8.2 * 3600), hours: 8.2, used: used)),
                    now: now)
            }
            sleep.preview(
                log,
                holders: [
                    AwakeHolder(
                        id: "com.apple.Music", name: "Music", icon: NSWorkspace.shared.icon(forFile: "/System/Applications/Music.app"),
                        reasons: [String(localized: "Playing audio")], effect: .keepsSystemAwake, since: now.addingTimeInterval(-40 * 60),
                        activity: .audio)
                ])
        }

        /// A day that ends in `snapshot`: on battery overnight, charged in the morning, and unplugged two hours ago.
        private static func sampleHistory(apps paths: [String], now snapshot: BatterySnapshot) -> BatteryHistory {
            var history = BatteryHistory()
            let now = Date()
            func at(_ hoursAgo: Double) -> Date { now.addingTimeInterval(-hoursAgo * 3600) }
            func level(_ percentage: Int, pluggedIn: Bool) -> BatterySnapshot {
                BatterySnapshot(
                    percentage: percentage, powerSource: pluggedIn ? .powerAdapter : .battery,
                    chargeState: pluggedIn ? .charging : .discharging, timeRemaining: nil)
            }
            var hoursAgo = 23.5
            var percentage = 88
            // Evening and night on battery.
            while hoursAgo > 13 {
                history.record(level(percentage, pluggedIn: false), at: at(hoursAgo))
                percentage -= hoursAgo > 18 ? 3 : 1
                hoursAgo -= 0.5
            }
            // Charging in the morning.
            while hoursAgo > 10.5 {
                history.record(level(percentage, pluggedIn: true), at: at(hoursAgo))
                percentage = min(percentage + 12, 100)
                hoursAgo -= 0.25
            }
            // A while plugged in and full, then on battery down to now.
            history.record(level(100, pluggedIn: true), at: at(hoursAgo))
            let unplugged = snapshot.isPluggedIn ? 4.0 : 2.25
            hoursAgo = 7
            percentage = 100
            while hoursAgo > unplugged + 0.1 {
                history.record(level(percentage, pluggedIn: false), at: at(hoursAgo))
                percentage -= 4
                hoursAgo -= 0.4
            }
            history.record(level(percentage, pluggedIn: true), at: at(hoursAgo))
            history.record(level(100, pluggedIn: true), at: at(unplugged + 0.05))
            history.record(level(100, pluggedIn: snapshot.isPluggedIn), at: at(unplugged))
            let steps = 12
            for step in 1...steps {
                let fraction = Double(step) / Double(steps)
                let value = 100 - Int(Double(100 - snapshot.percentage) * fraction)
                history.record(level(value, pluggedIn: snapshot.isPluggedIn), at: at(unplugged * (1 - fraction) + 0.01))
            }

            let identities = paths.map { path in
                BatteryHistory.AppIdentity(
                    name: InstalledApp.name(atPath: path),
                    bundleIdentifier: Bundle(path: path)?.bundleIdentifier)
            }
            let watts = [3.1, 1.7, 0.9, 0.4, 0.2]
            for index in 0..<24 {
                var joules: [BatteryHistory.AppIdentity: Double] = [:]
                for (app, power) in zip(identities, watts) { joules[app] = power * 300 * (0.7 + 0.6 * Double((index * 7) % 5) / 4) }
                history.record(joules: joules, seconds: 300, systemWatts: 9, at: at(Double(24 - index) * 0.08))
            }
            return history
        }

        /// Ten days of use, ending with `history`'s last day.
        private static func sampleProfile(history: BatteryHistory) -> UsageProfile {
            var profile = UsageProfile()
            let now = Date()
            let used = [38, 52, 0, 61, 44, 27, 73, 49, 35]
            for (offset, drained) in used.enumerated() {
                let day = now.addingTimeInterval(-Double(10 - offset) * 24 * 3600)
                guard drained > 0 else { continue }
                profile.record(level: .init(date: day, percentage: 100, isPluggedIn: false))
                profile.record(level: .init(date: day.addingTimeInterval(Double(drained) * 300), percentage: 100 - drained, isPluggedIn: false))
                profile.record(level: .init(date: day.addingTimeInterval(Double(drained) * 300 + 60), percentage: 100 - drained, isPluggedIn: true))
            }
            for point in history.levels { profile.record(level: point) }
            for sample in history.samples {
                for day in 0..<9 {
                    let earlier = BatteryHistory.EnergySample(
                        date: sample.date.addingTimeInterval(-Double(day + 1) * 24 * 3600), seconds: sample.seconds,
                        joules: sample.joules.mapValues { $0 * Double(day % 3 + 1) }, systemWatts: sample.systemWatts)
                    profile.record(earlier, apps: history.apps)
                }
                profile.record(sample, apps: history.apps)
            }
            return profile
        }

        /// One of each insight.
        private static func previewInsights(_ insights: InsightsMonitor, history: BatteryHistory) {
            let now = Date()
            let apps = history.appEnergy(since: now.addingTimeInterval(-BatteryHistory.retention))
            let music = BatteryHistory.AppIdentity(name: "Music", bundleIdentifier: "com.apple.Music")
            let newApp = BatteryHistory.AppEnergy(app: music, joules: 9000, batteryTime: 1000)
            insights.preview(
                unusualDrain: UnusualDrain(currentWatts: 13.2, usualWatts: 10, cause: apps.first?.app), newApps: [newApp])
        }
    }
#endif
