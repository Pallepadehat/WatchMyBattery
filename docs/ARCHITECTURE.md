# Architecture

A map of WatchMyBattery for anyone reading or changing the code: how the pieces fit together, and where each feature lives. For building, testing and releasing, see [CONTRIBUTING](../.github/CONTRIBUTING.md).

## The big picture

```text
                 macOS (IOKit, the kernel's energy counters, pmset, Bluetooth)
                                          │
                     ┌────────────────────┴────────────────────┐
                     │  Packages/BatteryKit                    │  plain Swift: reading and working things out,
                     │  readers · estimates · history · alerts │  tested without the app
                     └────────────────────┬────────────────────┘
                                          │
                     ┌────────────────────┴────────────────────┐
                     │  Monitors (Sources/WatchMyBattery)      │  @Observable, one per subject: the battery,
                     │  BatteryMonitor · AppUsageMonitor · …   │  apps, history, sleep, accessories…
                     └────────────────────┬────────────────────┘
                                          │  owned by
                                     ┌────┴─────┐
                                     │ AppModel │  the actions that span them, and when each one runs
                                     └────┬─────┘
             ┌───────────────┬────────────┼──────────────┬────────────────┬──────────────┐
         Menu bar icon     Panel     AirPods card      Settings      Notifications    Widgets ¹
```

¹ The widgets and Control Center's controls are an extension of their own (`Sources/WatchMyBatteryWidgets`), sandboxed: the app hands them its state through an app group container, and they ask it to do things with Darwin notifications. See [The widgets](#the-widgets).

- **BatteryKit** knows nothing about the app's interface. It reads the system (power sources, battery readings, process energy, accessories) and works things out from what it reads: time estimates, the charging glint's frames, insights, when to warn. Everything that can be tested is here, and it's where the unit, integration and benchmark targets live.
- **Monitors** in the app wrap BatteryKit for SwiftUI: each one is `@Observable`, holds the latest state of one thing, and decides how often to read it. They're as idle as possible: apps are measured only while the panel is open (and, for the history, every five minutes on battery), and what's listening to macOS's own announcements costs nothing in between.
- **`AppModel`** owns the monitors and the settings, starts them, and holds the actions that touch more than one, such as opening the panel or turning Low Power Mode on.
- **The interface** (the menu bar icon, the panel, the AirPods card and Settings) only reads the monitors and calls `AppModel`. It's a plain AppKit app with SwiftUI inside: everything hangs off an `NSStatusItem` and borderless panels, which need more control than `MenuBarExtra` gives.

## The app, folder by folder

Everything is in `Sources/WatchMyBattery`. The Xcode project uses synchronized folders, so a new file is picked up wherever you put it.

