#if DEBUG
    import AppKit
    import BatteryKit
    import SwiftUI

    /// Settings' panes, the setup and What's New, each in its window.
    extension PreviewRenderer {
        // MARK: - Settings

        /// 0.5.1: Settings with its grouped sidebar, and each of Stats' tabs with a month of made-up history, in dark
        /// and light.
        static func renderStats(to folder: URL) {
            for scheme in schemes {
                let suffix = Self.suffix(scheme)
                for tab in [nil] + StatsTab.allCases.map(Optional.some) {
                    let model = makeModel()
                    model.settings.historyRetention = .year
                    model.chargeLimit.preview(limit: 80)
                    let made = PretendHistory.make(days: 30)
                    model.history.preview(made.history, profile: made.profile)
                    model.history.preview(vitals: PretendHistory.makeVitals())
                    model.battery.preview(
                        BatterySnapshot(percentage: 81, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 35 * 60),
                        health: BatteryHealth(condition: .normal, maximumCapacity: 0.94, cycleCount: 296),
                        readings: BatteryReadings(temperature: 34.2, voltage: 12.71, current: 2.35))
                    previewSleep(model.sleep, now: Date())
                    model.history.hiddenDrain.preview(PretendHistory.makeHiddenDrain())
                    model.settingsPane = .stats
                    guard let tab else {
                        // The panes that 0.5.1 changed, in the whole window with its sidebar.
                        for pane in [SettingsPane.stats, .general, .charging, .about] {
                            model.settingsPane = pane
                            let view = SettingsView(model: model).frame(height: 900).environment(\.colorScheme, scheme)
                            saveInWindow(view, scheme: scheme, scrolledBy: 0, to: folder.appending(path: "settings-\(pane.rawValue)-\(suffix).png"))
                        }
                        continue
                    }
                    model.statsTab = tab
                    let view = StatsPane(model: model).formStyle(.grouped).frame(width: 545, height: 980).environment(\.colorScheme, scheme)
                    saveInWindow(view, scheme: scheme, scrolledBy: 0, to: folder.appending(path: "stats-\(tab.rawValue)-\(suffix).png"))
                    if tab == .sleep {
                        // 0.8.0: further down, and the last sleep's own page.
                        saveInWindow(view, scheme: scheme, scrolledBy: 620, to: folder.appending(path: "stats-sleep-more-\(suffix).png"))
                        let page = SleepStats(model: model, opened: model.sleep.log.last?.id)
                            .formStyle(.grouped).frame(width: 545, height: 620).environment(\.colorScheme, scheme)
                        saveInWindow(page, scheme: scheme, scrolledBy: 0, to: folder.appending(path: "stats-sleep-page-\(suffix).png"))
                    }
                    guard tab == .usage else { continue }
                    // 0.6.0: the apps, ranked by what they used with Display & System under them, and by what they
                    // draw while running.
                    for ranking in [HistoryPane.AppRanking.batteryUsed, .whileRunning] {
                        HistoryPane.previewRanking = ranking
                        let apps = StatsPane(model: model).formStyle(.grouped).frame(width: 545, height: 980).environment(\.colorScheme, scheme)
                        let name = ranking == .whileRunning ? "running" : "used"
                        saveInWindow(apps, scheme: scheme, scrolledBy: 700, to: folder.appending(path: "stats-usage-apps-\(name)-\(suffix).png"))
                    }
                    HistoryPane.previewRanking = .batteryUsed
                }
            }
        }

        /// 0.5.0: Settings › Rules, empty and with rules, and Settings › History's week.
        static func renderRulesAndWeek(to folder: URL) {
            for scheme in schemes {
                let suffix = Self.suffix(scheme)
                for filled in [false, true] {
                    let model = makeModel()
                    model.lowPowerMode.preview(isSupported: true)
                    model.chargeLimit.preview(limit: 100)
                    model.settings.rules = filled ? sampleRules : []
                    let view = RulesPane(model: model).formStyle(.grouped).frame(width: 530, height: 560).environment(\.colorScheme, scheme)
                    saveInWindow(view, scheme: scheme, scrolledBy: 0, to: folder.appending(path: "rules-\(filled ? "filled" : "empty")-\(suffix).png"))
                }
                let model = makeModel()
                let made = PretendHistory.make(days: 30)
                model.history.preview(made.history, profile: made.profile)
                let view = Form { WeekSummarySection(model: model, open: { _ in }) }
                    .formStyle(.grouped).frame(width: 530, height: 330).environment(\.colorScheme, scheme)
                saveInWindow(view, scheme: scheme, scrolledBy: 0, to: folder.appending(path: "week-\(suffix).png"))
            }
        }

        private static let sampleRules = [
            BatteryRule(trigger: .dropsTo(20), actions: [.lowPowerMode(true), .quitApps(["com.apple.Music"]), .notify]),
            BatteryRule(trigger: .pluggedIn, actions: [.lowPowerMode(false)]),
            BatteryRule(trigger: .chargesTo(80), actions: [.runShortcut("Unplug Reminder")]),
            BatteryRule(isEnabled: false, trigger: .unplugged, actions: [.chargeLimit(80)]),
        ]

        // MARK: - Battery Health

        /// One way to show Settings › Battery Health.
        private struct VitalsState {
            let name: String
            let page: VitalsPage?
            let days: Int
            let compares: Bool
            let filter: VitalsFilter
            let throughTheDay: Bool
        }

        /// Settings › Battery Health, with months of made-up vitals, in dark and light: its list (also narrow), temperature
        /// over a month compared with the month before, power through the day on battery only (also narrow, over time),
        /// and a year of health.
        static func renderVitals(to folder: URL) {
            let states = [
                VitalsState(name: "list", page: nil, days: 7, compares: false, filter: .all, throughTheDay: false),
                VitalsState(name: "narrow", page: nil, days: 7, compares: false, filter: .all, throughTheDay: false),
                VitalsState(name: "narrowpower", page: .power, days: 30, compares: true, filter: .all, throughTheDay: false),
                VitalsState(name: "temperature", page: .temperature, days: 30, compares: true, filter: .all, throughTheDay: false),
                // Just started: a few readings close together, and one health reading. Nothing should read "30–30".
                VitalsState(name: "fresh", page: .temperature, days: 7, compares: true, filter: .all, throughTheDay: false),
                VitalsState(name: "freshlist", page: nil, days: 7, compares: false, filter: .all, throughTheDay: false),
                VitalsState(name: "power", page: .power, days: 30, compares: false, filter: .onBattery, throughTheDay: true),
                VitalsState(name: "health", page: .health, days: 365, compares: false, filter: .all, throughTheDay: false),
                VitalsState(name: "capacity", page: .capacity, days: 90, compares: false, filter: .all, throughTheDay: false),
                VitalsState(name: "cells", page: .cells, days: 30, compares: false, filter: .all, throughTheDay: false),
                VitalsState(name: "resistance", page: .resistance, days: 90, compares: false, filter: .all, throughTheDay: false),
                VitalsState(name: "stress", page: .stress, days: 30, compares: false, filter: .all, throughTheDay: false),
                VitalsState(name: "depth", page: .depth, days: 90, compares: false, filter: .all, throughTheDay: false),
            ]
            for scheme in schemes {
                for state in states {
                    let model = makeModel()
                    model.settings.historyRetention = .year
                    UserDefaults.standard.set(state.days, forKey: "vitalsPeriodDays")
                    UserDefaults.standard.set(state.compares, forKey: "vitalsCompares")
                    UserDefaults.standard.set(state.filter.rawValue, forKey: "vitalsFilter")
                    model.history.preview(vitals: state.name.hasPrefix("fresh") ? freshVitals() : PretendHistory.makeVitals())
                    model.history.longevity.preview(state.name.hasPrefix("fresh") ? LongevityLog() : PretendHistory.makeLongevity())
                    model.battery.preview(
                        BatterySnapshot(percentage: 81, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 35 * 60),
                        health: BatteryHealth(condition: .normal, maximumCapacity: 0.94, cycleCount: 296),
                        readings: BatteryReadings(temperature: 34.2, voltage: 12.71, current: 2.35))
                    let view = VitalsPane(model: model, page: state.page, throughTheDay: state.throughTheDay)
                        .formStyle(.grouped)
                        // "narrow" is the pane with the sidebar dragged as wide as it goes.
                        .frame(width: state.name.hasPrefix("narrow") ? 450 : 530, height: state.page == nil ? 760 : 1000)
                        .environment(\.colorScheme, scheme)
                    saveInWindow(view, scheme: scheme, scrolledBy: 0, to: folder.appending(path: "vitals-\(state.name)-\(suffix(scheme)).png"))
                }
            }
            UserDefaults.standard.removeObject(forKey: "vitalsPeriodDays")
            UserDefaults.standard.removeObject(forKey: "vitalsCompares")
            UserDefaults.standard.removeObject(forKey: "vitalsFilter")
        }

        /// An hour of readings from a Mac on the charger, between 29.6 and 30.4 °C, and today's health.
        private static func freshVitals(now: Date = Date()) -> BatteryVitals {
            var vitals = BatteryVitals(retention: 366 * 24 * 3600, now: now)
            for (minutes, celsius) in [(55.0, 29.6), (40, 30.0), (25, 30.4), (10, 29.8)] {
                vitals.record(
                    VitalsReading(temperature: celsius, voltage: 12.68, batteryWatts: 0, systemWatts: 11, chargerWatts: 11, percentage: 88, isPluggedIn: true),
                    at: now.addingTimeInterval(-minutes * 60))
            }
            vitals.record(health: BatteryHealth(condition: .normal, maximumCapacity: 0.88, cycleCount: 569), at: now)
            return vitals
        }

        // MARK: - The setup, features and What's New

        /// Every step of the setup with each kit, settled, in light and dark.
        static func renderOnboarding(to folder: URL) {
            for scheme in schemes {
                for step in OnboardingView.Step.allCases {
                    let kits: [FeatureSet.Kit] = [.amount, .features, .notifications, .ready].contains(step) ? FeatureSet.Kit.allCases : [.everyday]
                    for kit in kits {
                        let model = makeModel()
                        model.settings.apply(kit)
                        model.battery.preview(
                            BatterySnapshot(
                                percentage: 80, powerSource: .powerAdapter, chargeState: .notCharging, timeRemaining: nil, chargeTarget: 80,
                                targetReason: .chargeLimit))
                        let view = OnboardingView(model: model, startingAt: step, skipsOpening: true, finish: {}, close: {})
                            .environment(\.colorScheme, scheme)
                        saveInWindow(
                            view, scheme: scheme, scrolledBy: 0, to: folder.appending(path: "onboarding-\(step.rawValue)-\(kit.rawValue)-\(suffix(scheme)).png")
                        )
                    }
                }
            }
        }

        /// 0.8.2: Settings with each kit, at Features and at the panes that change with it, and the panel to go with it.
        static func renderFeatures(to folder: URL) {
            for scheme in schemes {
                for kit in FeatureSet.Kit.allCases {
                    let model = makeModel()
                    model.settings.apply(kit)
                    model.battery.preview(BatterySnapshot(percentage: 81, powerSource: .battery, chargeState: .discharging, timeRemaining: 4 * 3600))
                    let made = PretendHistory.make(days: 30)
                    model.history.preview(made.history, profile: made.profile)
                    model.accessories.preview(kit == .justTheBattery ? [] : AccessoryMonitor.samples)
                    previewSleep(model.sleep, now: Date())
                    for pane in [SettingsPane.features, .notifications, .panel, .stats] {
                        model.settingsPane = pane
                        let view = SettingsView(model: model).frame(height: 760).environment(\.colorScheme, scheme)
                        saveInWindow(
                            view, scheme: scheme, scrolledBy: 0,
                            to: folder.appending(path: "features-\(kit.rawValue)-\(pane.rawValue)-\(suffix(scheme)).png"))
                    }
                    save(
                        BatteryPanelView(model: model, close: {}).background(.background, in: .rect(cornerRadius: 14)).previewBackdrop()
                            .environment(\.colorScheme, scheme),
                        to: folder.appending(path: "features-\(kit.rawValue)-in-panel-\(suffix(scheme)).png"))
                }
            }
        }

        /// What's New with the newest notes, and with every release's together, as after skipping a few updates; and
        /// Settings › Updates, with it on and off.
        static func renderWhatsNew(to folder: URL) {
            for scheme in schemes {
                for (name, releases) in [("whats-new", Array(ReleaseNotes.all.prefix(1))), ("whats-new-all", ReleaseNotes.all)] {
                    let view = WhatsNewView(model: makeModel(), releases: releases, close: {}).environment(\.colorScheme, scheme)
                    saveInWindow(view, scheme: scheme, scrolledBy: 0, to: folder.appending(path: "\(name)-\(suffix(scheme)).png"))
                }
                for isOn in [true, false] {
                    let model = makeModel()
                    model.settings.showsWhatsNew = isOn
                    let view = UpdatesPane(model: model).formStyle(.grouped).frame(width: 545, height: 620).environment(\.colorScheme, scheme)
                    saveInWindow(
                        view, scheme: scheme, scrolledBy: 0, to: folder.appending(path: "updates-\(isOn ? "on" : "off")-\(suffix(scheme)).png"))
                }
            }
        }
    }
#endif
