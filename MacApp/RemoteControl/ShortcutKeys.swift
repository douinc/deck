import Carbon.HIToolbox

/// ⌃⌥1 to ⌃⌥9 from any app, one for each computer in the dock.
final class ShortcutKeys {
    var onPress: ((Int) -> Void)?

    private var keys: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x4445_434B   // 'DECK'

    /// Registers the first `count` shortcuts, replacing earlier ones.
    func register(_ count: Int) {
        let count = min(count, RemoteInputCapture.digitKeyCodes.count)
        guard count != keys.count else { return }
        installHandler()
        keys.forEach { UnregisterEventHotKey($0) }
        keys = []
        for index in 0..<count {
            var key: EventHotKeyRef?
            RegisterEventHotKey(UInt32(RemoteInputCapture.digitKeyCodes[index]), UInt32(controlKey | optionKey),
                                EventHotKeyID(signature: Self.signature, id: UInt32(index)),
                                GetApplicationEventTarget(), 0, &key)
            if let key { keys.append(key) }
        }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, let context else { return OSStatus(eventNotHandledErr) }
            Unmanaged<ShortcutKeys>.fromOpaque(context).takeUnretainedValue().onPress?(Int(id.id))
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