| Folder | What's in it |
| --- | --- |
| `App` | The entry point and app delegate (`WatchMyBatteryApp`), `AppModel`, and `Updater` (Sparkle). |
| `Battery` | The Mac's own battery: `BatteryMonitor` (level, state, health, readings and the charger), `ChargeLimit`, `LowPowerMode` (which switches it through the helper), `PowerDrawMonitor` for the menu bar's watts, and `ChargingChime`. `BatteryMonitor` keeps macOS's reading (`rawSnapshot`) and the estimates worked out from it (`estimate`: the forecast on battery, the time to full while charging, from `AppModel.estimate(for:)`), and its `snapshot` carries WatchMyBattery's own time left, so everything that shows a time agrees. |
| `Energy` | The apps using power: `AppUsageMonitor` measures them while the panel is open, quits the one you drag out, and notices when it doesn't quit. `IconTint` picks each app's colour from its icon. |
| `History` | `HistoryRecorder`: the battery level and the apps' energy over time, stored on disk, for the charts, "Used the most battery" and Settings › Stats; and the battery's vitals (temperature, voltage, power, health, and whether it was charging, held at its limit or full; `BatteryVitals`, kept in `VitalsStore`), read every five minutes, for Stats › Health and Stats › Charging. `LongevityRecorder` keeps the battery's longevity log (its capacity, cells and resistance a day at a time, and every discharge), for Stats › Health's longevity pages, and sends the heads-up when the cells drift apart. `HiddenDrainRecorder` keeps what goes unseen (each program's wakeups, the helpers and launch agents with the app that installed them, what kept the Mac awake, and the drain with the display off or the lid closed), from those same samples and macOS's own notifications, for Stats › Sleep and Stats › Background. |
| `Insights` | `InsightsMonitor` and the words it uses (`InsightText`): more drain than usual, and a new app. `WeeklySummaryScheduler` sends Monday's summary of the week before. |
| `Rules` | `RuleRunner`, which runs Settings › Rules when `RuleEngine` (in BatteryKit) says one is due: Low Power Mode, quitting apps, the charge limit, a shortcut (through `/usr/bin/shortcuts`), a notification. `RuleText` is how rules and the weekly summary read. |
| `Widgets` | `WidgetPublisher`: writes `WidgetState` for the widgets when something they show changes, asks WidgetKit to redraw, and does what the widgets ask (Low Power Mode). |
| `Sleep` | `SleepMonitor`: how much each sleep used and what woke the Mac during it (from macOS's power log, read once after each), and what's keeping the Mac awake. |
| `Notifications` | `LowBatteryNotifier`: every notification the app sends, and their buttons. |
| `Accessories` | AirPods, Magic accessories, iPhone and iPad: `AccessoryMonitor`, their rows in the panel, and the AirPods card that slides in when they connect. |
| `MenuBar` | The status item, `MenuBarItem` (the icon and text it shows, shared with Settings), the keyboard shortcut, and the panel's window (`BatteryPanelController`). `Icon/` draws the icon in its three styles (`BatteryIcon`, with `BatteryIcon+Battery` and `BatteryIcon+Ring`), its animation (`MenuBarMotionView`) and the previews Settings shows (`MotionPreview`). |
| `Onboarding` | The setup: its opening animation (`OnboardingIntro`), the setup itself (`OnboardingView`) and its steps (`OnboardingSteps`), the rows, switches and progress they're built from (`SetupPieces`), the panel in small (`PanelPicture`), the card and row What's New is built from (`OnboardingComponents`), and its window (`CardWindow`, shared too). Shown once, and from Settings › General. |
| `WhatsNew` | What's New: shown once after an update, with a switch for each new thing worth turning on. `ReleaseNotes` lists each release's features; BatteryKit's `WhatsNewSchedule` decides which are due. See [What's New](#whats-new). |
| `Panel` | What the panel shows: `BatteryPanelView` lays it out, in the order and with the parts chosen in `Editor/` (`PanelLayout`, in BatteryKit). `Gauge/` is the big battery and its slices, `Details/` the rows under it (time, health, charger, charge limit, readings, sleep), `Cards/` the cards that open over it (an app, Display & System, insights, notices), and `History/` the history at the bottom, with the charts and text an app's history is drawn with there and in Settings. `DragToQuit` is pulling an app out of the battery to quit it. |
| `Settings` | `AppSettings` (every preference, in `UserDefaults`) with its choices in `Options/`, the Settings window and sidebar (`SettingsView`), and the shared rows and icons (`SettingsComponents`). `Panes/` has a file for each pane (`RuleEditor` is Settings › Rules' editor). `Stats/` is Settings › Stats and its tabs: `Usage/` (`HistoryPane`, with a page for each app and `WeekSummarySection` at the top), `Charging/`, `Health/` (`VitalsPane`, with the longevity pages in `Longevity/`), `Sleep/` (with a page for each sleep) and `Background/`. |
| `Intents` | The Shortcuts actions. |
| `Support` | Small helpers used across the app: launch options, logging, the language setting, opening System Settings. |
| `Resources` | The asset catalog, the app icon (an Icon Composer icon, drawn by `scripts/generate-icon.swift`) and the string catalogs with their translations. |
| `Debug` | `PreviewRenderer`, which renders the panel, icons and cards to PNGs for checking the design: `WatchMyBattery --render-previews <folder>`, Debug builds only. |

## BatteryKit

`Packages/BatteryKit` is a Swift package with three targets:

- **`BatteryKit`**, the library. Roughly: *readers* that talk to the system (`PowerSourceReader`, `SystemPowerReader`, `BatteryReadings`, `PowerAdapter`, `ProcessEnergySampler`, `AccessoryReader`, `AppleDeviceReader`, `ChargeLimitClient`, `PowerAssertions`), *models* of what they read (`BatterySnapshot`, `BatteryHealth`, `Accessory`, `SleepLog`), and the *logic* on top (`Estimates`, `TimeEstimate`, `BatteryHistory` with `HistoryStore`, `UsageProfile` with `UsageReport` (the history over any stretch of time, and one app's), `Insights`, `RunawayDetector`, `LowBatteryAlert`, `ChargingGlint`, `ChargingNote`, `PowerChime`, `MenuBarReadout`, `GaugeLayout`, from 0.5.0 `BatteryForecast` with `ForecastModel`, `WeeklySummary`, `BatteryRule` with `RuleEngine`, and `WidgetState`, what the widgets are handed, from 0.5.1 `BatteryUse`, energy as a share of the battery, and `ChargeTime`, the time on the charger, and from 0.6.0 the time left as a range (`BatteryForecast.TimeLeft`), `AppDraw` with `AppSession` (each app's draw while running, and the open app that sets the pace), `BatteryLedger` (where the battery went over any stretch of time: each app, Display & System and while asleep, adding up to the battery used; every "% of battery" in the app comes from it) and `ChargeCurve` with `ChargeTimeModel` (how this battery's charging slows down, and the time to full), and from 0.7.0 the battery's longevity: `BatteryPack` with `BatteryPackReader` (the capacities and each cell's voltage, from the battery's own controller), `ResistanceEstimate`, `LongevityLog` (what's kept of them a day at a time, and every discharge), `CapacityTrend` (when it reaches 80%), `LongevityTrend` with `CellBalance`, `StressReport` and `DischargeDepth`, and from 0.8.0 the hidden drain: `PowerLogReader` with `WakeTimeline` (what woke the Mac), `HiddenDrainLog` with its report, `HelperCatalog` (which app installed a helper), `AwakeTracker` and `RestTracker`).
  The library's files are in folders by what they're about: `Readers/` (and `Readers/Energy/` for each process's energy), `Models/`, `Estimates/`, `History/`, `Vitals/`, `Longevity/`, `Sleep/`, `HiddenDrain/`, `Insights/`, `Alerts/`, `Accessories/`, `MenuBar/`, `Panel/`, `Rules/` and `Widgets/`.
- **`BatteryKitBenchmarks`**, which times the hot paths against a budget each and a recorded baseline.
- The tests: **`BatteryKitTests`** run on made-up data, and **`BatteryKitIntegrationTests`** against the Mac they run on.

## The helper

macOS has no API for apps to change Low Power Mode. `Sources/WatchMyBatteryHelper` is a tiny launchd daemon that does only that, by running `pmset` as root. The app registers it with `SMAppService` (you allow it once in System Settings › Login Items) and talks to it over XPC, using the protocol in `Sources/Shared`. The helper accepts connections only from WatchMyBattery itself, signed by the same team, takes nothing but on or off, and quits when it's idle.

## The widgets

`Sources/WatchMyBatteryWidgets` is a WidgetKit extension: the Battery and Batteries widgets, and on macOS 26 the Low Power Mode and Battery controls. Widgets have to be sandboxed, so:

- **What they show** comes from `WidgetState.json` in the app group container (`<team ID>.com.pallepadehat.WatchMyBattery`), which `WidgetPublisher` writes. The battery's own level is read straight from macOS in the widget, so it's never stale; on battery, the timeline adds an entry every five minutes along the forecast, so the widget keeps counting down between updates. App icons are PNGs next to the state, as the widget can't look them up.
- **What they do** goes through the app: Control Center's Low Power Mode toggle posts a Darwin notification (`WidgetCommand`), and the app switches Low Power Mode through its helper. Clicking a widget opens `watchmybattery://panel`.
- **The app group needs a team.** Its identifier has the signing team's prefix, which needs no provisioning profile on macOS. An ad hoc build has no team, so both sides leave the container alone, and the widgets only show the battery.

## What's New

After an update, the app shows what's new once: a card like the setup's, listing the features of every release since the last one seen, each with its switch (applied right away) or a button to its pane in Settings.

- **Adding a release's notes:** add a `ReleaseNotes` at the top of `ReleaseNotes.all` (`WhatsNew/ReleaseNotes.swift`) with the version it ships in, as part of the work that adds the feature. Only releases with something to turn on or find need notes; a release without any shows nothing.
- **Once:** `AppSettings.whatsNewSeenVersion` remembers the version notes were last due for, and is updated before the card opens. Someone new gets the setup instead, and their version's notes are marked seen. Someone updating from 0.6.2 or older has no version on record, so 0.6.2 stands in.
- **Turning it off:** Show What's New After Updating in Settings › Updates, or the checkbox on the card (`AppSettings.showsWhatsNew`). Versions that come while it's off are marked seen, so turning it back on doesn't bring up old ones. Settings › Updates opens the newest notes any time.
- **Trying it:** `--show-whats-new` in a Debug build, and `--render-previews` draws it.

## What's stored, and where

Everything stays on the Mac:

- **Preferences** in `UserDefaults`, through `AppSettings`.
- **History** in `~/Library/Application Support/WatchMyBattery/History.store`, kept as long as Settings says, with the battery's vitals in `Vitals.store` how its charging slows down in `ChargeCurve.json`, and its longevity log in `Longevity.json`, next to it. The longevity log is kept for good (discharges for two years), whatever Settings says, as it takes months to say anything.
- **Hidden drain** in `HiddenDrain.json`, next to the history: 30 days of it, cleared with the history.
- **Sleeps** in `~/Library/Application Support/WatchMyBattery/Sleep.json`, each with what woke the Mac.
- **Rules** in `UserDefaults`, as JSON, with the other preferences.
- **The widgets' state** in `~/Library/Group Containers/<team ID>.com.pallepadehat.WatchMyBattery/`, rewritten as it changes.

An isolated run (the end-to-end checks in `scripts/e2e.swift`) keeps all of these in a folder of its own, so it never touches yours.

## Where to start

- **Changing the panel:** `Panel/BatteryPanelView.swift`, then the section you're after. Render the previews before and after to compare.
- **A new reading or estimate:** add it to BatteryKit with a test, then show it through the monitor that owns that subject.
- **A new feature people may not want:** add it to `AppFeature` (in BatteryKit), and check `AppSettings.isOn(_:)` where it's shown (`PanelItem`s, `SettingsPane.isShown`, `StatsTab.isShown`) and where it does its work. It then has its switch in Settings › Features and its tile in the setup.
- **A new setting:** add it to `AppSettings`, then to its pane in `Settings`.
- **A new string:** write it in English in the code. Xcode adds it to `Resources/Localizable.xcstrings`, where it gets its Danish translation.
