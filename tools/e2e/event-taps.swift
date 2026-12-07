// Counts a process's event taps: event-taps <pid>
import CoreGraphics

guard let pid = CommandLine.arguments.dropFirst().first.flatMap({ pid_t($0) }) else {
    print("usage: event-taps <pid>")
    exit(2)
}
var count: UInt32 = 0
CGGetEventTapList(0, nil, &count)
var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
CGGetEventTapList(count, &taps, &count)
let own = taps.prefix(Int(count)).filter { $0.tappingProcess == pid }
print("taps \(own.count) enabled \(own.filter(\.enabled).count)")
