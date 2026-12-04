import Foundation
import IOKit

/// Reads values from the System Management Controller, the chip that runs charging, fans and sensors. Read-only:
/// WatchMyBattery never writes to it (the charge limit goes through macOS, see ``ChargeLimitClient``).
final class SMCReader: @unchecked Sendable {
    private var connection: io_connect_t = 0
    private let lock = NSLock()

    init() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != IO_OBJECT_NULL else { return }
        defer { IOObjectRelease(service) }
        if IOServiceOpen(service, mach_task_self_, 0, &connection) != kIOReturnSuccess { connection = 0 }
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    /// A key holding a 32-bit float (`flt `), such as a temperature sensor's.
    func readFloat(_ key: String) -> Double? {
        guard let (type, bytes) = read(key), type == "flt ", bytes.count == 4 else { return nil }
        let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
        return Double(Float(bitPattern: bits))
    }

    private func read(_ key: String) -> (type: String, bytes: [UInt8])? {
        guard connection != 0, let code = Self.fourCharCode(key) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        var info = Parameters()
        info.key = code
        info.command = Command.keyInfo
        guard call(&info), info.result == 0 else { return nil }
        var value = Parameters()
        value.key = code
        value.keyInfo = info.keyInfo
        value.command = Command.readBytes
        guard call(&value), value.result == 0 else { return nil }
        let size = min(Int(info.keyInfo.dataSize), 32)
        let bytes = withUnsafeBytes(of: value.bytes) { Array($0.prefix(size)) }
        return (Self.string(from: info.keyInfo.dataType), bytes)
    }

    private func call(_ parameters: inout Parameters) -> Bool {
        var output = Parameters()
        var size = MemoryLayout<Parameters>.stride
        let result = IOConnectCallStructMethod(
            connection, Self.selector, &parameters, MemoryLayout<Parameters>.stride, &output, &size)
        parameters = output
        return result == kIOReturnSuccess
    }

    private static let selector: UInt32 = 2

    private enum Command {
        static let readBytes: UInt8 = 5
        static let keyInfo: UInt8 = 9
    }

    private static func fourCharCode(_ key: String) -> UInt32? {
        let bytes = Array(key.utf8)
        guard bytes.count == 4 else { return nil }
        return bytes.reduce(0) { $0 << 8 | UInt32($1) }
    }

    private static func string(from code: UInt32) -> String {
        String(decoding: [24, 16, 8, 0].map { UInt8((code >> $0) & 0xFF) }, as: UTF8.self)
    }

    /// The SMC's request and reply, laid out as the kernel driver expects (80 bytes).
    private struct KeyInfo {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }

    private struct Parameters {
        var key: UInt32 = 0
        var version: (UInt8, UInt8, UInt8, UInt8, UInt16) = (0, 0, 0, 0, 0)
        var limits: (UInt16, UInt16, UInt32, UInt32, UInt32) = (0, 0, 0, 0, 0)
        var keyInfo = KeyInfo()
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var command: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    }
}
