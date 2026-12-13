import CoreGraphics
import Foundation
import IOKit

/// DDC/CI over I2C for external displays on Apple Silicon (IOAVService, private API in IOKit).
enum ArmDDC {
    private typealias CreateFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias I2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private static let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
    private static let create: CreateFn? = dlsym(handle, "IOAVServiceCreateWithService").map { unsafeBitCast($0, to: CreateFn.self) }
    private static let writeI2C: I2CFn? = dlsym(handle, "IOAVServiceWriteI2C").map { unsafeBitCast($0, to: I2CFn.self) }
    private static let readI2C: I2CFn? = dlsym(handle, "IOAVServiceReadI2C").map { unsafeBitCast($0, to: I2CFn.self) }

    static let brightness: UInt8 = 0x10

    static var isAvailable: Bool { create != nil && writeI2C != nil && readI2C != nil }

    /// AV services for externally connected displays, in IORegistry order.
    static func externalServices() -> [CFTypeRef] {
        guard let create else { return [] }
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var services: [CFTypeRef] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            guard location == "External", let service = create(kCFAllocatorDefault, entry)?.takeRetainedValue() else { continue }
            services.append(service)
        }
        return services
    }

    @discardableResult
    static func write(_ service: CFTypeRef, command: UInt8, value: UInt16) -> Bool {
        guard let writeI2C else { return false }
        var packet: [UInt8] = [0x84, 0x03, command, UInt8(value >> 8), UInt8(value & 0xFF), 0]
        packet[5] = checksum(0x6E ^ 0x51, packet[0..<5])
        var result = kIOReturnError
        // Sending twice is what most DDC tools do; some monitors drop the first packet.
        for _ in 0..<2 {
            usleep(10_000)
            result = writeI2C(service, 0x37, 0x51, &packet, UInt32(packet.count))
        }
        return result == kIOReturnSuccess
    }

    static func read(_ service: CFTypeRef, command: UInt8) -> (current: UInt16, max: UInt16)? {
        guard let writeI2C, let readI2C else { return nil }
        var packet: [UInt8] = [0x82, 0x01, command, 0]
        packet[3] = checksum(0x6E, packet[0..<3])

        for _ in 0..<3 {
            var reply = [UInt8](repeating: 0, count: 11)
            usleep(10_000)
            guard writeI2C(service, 0x37, 0x51, &packet, UInt32(packet.count)) == kIOReturnSuccess else { continue }
            usleep(50_000)
            guard readI2C(service, 0x37, 0x51, &reply, UInt32(reply.count)) == kIOReturnSuccess else { continue }
            let maxValue = UInt16(reply[6]) << 8 | UInt16(reply[7])
            let current = UInt16(reply[8]) << 8 | UInt16(reply[9])
            if maxValue > 0, current <= maxValue { return (current, maxValue) }
        }
        return nil
    }

    private static func checksum(_ seed: UInt8, _ bytes: ArraySlice<UInt8>) -> UInt8 {
        bytes.reduce(seed) { $0 ^ $1 }
    }
}

/// Built-in display brightness (DisplayServices, private framework).
enum BuiltInBrightness {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getFn: GetFn? = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetFn.self) }
    private static let setFn: SetFn? = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetFn.self) }

    static func get(_ display: CGDirectDisplayID) -> Double? {
        guard let getFn else { return nil }
        var value: Float = 0
        return getFn(display, &value) == 0 ? Double(value) : nil
    }

    @discardableResult
    static func set(_ display: CGDirectDisplayID, _ value: Double) -> Bool {
        guard let setFn else { return false }
        return setFn(display, Float(value)) == 0
    }
}

/// Dims any display by scaling its gamma curve. Resets when MacPilot quits.
enum SoftwareDimming {
    static func set(_ display: CGDirectDisplayID, _ value: Double) {
        let factor = CGGammaValue(max(0.1, min(1, value)))
        CGSetDisplayTransferByFormula(display, 0, factor, 1, 0, factor, 1, 0, factor, 1)
    }

    static func resetAll() {
        CGDisplayRestoreColorSyncSettings()
    }
}
