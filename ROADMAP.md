# Roadmap

What's planned next. Each item has an issue, where the details and discussion live; the [milestones](https://github.com/Pallepadehat/WatchMyBattery/milestones) show progress. Ideas welcome: [open an issue](https://github.com/Pallepadehat/WatchMyBattery/issues/new/choose).

## 0.1.1: the first public release ✅

Released. A new icon, a polished panel and Settings in light and dark mode, and a fix for drag to quit getting stuck ([#7](https://github.com/Pallepadehat/WatchMyBattery/issues/7)). See the [changelog](CHANGELOG.md).

## 0.1.2: health, notifications and Danish ✅

Released. See the [changelog](CHANGELOG.md).

**The panel**

- [x] Exclude apps from the battery ([#10](https://github.com/Pallepadehat/WatchMyBattery/issues/10))
- [x] Battery health: condition, maximum capacity and cycle count ([#11](https://github.com/Pallepadehat/WatchMyBattery/issues/11))
- [x] Show when an app won't quit, and why ([#9](https://github.com/Pallepadehat/WatchMyBattery/issues/9))
- [x] Keyboard and VoiceOver for app slices ([#13](https://github.com/Pallepadehat/WatchMyBattery/issues/13))

**The menu bar**

- [x] A gentle charging animation in the menu bar and the panel ([#22](https://github.com/Pallepadehat/WatchMyBattery/issues/22))

**Around it**

- [x] Low battery notification ([#12](https://github.com/Pallepadehat/WatchMyBattery/issues/12))
- [x] Danish translation, and a language setting ([#14](https://github.com/Pallepadehat/WatchMyBattery/issues/14))
- [x] Settings laid out like System Settings, with a pane for each part
- [x] Build the app in CI ([#15](https://github.com/Pallepadehat/WatchMyBattery/issues/15))

## 0.1.3: reach ✅

Released. See the [changelog](CHANGELOG.md).

**The panel**

- [x] Turn Low Power Mode on and off from the panel, and suggest it when the battery is low ([#24](https://github.com/Pallepadehat/WatchMyBattery/issues/24))

**The menu bar**

- [x] A keyboard shortcut to open the panel ([#23](https://github.com/Pallepadehat/WatchMyBattery/issues/23))

**Around it**

- [x] Shortcuts actions: battery level, time left, the hungriest app ([#25](https://github.com/Pallepadehat/WatchMyBattery/issues/25))

## 0.2.0: history ✅

Released. See the [changelog](CHANGELOG.md).

**Behind the scenes**

- [x] Sample apps in the background while on battery, rarely and cheaply, and keep the last 24 hours ([#26](https://github.com/Pallepadehat/WatchMyBattery/issues/26))

**In the panel**

- [x] Energy history: which apps drained the battery over the last hours ([#27](https://github.com/Pallepadehat/WatchMyBattery/issues/27))
- [x] A battery level chart for the last 24 hours, with charging periods marked ([#28](https://github.com/Pallepadehat/WatchMyBattery/issues/28))
- [x] Time on battery since last charged, and the average drain per hour ([#29](https://github.com/Pallepadehat/WatchMyBattery/issues/29))

**Around it**

- [x] Alerts for runaway apps: a notification when an app has used a lot of power for a while, with a Quit button ([#30](https://github.com/Pallepadehat/WatchMyBattery/issues/30))

## 0.2.2: lighter, and charging you can see ✅

Released. See the [changelog](CHANGELOG.md).

**Behind the scenes**

- [x] Unit, integration, end to end and performance tests, run by `scripts/check.sh` before every release, with budgets and baselines so the app stays light
- [x] Faster history, app measuring and charging animation, and fewer redraws of the open panel

**In the panel**

- [x] Where charging is headed: a bar to the charge target, with Optimized Battery Charging's 80% marked
- [x] A more graceful charging animation, in the menu bar and the panel

## 0.2.5: insights ✅

Released. See the [changelog](CHANGELOG.md).

Things worth acting on, at the right moment, from what WatchMyBattery already measures ([#58](https://github.com/Pallepadehat/WatchMyBattery/issues/58)).

- [x] Charge before your meeting: "Charge before your 14:00 meeting. The battery should last until about 13:30." (opt in, the Calendar app, start and end times only, warning time set in Settings)
- [x] More than usual: "You're using 20% more power than you usually do at this time, mostly because of Xcode."
- [x] A new app using a lot of power: one that hasn't shown up in the last week or two and is now among the hungriest
- [x] Two weeks of history, kept small with SwiftData: an hourly summary of the drain, power and apps, rather than every sample
- [x] Ten days in the panel's history, like iPhone's Battery settings

## 0.2.6: calendar access when you ask ✅

Released. See the [changelog](CHANGELOG.md).

- [x] Ask for calendar access with a button in Settings, instead of macOS's prompt appearing when the app opens

## 0.3.0: accessories ✅

Released, with a charge limit, sleep, your iPhone and iPad, and more besides. See the [changelog](CHANGELOG.md).

**The AirPods card** ([#31](https://github.com/Pallepadehat/WatchMyBattery/issues/31))

- [x] When AirPods or other Bluetooth headphones connect, a card slides in below the menu bar showing the battery of each earbud and the case, like on iPhone
- [x] A ring for each battery, filling up as the card appears, and the case's charging state
- [x] Choose where the card appears, how long it stays, or turn it off

**In the panel**

- [x] Battery levels of AirPods, Magic Mouse, Magic Keyboard and Magic Trackpad ([#32](https://github.com/Pallepadehat/WatchMyBattery/issues/32))
- [x] Low battery notifications for accessories, with their own threshold ([#33](https://github.com/Pallepadehat/WatchMyBattery/issues/33))

## 0.3.1: your iPhone, tidied up ✅

Released. See the [changelog](CHANGELOG.md).

- [x] A cleaner iPhone and iPad row: the whole name, and how old the reading is beside its level
- [x] A refresh button that shows it's reading, and says when the iPhone couldn't be reached

## 0.3.2: less in the battery ✅

Released. See the [changelog](CHANGELOG.md).

- [x] Hide the Display & System slice from the battery, right from its menu
- [x] Settings, opened from the menu bar icon's menu, comes to the front

## 0.3.3: fits every screen ✅

Released. See the [changelog](CHANGELOG.md).

- [x] The panel stops above the Dock on shorter screens, and its middle scrolls, with a chevron that shows there's more
- [x] What's new in the update window, from the changelog
- [x] A cleanup across the code: fixes, less duplication, and less work while idle

## 0.4.0: delight ✅

Released, with a welcome tour, a choice of animations and a calmer panel besides. See the [changelog](CHANGELOG.md).

**Charging**

- [x] An optional chime when you plug in or unplug ([#34](https://github.com/Pallepadehat/WatchMyBattery/issues/34))
- [x] Why charging is paused: a hot battery, a charger that can't keep up, or a battery resting just short of full ([#35](https://github.com/Pallepadehat/WatchMyBattery/issues/35))
- [x] The charger's wattage, and a hint when it's too weak to charge while you work ([#36](https://github.com/Pallepadehat/WatchMyBattery/issues/36))

**The menu bar**

- [x] The Mac's total power draw in watts, beside the icon ([#37](https://github.com/Pallepadehat/WatchMyBattery/issues/37))
- [x] More icon styles: a ring, the number alone, and time left instead of the percentage ([#38](https://github.com/Pallepadehat/WatchMyBattery/issues/38))

## 0.4.1: steady ✅

Released. See the [changelog](CHANGELOG.md).

- [x] The panel no longer jumps when it starts to scroll: no scroll bar taking a strip of its width
- [x] Easier to read over busy windows, with the panel's glass tinted on macOS 26

## 0.4.2: say hi ✅

Released. See the [changelog](CHANGELOG.md).

- [x] Count This Mac: an opt-in, anonymous count of the Macs running WatchMyBattery, in the welcome tour and Settings, sent to a Worker of its own (`Server/stats`) rather than an analytics service
- [x] Room under the last section in Settings

## 0.4.3: in depth

See the [changelog](CHANGELOG.md).

- [x] Settings › History: battery used each day or week, from 7 days to a year, and every app that used it, ranked
- [x] A page for each app: battery time, average draw, active days, its trend, and when in the day it's busiest
- [x] In the panel: click a day in the 10-day chart for its apps, click an app for a closer look, and show more than three
- [x] Export the apps by day as CSV

## 0.4.4: better numbers

See the [changelog](CHANGELOG.md).

- [x] The GPU's energy in each app's power, shared out by GPU time
- [x] Command-line tools and background programs (Docker, a VM, what you run in a terminal) as slices of their own
- [x] macOS's own work by name (Spotlight, iCloud, Photos analysis…), measured from CPU time where the kernel won't show its energy
- [x] Display & System taken apart, as far as macOS allows
- [x] What comes in from the charger, in the Charger row and behind the charger card
- [x] "The charger can't keep up" only when the Mac uses about all of it

## 0.4.5: battery health

See the [changelog](CHANGELOG.md).

- [x] Settings › Battery Health: temperature, charge level, power, voltage, maximum capacity and cycles over time ([#42](https://github.com/Pallepadehat/WatchMyBattery/issues/42))
- [x] System Settings' own icons for macOS's services and Display & System, and more of macOS by name
- [x] Settings › History's weekly chart scales to weeks that use several charges

## 0.5.0: everywhere ✅

See the [changelog](CHANGELOG.md).

**Widgets and Shortcuts**

- [x] A widget for the desktop and Notification Center: the battery, time left and the hungriest apps ([#39](https://github.com/Pallepadehat/WatchMyBattery/issues/39))
- [x] An accessories widget, with your AirPods and Magic devices ([#40](https://github.com/Pallepadehat/WatchMyBattery/issues/40))
- [x] Shortcuts automations: run a shortcut when the battery drops below a level or the charger is connected ([#41](https://github.com/Pallepadehat/WatchMyBattery/issues/41)), in Settings › Rules
- [x] Low Power Mode and Battery controls for Control Center and the menu bar (macOS 26)
- [x] Shortcuts actions for the forecast and Low Power Mode

**Battery care**

- [x] Battery health over time: maximum capacity and cycle count, month by month ([#42](https://github.com/Pallepadehat/WatchMyBattery/issues/42)), in 0.4.5
- [x] A weekly summary: battery time used, the apps that used the most, and how it compares with last week ([#43](https://github.com/Pallepadehat/WatchMyBattery/issues/43))
- [x] Rules for low battery: turn on Low Power Mode or quit chosen apps at a level you pick ([#44](https://github.com/Pallepadehat/WatchMyBattery/issues/44))
- [x] A forecast: where the level is headed, and when it should reach 20%, from the current pace and your usual day

## 0.6.0: smarter estimates ✅

Time left as a range, time to full, and numbers you can trust. See the [changelog](CHANGELOG.md).

- [x] Time left as a range, like 4:10–5:20, from the current draw and what's usual at this hour, on weekdays or weekends; one figure when it's sure ([#94](https://github.com/Pallepadehat/WatchMyBattery/issues/94))
- [x] Time to full that knows charging slows down, learned from this battery's own charges: "80% in 25m · 1:05", or "at 14:20" for a charge limit ([#95](https://github.com/Pallepadehat/WatchMyBattery/issues/95))
- [x] Estimates that know which apps are open: with Xcode open, the usual drain while Xcode runs ([#96](https://github.com/Pallepadehat/WatchMyBattery/issues/96))
- [x] Each app's draw while it's running, to compare apps fairly ([#97](https://github.com/Pallepadehat/WatchMyBattery/issues/97))
- [x] How much of the Mac's draw the apps account for, and Display & System for the rest, in the panel and the history ([#98](https://github.com/Pallepadehat/WatchMyBattery/issues/98))

## 0.6.1: lighter ✅

Quiet and cool: the menu bar animation rests while you're away, iPhones on Wi‑Fi aren't read on every wake, and the panel draws only what changes. See the [changelog](CHANGELOG.md).

- [x] The menu bar animation holds still after a minute without input
- [x] iPhones and iPads on Wi‑Fi read at most every five minutes as they come and go, never as they leave
- [x] A steadier panel: apps keep their slices until clearly overtaken, and only the battery animates
- [x] "% of battery" everywhere, past 100% too
- [x] More of macOS by name
- [x] Count This Mac removed

## 0.7.0: longevity

How the battery ages, and what you can do about it, in Settings › Stats › Health. See the [changelog](CHANGELOG.md).

- [x] When the battery reaches 80%: from the maximum capacity day by day, "about May 2028", with the cycles a month and the wear per 100 cycles ([#99](https://github.com/Pallepadehat/WatchMyBattery/issues/99))
- [x] Capacity in Wh and mAh: what it was made to hold, what it holds now, and the battery's own figure beside macOS's rounded percentage ([#100](https://github.com/Pallepadehat/WatchMyBattery/issues/100))
- [x] Cell balance: each cell's voltage, and a heads-up when the gap grows ([#101](https://github.com/Pallepadehat/WatchMyBattery/issues/101))
- [x] Internal resistance over time, estimated from the voltage moving when the current jumps ([#102](https://github.com/Pallepadehat/WatchMyBattery/issues/102))
- [x] A stress score: the time full and warm each day and week, and what the charge limit saved ([#103](https://github.com/Pallepadehat/WatchMyBattery/issues/103))
- [x] How deep the battery goes: a histogram of discharge depths, and the partial cycles that make up each charge cycle ([#104](https://github.com/Pallepadehat/WatchMyBattery/issues/104))
- [x] What's New after an update, with a switch to turn it off

## 0.7.1: asks for less

Looked over for macOS 27.3's new privacy settings. See the [changelog](CHANGELOG.md).

- [x] Every permission gone through: no Accessibility, Full Disk Access or System & App Protection Override
- [x] Charge Before Meetings removed, and calendar access with it
- [x] Open at Login takes you to System Settings when macOS is waiting for you to allow it
- [x] Shared code in one place, and what nothing used any more removed

## 0.8.0: sleep and hidden drain

What happens while you're not looking, in Settings › Stats › Sleep and Background. See the [changelog](CHANGELOG.md).

- [x] What woke my Mac: the reason for each wake during sleep, beside how much the battery lost ([#105](https://github.com/Pallepadehat/WatchMyBattery/issues/105))
- [x] Wakeups per second: how often each app wakes the processor, and the ones that do while doing little ([#106](https://github.com/Pallepadehat/WatchMyBattery/issues/106))
- [x] Background helpers and launch agents, ranked by the battery they cost, with the app that installed each ([#107](https://github.com/Pallepadehat/WatchMyBattery/issues/107))
- [x] How long each app kept the Mac awake, and an optional notification when one has for hours ([#108](https://github.com/Pallepadehat/WatchMyBattery/issues/108))
- [x] How fast the battery drains with the lid closed or the display off, compared with normal use ([#109](https://github.com/Pallepadehat/WatchMyBattery/issues/109))

## 0.8.1: the panel, your way

- [x] Edit the panel: drag its parts into order, hide the ones you don't need, or start from Minimal
- [x] A lighter app: a menu bar animation that costs almost nothing, and a panel with a third less work and far less memory

## 0.8.2: as much or as little as you like

- [x] Settings › Features: a switch for each part of the app, that takes it out of the panel, Settings and Stats
- [x] A new setup that starts with how much you want, instead of a tour of everything

## Waiting on a Developer ID

- [ ] Sign with Developer ID and notarize releases, so new users don't have to click "Open Anyway" ([#8](https://github.com/Pallepadehat/WatchMyBattery/issues/8)). This needs a paid Apple Developer Program membership; until then, releases aren't notarized and `install.sh` handles the first launch.
