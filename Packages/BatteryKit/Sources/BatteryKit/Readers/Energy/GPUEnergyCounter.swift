import Darwin
import Foundation

/// The GPU's running energy total, from IOReport's energy model: a library that's part of macOS but not of its public
/// SDK, so it's looked up at runtime, and its absence just means no GPU readings. Subscribes to the one channel it
/// needs, so a reading takes a fraction of a millisecond.
final class GPUEnergyCounter {
    private typealias CopyChannelsInGroup = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
    private typealias CreateSubscription =
        @convention(c) (
            UnsafeRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?
        ) -> Unmanaged<CFTypeRef>?
    private typealias CreateSamples = @convention(c) (CFTypeRef, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias ChannelString = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias IntegerValue = @convention(c) (CFDictionary, Int32) -> Int64

    private let createSamples: CreateSamples
    private let integerValue: IntegerValue
    private let subscription: CFTypeRef
    private let channels: CFMutableDictionary
    /// Joules per unit the channel counts in.
    private let scale: Double

    static let channelName = "GPU Energy"

    init?() {
        guard let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW | RTLD_LOCAL),
            let copyChannels = dlsym(library, "IOReportCopyChannelsInGroup"),
            let createSubscription = dlsym(library, "IOReportCreateSubscription"),
            let createSamples = dlsym(library, "IOReportCreateSamples"),
            let channelName = dlsym(library, "IOReportChannelGetChannelName"),
            let unitLabel = dlsym(library, "IOReportChannelGetUnitLabel"),
            let integerValue = dlsym(library, "IOReportSimpleGetIntegerValue")
        else { return nil }
        let name = unsafeBitCast(channelName, to: ChannelString.self)
        let unit = unsafeBitCast(unitLabel, to: ChannelString.self)

        guard
            let group = unsafeBitCast(copyChannels, to: CopyChannelsInGroup.self)("Energy Model" as CFString, nil, 0, 0, 0)?
                .takeRetainedValue() as? [String: Any],
            let all = group["IOReportChannels"] as? [NSDictionary],
            let gpu = all.first(where: { (name($0 as CFDictionary)?.takeUnretainedValue() as String?) == Self.channelName }),
            let scale = Self.joules(perUnit: unit(gpu as CFDictionary)?.takeUnretainedValue() as String?)
        else { return nil }

        let wanted = NSMutableDictionary(dictionary: group)
        wanted["IOReportChannels"] = [gpu]
        var subscribed: Unmanaged<CFMutableDictionary>?
        guard
            let subscription = unsafeBitCast(createSubscription, to: CreateSubscription.self)(
                nil, wanted as CFMutableDictionary, &subscribed, 0, nil)?.takeRetainedValue(),
            let channels = subscribed?.takeRetainedValue()
        else { return nil }

        self.createSamples = unsafeBitCast(createSamples, to: CreateSamples.self)
        self.integerValue = unsafeBitCast(integerValue, to: IntegerValue.self)
        self.subscription = subscription
        self.channels = channels
        self.scale = scale
    }

    /// The GPU's energy since some point in the past, in joules; only the difference between two readings means
    /// anything.
    func joules() -> Double? {
        guard let samples = createSamples(subscription, channels, nil)?.takeRetainedValue() as? [String: Any],
            let channels = samples["IOReportChannels"] as? [NSDictionary], !channels.isEmpty
        else { return nil }
        let total = channels.reduce(Int64(0)) { $0 &+ integerValue($1 as CFDictionary, 0) }
        return Double(total) * scale
    }

    static func joules(perUnit unit: String?) -> Double? {
        switch unit?.trimmingCharacters(in: .whitespaces) {
        case "nJ": 1e-9
        case "uJ", "µJ": 1e-6
        case "mJ": 1e-3
        case "J": 1
        default: nil
        }
    }
}
