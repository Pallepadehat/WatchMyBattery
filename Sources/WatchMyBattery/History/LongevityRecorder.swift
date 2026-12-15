import BatteryKit
import Foundation
import OSLog
import Observation

/// Keeps the ``LongevityLog``: the battery's capacity in milliamp-hours, its cells and its resistance, a day at a time,
/// and every discharge, for Settings › Stats › Health's longevity pages.
///
/// It reads nothing on a schedule of its own: ``HistoryRecorder`` hands it the battery with every vitals reading
/// (every five minutes, plugged in or not) and every change of the level or the power source. Reading the pack is a
/// dozen registry lookups, a fraction of a millisecond. It's saved as JSON next to the history (a few kilobytes a
/// year of days, and the discharges): when a discharge ends, at most every half hour otherwise, and on quitting.
@Observable
final class LongevityRecorder {
    private(set) var log: LongevityLog
    /// Goes up whenever the log changes, for views that work something out from it once and keep it.
    private(set) var revision = 0

    /// Says when the cells have stayed apart for a few days (``CellBalance``), with the gap in volts.
    @ObservationIgnored var cellsDriftedApart: (Double) -> Void = { _ in }

    /// The log as it's being kept: ``log`` follows it only when there's something new to show, as the lowest level
    /// of the discharge under way changes all the time and nothing shows it.
    @ObservationIgnored private var working: LongevityLog
    @ObservationIgnored private let url: URL?
    @ObservationIgnored private var lastSaved = Date.distantPast

    private static let saveInterval: TimeInterval = 30 * 60

    /// `url` `nil` keeps it in memory only. A log with no discharges yet starts from those in `levels`.
    init(url: URL?, levels: [BatteryHistory.LevelPoint]) {
        self.url = url
        var log = url.map(LongevityLog.load(from:)) ?? LongevityLog()
        log.seedDischarges(from: levels)
        self.log = log
        working = log
    }

    // MARK: - Recording

    /// The level or the power source changed: follows the discharge under way.
    func track(_ snapshot: BatterySnapshot, at date: Date = Date()) {
        guard snapshot.hasBattery else { return }
        let before = working.discharges.count
        working.track(level: snapshot.percentage, isPluggedIn: snapshot.isPluggedIn, at: date)
        // A discharge ending is worth keeping at once; the lowest level of one under way can wait for the next reading.
        if working.discharges.count != before { publish(savingNow: true) }
    }

    /// A vitals reading: the pack's capacity and cells, and the resistance from this reading and the one before.
    func record(_ readings: BatteryReadings, snapshot: BatterySnapshot, at date: Date = Date()) {
        if let pack = BatteryPackReader.read() {
            working.record(pack, current: readings.current, at: date)
        }
        if let voltage = readings.voltage, let current = readings.current {
            working.record(
                ResistanceEstimate.Sample(date: date, voltage: voltage, current: current, level: snapshot.percentage, temperature: readings.temperature))
        }
        publish(savingNow: false)
        checkCellBalance()
    }

    /// Forgets everything, on disk too.
    func clear() {
        working.removeAll()
        publish(savingNow: true)
    }

    /// Writes what hasn't been saved yet, before the app quits.
    func flush() {
        save()
    }

    // MARK: - Cell balance

    @ObservationIgnored private var lastCellBalanceCheck: Date?

    private func checkCellBalance() {
        // Once a day is plenty: the balance is judged on days, not readings.
        let today = Calendar.current.startOfDay(for: Date())
        guard lastCellBalanceCheck != today else { return }
        lastCellBalanceCheck = today
        if case .uneven(let gap) = CellBalance(days: log.days) { cellsDriftedApart(gap) }
    }

    // MARK: - Saving

    private func publish(savingNow: Bool) {
        if log != working {
            log = working
            revision += 1
        }
        if savingNow || Date().timeIntervalSince(lastSaved) >= Self.saveInterval { save() }
    }

    private func save() {
        guard let url else { return }
        lastSaved = Date()
        do {
            try working.save(to: url)
        } catch {
            Logger.app.error("Couldn't save the battery's longevity log: \(error.localizedDescription, privacy: .public)")
        }
    }

    #if DEBUG
        /// Shows a made-up log, for previews.
        func preview(_ log: LongevityLog) {
            self.log = log
            working = log
            revision += 1
        }
    #endif
}
