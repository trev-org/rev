#if os(macOS)
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import RevCore

/// Holds process-scoped macOS IOKit power assertions via `IOPMAssertionCreateWithName`.
///
/// Assertions require no root privileges, `pmset`, or helper tools. Because IOKit ties each
/// assertion to this process's connection to `powerd`, macOS automatically releases all assertions
/// if Rev crashes or is force-quit, in addition to explicit release on Off, expiry, and quit.
///
/// Closed-lid (clamshell) sleep prevention without an external display is intentionally not
/// supported because overriding clamshell sleep on macOS requires root privileges.
final class IOKitPowerAssertionDriver: KeepAwakeAssertionDriver {
    private var activeIDs = Set<IOPMAssertionID>()

    deinit {
        for assertionID in activeIDs {
            _ = IOPMAssertionRelease(assertionID)
        }
        activeIDs.removeAll()
    }

    func acquire(mode: KeepAwakeAssertionMode, reason: String) -> KeepAwakeAssertionHandle? {
        let assertionType: String
        switch mode {
        case .preventDisplaySleep:
            assertionType = kIOPMAssertionTypePreventUserIdleDisplaySleep
        case .allowDisplaySleep:
            assertionType = kIOPMAssertionTypePreventUserIdleSystemSleep
        }

        var assertionID: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            assertionType as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason as CFString,
            &assertionID
        )
        guard status == kIOReturnSuccess else {
            NSLog("rev: IOPMAssertionCreateWithName(\(assertionType)) failed with status \(status)")
            return nil
        }

        activeIDs.insert(assertionID)
        return KeepAwakeAssertionHandle(rawValue: assertionID)
    }

    func release(_ handle: KeepAwakeAssertionHandle) {
        let assertionID = IOPMAssertionID(handle.rawValue)
        guard activeIDs.remove(assertionID) != nil else { return }
        let status = IOPMAssertionRelease(assertionID)
        if status != kIOReturnSuccess {
            NSLog("rev: IOPMAssertionRelease(\(assertionID)) failed with status \(status)")
        }
    }
}

private func powerSourceRunLoopCallback(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let monitor = Unmanaged<PowerSourceMonitor>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async { [weak monitor] in
        monitor?.notifyChange()
    }
}

/// Observes internal MacBook battery level and AC/battery power transitions via IOKit.ps.
/// Desktop Macs without an internal battery report `nil`.
final class PowerSourceMonitor {
    var onChange: ((KeepAwakeBatteryStatus?) -> Void)?
    private var runLoopSource: CFRunLoopSource?

    deinit {
        stop()
    }

    func start() {
        guard runLoopSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource(
            powerSourceRunLoopCallback,
            context
        )?.takeRetainedValue() else {
            NSLog("rev: failed to create IOKit power-source run loop source")
            return
        }
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func stop() {
        guard let source = runLoopSource else { return }
        runLoopSource = nil
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        CFRunLoopSourceInvalidate(source)
    }

    func currentBatteryStatus() -> KeepAwakeBatteryStatus? {
        Self.readCurrentBatteryStatus()
    }

    fileprivate func notifyChange() {
        onChange?(Self.readCurrentBatteryStatus())
    }

    static func readCurrentBatteryStatus() -> KeepAwakeBatteryStatus? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }

        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?
                .takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let type = description[kIOPSTypeKey] as? String,
               type != kIOPSInternalBatteryType {
                continue
            }
            guard let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maxCapacity = description[kIOPSMaxCapacityKey] as? Int,
                  maxCapacity > 0 else {
                continue
            }
            let percentage = min(
                max(Int((Double(current) / Double(maxCapacity) * 100.0).rounded()), 0),
                100
            )
            let powerState = description[kIOPSPowerSourceStateKey] as? String
            let isOnBatteryPower = powerState == kIOPSBatteryPowerValue
            return KeepAwakeBatteryStatus(
                percentage: percentage,
                isOnBatteryPower: isOnBatteryPower
            )
        }
        return nil
    }
}
#endif
