import AppKit
import Carbon

/// The ⌃⌥ shortcuts, from any app. Carbon hot keys need no Accessibility permission.
/// Registered only while a ride exists, so ⌃⌥ combinations are never taken from other apps for nothing.
@MainActor
final class HotKeys {
    enum Action: UInt32, CaseIterable {
        case pause = 1, toggleBar, gearUp, gearDown, sprint, rpeRise, openSprintShift

        var keyCode: UInt32 {
            switch self {
            case .pause: return UInt32(kVK_Space)
            case .toggleBar: return UInt32(kVK_ANSI_B)
            case .gearUp: return UInt32(kVK_UpArrow)
            case .gearDown: return UInt32(kVK_DownArrow)
            case .sprint: return UInt32(kVK_ANSI_S)
            case .rpeRise: return UInt32(kVK_ANSI_R)
            case .openSprintShift: return UInt32(kVK_ANSI_V)
            }
        }

        var title: String {
            switch self {
            case .pause: return "⌃⌥Space  Pause / resume"
            case .toggleBar: return "⌃⌥B  Show / hide the bar"
            case .gearUp: return "⌃⌥↑  Gear up"
            case .gearDown: return "⌃⌥↓  Gear down"
            case .sprint: return "⌃⌥S  Sprint / recovery gear"
            case .rpeRise: return "⌃⌥R  Log RPE rise"
            case .openSprintShift: return "⌃⌥V  Back to SprintShift"
            }
        }
    }

    var handler: (Action) -> Void = { _ in }
    private var refs: [Action: EventHotKeyRef] = [:]
    private(set) var taken: Set<Action> = []
    private var eventHandler: EventHandlerRef?
    private static let signature: OSType = 0x5353_4F56 // "SSOV"

    var isRegistered: Bool { !refs.isEmpty }

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard err == noErr, id.signature == HotKeys.signature, let action = Action(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            let keys = Unmanaged<HotKeys>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated { keys.handler(action) }
            return noErr
        }, 1, &spec, me, &eventHandler)
    }

    /// Registers every shortcut; one another app owns is left out and listed in `taken`.
    func register() {
        guard refs.isEmpty else { return }
        taken = []
        for action in Action.allCases {
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(action.keyCode, UInt32(controlKey | optionKey),
                                             EventHotKeyID(signature: Self.signature, id: action.rawValue),
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs[action] = ref } else { taken.insert(action) }
        }
    }

    func unregister() {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs = [:]
    }
}
