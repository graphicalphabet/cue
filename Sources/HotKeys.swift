import Carbon
import Foundation

/// System-wide shortcuts via Carbon hot keys. No Accessibility permission needed.
private func cueHotKeyHandler(_ next: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(event,
                                   EventParamName(kEventParamDirectObject),
                                   EventParamType(typeEventHotKeyID),
                                   nil,
                                   MemoryLayout<EventHotKeyID>.size,
                                   nil,
                                   &hotKeyID)
    guard status == noErr else { return status }
    let id = hotKeyID.id
    Task { @MainActor in HotKeys.shared?.fire(id) }
    return noErr
}

@MainActor
final class HotKeys {
    static var shared: HotKeys?

    private var actions: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef] = []
    private var nextID: UInt32 = 1

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), cueHotKeyHandler, 1, &spec, nil, nil)
        HotKeys.shared = self
    }

    /// keyCode: a kVK_ constant. modifiers: Carbon flags such as controlKey | optionKey.
    func register(_ keyCode: Int, _ modifiers: Int, _ action: @escaping () -> Void) {
        let id = nextID
        nextID += 1
        actions[id] = action
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4355_4521), id: id) // "CUE!"
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID, GetEventDispatcherTarget(), 0, &ref)
        if status == noErr, let ref {
            refs.append(ref)
        } else {
            print("Cue: couldn’t register hot key \(keyCode) (another app may be using it)")
        }
    }

    func fire(_ id: UInt32) {
        actions[id]?()
    }
}
