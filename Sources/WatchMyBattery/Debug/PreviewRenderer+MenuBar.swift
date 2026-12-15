#if DEBUG
    import AppKit
    import BatteryKit
    import SwiftUI

    /// The menu bar icon, in every style and motion, and the AirPods card.
    extension PreviewRenderer {
        // MARK: - AirPods card

        /// The AirPods card, for a few kinds of headphones, in dark and light, and one on its own for the README.
        static func renderAccessoryCards(to folder: URL) {
            let cards: [Accessory] = [
                AccessoryMonitor.samples[0],
                Accessory(
                    id: "a", name: "Patrick’s AirPods", kind: .earbuds,
                    parts: [.init(role: .left, percentage: 100), .init(role: .right, percentage: 97), .init(role: .case, percentage: 12)],
                    productID: 0x201B, vendorID: 0x004C),
                Accessory(
                    id: "b", name: "AirPods Max", kind: .headphones, parts: [.init(role: .single, percentage: 38, isCharging: true)],
                    productID: 0x201F, vendorID: 0x004C),
                Accessory(
                    id: "c", name: "Gym", kind: .earbuds,
                    parts: [.init(role: .left, percentage: 9), .init(role: .right, percentage: 26), .init(role: .case, percentage: 55)],
                    productID: 0x201D, vendorID: 0x004C),
                Accessory(
                    id: "d", name: "Beats Studio Pro", kind: .headphones, parts: [.init(role: .single, percentage: 72)], productID: 0x2017,
                    vendorID: 0x004C),
            ]
            for scheme in schemes {
                let sheet = VStack(spacing: 22) {
                    ForEach(cards) { card($0, scheme: scheme) }
                }
                .previewBackdrop()
                .environment(\.colorScheme, scheme)
                save(sheet, to: folder.appending(path: "card-\(suffix(scheme)).png"))

                let single = card(cards[0], scheme: scheme)
                    .previewBackdrop()
                    .environment(\.colorScheme, scheme)
                save(single, to: folder.appending(path: "airpods-card-\(suffix(scheme)).png"))
            }
        }

        /// The card as it slides in, on its own background and with its shadow.
        private static func card(_ accessory: Accessory, scheme: ColorScheme) -> some View {
            AccessoryCard(accessory: accessory, fillsOnAppear: false)
                .background(scheme == .dark ? Color(white: 0.17) : Color(white: 0.96))
                .clipShape(.rect(cornerRadius: AccessoryCardWindow.cornerRadius, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
        }

        // MARK: - Menu bar icons

        /// Menu bar icons, every state and style, on a dark and a light bar.
        static func renderMenuBarIcons(to folder: URL) {
            let iconStyles: [(MenuBarIconStyle, insidePercentage: Bool)] = [(.battery, false), (.battery, true), (.ring, false), (.textOnly, false)]
            let settings = AppSettings(defaults: UserDefaults(suiteName: "preview")!)
            // Text only shows the percentage; the others just the icon, to see it on its own.
            settings.menuBarLabel = .none
            let snapshots = [
                BatterySnapshot(percentage: 100, powerSource: .powerAdapter, chargeState: .charged, timeRemaining: nil),
                BatterySnapshot(percentage: 64, powerSource: .battery, chargeState: .discharging, timeRemaining: 3600),
                BatterySnapshot(percentage: 35, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 3600),
                BatterySnapshot(percentage: 80, powerSource: .powerAdapter, chargeState: .notCharging, timeRemaining: nil),
                BatterySnapshot(percentage: 9, powerSource: .battery, chargeState: .discharging, timeRemaining: 600),
                BatterySnapshot(percentage: 50, powerSource: .battery, chargeState: .discharging, timeRemaining: 600, isLowPowerModeOn: true),
            ]
            var rows: [(items: [MenuBarItem], dark: Bool)] = []
            for (style, inside) in iconStyles {
                settings.menuBarIconStyle = style
                settings.showsPercentageInside = inside
                for usesColor in [true, false] {
                    settings.usesColor = usesColor
                    for dark in [true, false] {
                        rows.append((snapshots.map { MenuBarItem(snapshot: $0, settings: settings, watts: nil, drawsForDarkBar: dark) }, dark))
                    }
                }
            }
            let sheet = VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { row in
                    MenuBarStrip(dark: rows[row].dark, spacing: 18) {
                        ForEach(rows[row].items.indices, id: \.self) { index in
                            MenuBarItemView(item: rows[row].items[index])
                        }
                    }
                }
            }
            save(sheet.frame(width: 400), to: folder.appending(path: "icons.png"))
        }

        // MARK: - Motions

        /// Every motion, frame by frame: in the battery (coloured and not) and the ring, on a dark and a light bar.
        static func renderMotions(to folder: URL) {
            let charging = BatterySnapshot(percentage: 45, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 3600)
            // Charging to 80%: the glint settles at the target instead of running on to the terminal.
            let toTarget = BatterySnapshot(percentage: 45, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 3600, chargeTarget: 80)
            let trickling = BatterySnapshot(percentage: 77, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 600, chargeTarget: 80)
            let holding = BatterySnapshot(percentage: 80, powerSource: .powerAdapter, chargeState: .notCharging, timeRemaining: nil, chargeTarget: 80)
            let motions: [(BatterySnapshot, MenuBarMotion)] = [
                (charging, .flow(level: 0.45, target: 1)), (toTarget, .flow(level: 0.45, target: 0.8)), (charging, .liquid), (charging, .stripes),
                (trickling, .calmLiquid), (trickling, .slowPulse), (holding, .stillWater), (holding, .heartbeat), (holding, .breathing),
            ]
            // Nine frames, evenly through the motion's cycle.
            let phases = stride(from: 0, to: 1, by: 1.0 / 9).map { $0 }
            var rows: [(frames: [NSImage], dark: Bool)] = []
            for (snapshot, motion) in motions {
                for (style, usesColor, dark) in [(MenuBarIconStyle.battery, true, true), (.battery, false, false), (.ring, true, true)] {
                    let frames = phases.map { phase in
                        var icon = BatteryIcon(snapshot: snapshot, style: style, usesColor: usesColor, drawsForDarkBar: dark)
                        icon.motion = motion
                        icon.animationPhase = phase
                        return icon.image()
                    }
                    rows.append((frames, dark))
                }
            }
            let sheet = VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { row in
                    MenuBarStrip(dark: rows[row].dark, spacing: 10) {
                        ForEach(rows[row].frames.indices, id: \.self) { index in
                            let frame = rows[row].frames[index]
                            Image(nsImage: frame).renderingMode(frame.isTemplate ? .template : .original)
                        }
                    }
                }
            }
            save(sheet.frame(width: 340), to: folder.appending(path: "glint.png"))
        }
    }

    /// A row of menu bar items on a dark or a light bar, the full width of the sheet.
    private struct MenuBarStrip<Content: View>: View {
        let dark: Bool
        let spacing: CGFloat
        @ViewBuilder let content: Content

        var body: some View {
            HStack(spacing: spacing) { content }
                .foregroundStyle(dark ? .white : .black)
                .padding(8)
                .frame(maxWidth: .infinity)
                .background(dark ? Color(white: 0.15) : Color(white: 0.88))
                .environment(\.colorScheme, dark ? .dark : .light)
        }
    }
#endif
