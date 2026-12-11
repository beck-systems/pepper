import CoreFoundation
import Foundation

/// Lightweight cross-process Darwin notification helper for sub-millisecond signaling
/// between WhisperKeyboard (extension) and backgrounded WhisperiOS (host app).
enum DarwinNotify {
    static let cmdStartRecording = "com.runyourluck.whisperios.cmd.startRecording"
    static let cmdStopRecording = "com.runyourluck.whisperios.cmd.stopRecording"
    static let cmdCancelRecording = "com.runyourluck.whisperios.cmd.cancelRecording"
    static let cmdConsumePending = "com.runyourluck.whisperios.cmd.consumePending"
    static let evtStateChanged = "com.runyourluck.whisperios.evt.stateChanged"

    static func post(_ name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(name as CFString),
            nil,
            nil,
            true
        )
    }

    static func observe(_ name: String, observer: AnyObject, callback: @escaping () -> Void) {
        let box = CallbackBox(callback: callback)
        let key = ObjectIdentifier(observer)
        BoxRegistry.shared.register(box, for: key, name: name)

        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let rawPtr = Unmanaged.passUnretained(box).toOpaque()
        CFNotificationCenterAddObserver(
            center,
            rawPtr,
            { _, rawObserver, _, _, _ in
                guard let rawObserver else { return }
                let box = Unmanaged<CallbackBox>.fromOpaque(rawObserver).takeUnretainedValue()
                DispatchQueue.main.async {
                    box.callback()
                }
            },
            name as CFString,
            nil,
            .deliverImmediately
        )
    }

    static func removeAll(for observer: AnyObject) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let boxes = BoxRegistry.shared.removeAll(for: ObjectIdentifier(observer))
        for box in boxes {
            let rawPtr = Unmanaged.passUnretained(box).toOpaque()
            CFNotificationCenterRemoveEveryObserver(center, rawPtr)
        }
    }
}

private final class CallbackBox {
    let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
}

private final class BoxRegistry: @unchecked Sendable {
    static let shared = BoxRegistry()
    private let lock = NSLock()
    private var storage: [ObjectIdentifier: [CallbackBox]] = [:]

    func register(_ box: CallbackBox, for owner: ObjectIdentifier, name: String) {
        lock.lock()
        storage[owner, default: []].append(box)
        lock.unlock()
    }

    func removeAll(for owner: ObjectIdentifier) -> [CallbackBox] {
        lock.lock()
        let removed = storage.removeValue(forKey: owner) ?? []
        lock.unlock()
        return removed
    }
}
