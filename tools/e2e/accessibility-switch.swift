// Reads or flips an app's switch in System Settings > Privacy & Security > Accessibility, which
// must be open: open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
// Turning a switch on asks for no password. Apps of the same name get a row each, top to bottom:
// accessibility-switch <app name> [<row> press]
import AppKit

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: AnyObject?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
}

func switches(named name: String, under element: AXUIElement, depth: Int = 0) -> [AXUIElement] {
    guard depth < 30 else { return [] }
    let children = attribute(element, "AXChildren") as? [AXUIElement] ?? []
    if children.contains(where: { attribute($0, "AXValue") as? String == name }) {
        return children.filter { attribute($0, "AXSubrole") as? String == "AXSwitch" }
    }
    return children.flatMap { switches(named: name, under: $0, depth: depth + 1) }
}

let arguments = Array(CommandLine.arguments.dropFirst())
let settings = NSRunningApplication.runningApplications(
    withBundleIdentifier: "com.apple.systempreferences"
).first
guard let name = arguments.first, let settings else {
    print(
        "usage: accessibility-switch <app name> [<row> press], with the list open in System Settings"
    )
    exit(2)
}
let app = AXUIElementCreateApplication(settings.processIdentifier)
func rows() -> [AXUIElement] {
    (attribute(app, "AXWindows") as? [AXUIElement] ?? []).flatMap {
        switches(named: name, under: $0)
    }
}
if arguments.count == 3, arguments[2] == "press", let row = Int(arguments[1]) {
    let found = rows()
    guard found.indices.contains(row) else {
        print("no row \(row); the list reloads for a moment after a change")
        exit(1)
    }
    AXUIElementPerformAction(found[row], "AXPress" as CFString)
    usleep(700_000)
}
let values = rows().map { (attribute($0, "AXValue") as? Int).map(String.init) ?? "?" }
print("switches: \(values.joined(separator: " "))")
