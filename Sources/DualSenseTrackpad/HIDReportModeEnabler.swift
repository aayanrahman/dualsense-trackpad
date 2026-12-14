#if os(macOS)
import Foundation
import IOKit.hid
import os

/// Puts Sony controllers into their full input report mode so the touchpad works over Bluetooth.
///
/// A DualSense (or DualShock 4) connected over Bluetooth starts in a basic report mode
/// (report ID 0x01) that carries sticks and buttons but no touchpad or motion data. The
/// controller only switches to the full report (0x31 on DualSense, 0x11 on DualShock 4)
/// after the host reads its calibration feature report. Linux, SDL and Steam all do this read.
///
/// macOS normally does it too, but not reliably: on macOS 26.7 the controller was left in
/// basic mode, so `GCDualSenseGamepad` buttons worked while both touchpad slots stayed frozen
/// at (-1, 1) and the cursor never moved. Doing the read ourselves on every connection fixes
/// that, and it is harmless when macOS has already done it.
///
/// The device is opened non-exclusively, so GameController keeps receiving input as usual.
/// USB connections always send full reports and are skipped.
@MainActor
final class HIDReportModeEnabler {
    private struct SupportedModel {
        let productID: Int
        let calibrationReportID: Int
        let name: String
    }

    private static let sonyVendorID = 0x054C

    /// Calibration feature report IDs: 0x05 on DualSense, 0x02 on DualShock 4.
    private static let models: [SupportedModel] = [
        SupportedModel(productID: 0x0CE6, calibrationReportID: 0x05, name: "DualSense"),
        SupportedModel(productID: 0x0DF2, calibrationReportID: 0x05, name: "DualSense Edge"),
        SupportedModel(productID: 0x05C4, calibrationReportID: 0x02, name: "DualShock 4"),
        SupportedModel(productID: 0x09CC, calibrationReportID: 0x02, name: "DualShock 4 (2nd gen)"),
    ]

    private var manager: IOHIDManager?

    /// Starts watching for supported controllers. The matching callback fires once for each
    /// controller already connected and again on every reconnect (wake from sleep, power cycle).
    func start() {
        guard manager == nil else { return }

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [[String: Int]] = Self.models.map {
            [kIOHIDVendorIDKey: Self.sonyVendorID, kIOHIDProductIDKey: $0.productID]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            guard let context else { return }
            let enabler = Unmanaged<HIDReportModeEnabler>.fromOpaque(context).takeUnretainedValue()
            // Scheduled on the main run loop below, so this always runs on the main thread.
            MainActor.assumeIsolated {
                enabler.deviceMatched(device)
            }
        }, context)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if openResult != kIOReturnSuccess {
            AppLog.controller.error(
                "HID report mode enabler could not open the HID manager: \(Self.describe(openResult), privacy: .public)"
            )
        }
        self.manager = manager
    }

    func stop() {
        guard let manager else { return }
        IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = nil
    }

    private func deviceMatched(_ device: IOHIDDevice) {
        let productID = Self.intProperty(device, kIOHIDProductIDKey) ?? 0
        guard let model = Self.models.first(where: { $0.productID == productID }) else { return }

        let transport = IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String ?? "unknown"
        guard transport.caseInsensitiveCompare("Bluetooth") == .orderedSame else {
            AppLog.controller.info(
                "\(model.name, privacy: .public) connected over \(transport, privacy: .public); full reports are already on"
            )
            return
        }

        // Reading the calibration report is what flips the controller into full report mode.
        // The contents are not needed; GameController reads its own calibration.
        var buffer = [UInt8](repeating: 0, count: 64)
        buffer[0] = UInt8(model.calibrationReportID)
        var length = CFIndex(buffer.count)
        let result = IOHIDDeviceGetReport(
            device,
            kIOHIDReportTypeFeature,
            CFIndex(model.calibrationReportID),
            &buffer,
            &length
        )

        if result == kIOReturnSuccess {
            AppLog.controller.info(
                "Enabled full touchpad reports on \(model.name, privacy: .public) over Bluetooth (calibration report \(length, privacy: .public) bytes)"
            )
        } else {
            AppLog.controller.error(
                "Could not enable full touchpad reports on \(model.name, privacy: .public): \(Self.describe(result), privacy: .public)"
            )
        }
    }

    private static func intProperty(_ device: IOHIDDevice, _ key: String) -> Int? {
        (IOHIDDeviceGetProperty(device, key as CFString) as? NSNumber)?.intValue
    }

    private static func describe(_ result: IOReturn) -> String {
        "0x" + String(UInt32(bitPattern: result), radix: 16)
    }
}
#endif
