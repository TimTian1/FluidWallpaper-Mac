import Foundation
import IOKit.ps

final class PowerMonitor {
    private var source: CFRunLoopSource?
    private let update: () -> Void
    private(set) var onBattery = false

    init(update: @escaping () -> Void) {
        self.update = update
        readSource()
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.readSource()
            monitor.update()
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    private func readSource() {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let provider = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue()
        else { return }
        onBattery = (provider as String) == kIOPSBatteryPowerValue
    }

    deinit {
        if let source { CFRunLoopSourceInvalidate(source) }
    }
}
