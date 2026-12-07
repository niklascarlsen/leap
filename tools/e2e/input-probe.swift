// Posts a marked, empty modifier change at the HID level and reports how long it takes to
// come out behind every event tap of the session. A tap that holds input up shows as
// "NOT delivered": input-probe [seconds to wait, default 1]
import CoreGraphics
import Foundation

let marker: Int64 = 0x1EA9
nonisolated(unsafe) var received: Double?
let callback: CGEventTapCallBack = { _, _, event, _ in
    if event.getIntegerValueField(.eventSourceUserData) == marker, received == nil {
        received = ProcessInfo.processInfo.systemUptime
    }
    return Unmanaged.passUnretained(event)
}
guard
    let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
        eventsOfInterest: CGEventMask(1) << CGEventType.flagsChanged.rawValue,
        callback: callback, userInfo: nil),
    let event = CGEvent(source: CGEventSource(stateID: .hidSystemState))
else {
    print("no event tap; does the terminal have Accessibility permission?")
    exit(2)
}
CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
event.type = .flagsChanged
event.flags = []
event.setIntegerValueField(.eventSourceUserData, value: marker)
let limit = CommandLine.arguments.dropFirst().first.flatMap(Double.init) ?? 1
let posted = ProcessInfo.processInfo.systemUptime
event.post(tap: .cghidEventTap)
while received == nil, ProcessInfo.processInfo.systemUptime - posted < limit {
    CFRunLoopRunInMode(.defaultMode, 0.01, true)
}
if let received {
    print("delivered in \(Int(((received - posted) * 1000).rounded())) ms")
} else {
    print("NOT delivered within \(limit) s")
    exit(1)
}
