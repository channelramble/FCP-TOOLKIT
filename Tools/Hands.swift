import AppKit
import ApplicationServices

/// Real mouse clicks and key presses, for the one thing accessibility cannot show: where typed text lands after somebody has chosen a command.
///
///   swiftc -O Tools/Hands.swift -o hands && codesign -s - hands
///   hands front <bundle id>                              its processes, which of them is active, and their windows
///   hands menu [--reveal] <bundle id> <menu> <item> …    clicks through a menu, then puts the pointer back. The app has to be in front.
///                                                        Titles without their dots. In full screen --reveal brings the menu bar first.
///   hands keys <bundle id> <word> …                      types while that app is in front, and nothing otherwise. A word is esc, return,
///                                                        tab, delete, a shortcut such as cmd+shift+j, or text.
///
/// Only with nobody at the Mac, and with the open project checked in the same step: see `Tools/remote/untouched.sh`.
@main struct Hands {
    static let source = CGEventSource(stateID: .hidSystemState)

    static func main() {
        var words = Array(CommandLine.arguments.dropFirst())
        let mode = words.isEmpty ? "" : words.removeFirst(), reveals = words.first == "--reveal"
        if reveals { words.removeFirst() }
        guard let bundle = words.first else { return end("front | menu | keys, and a bundle identifier", 2) }
        let rest = Array(words.dropFirst())
        switch mode {
        case "front":
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundle) {
                let windows = attribute(element(app), "AXWindows") as? [AXUIElement] ?? []
                print("\(app.processIdentifier) \(app.bundleURL?.lastPathComponent ?? "") active=\(app.isActive) windows=\(windows.map(title))")
            }
        case "menu":
            guard rest.count > 1, let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first(where: \.isActive) else { return end("not in front", 1) }
            click(rest, in: element(app), reveals: reveals)
        case "keys":
            for word in rest { press(word, in: bundle); usleep(40_000) }
        default: end("front | menu | keys", 2)
        }
    }

    static func end(_ said: String, _ code: Int32) { print(said); exit(code) }

    // MARK: Keys

    static let codes: [String: CGKeyCode] = ["esc": 53, "return": 36, "tab": 48, "delete": 51, "a": 0, "c": 8, "j": 38, "v": 9, "z": 6]

    static func press(_ word: String, in bundle: String) {
        let parts = word.split(separator: "+").map(String.init)
        if parts.count > 1, let code = codes[parts[parts.count - 1]] {
            let named: [String: CGEventFlags] = ["cmd": .maskCommand, "shift": .maskShift, "alt": .maskAlternate, "ctrl": .maskControl]
            send(code, nil, parts.dropLast().reduce(into: CGEventFlags()) { $0.formUnion(named[$1] ?? []) }, bundle)
        } else if word.count > 1, let code = codes[word] { send(code, nil, [], bundle) } else { for letter in word { send(0, String(letter), [], bundle) } }
    }

    /// Looked at before every single key: what is typed must never land in another program.
    static func send(_ code: CGKeyCode, _ text: String?, _ flags: CGEventFlags, _ bundle: String) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        guard let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == bundle, front.isActive else { return end("not in front, nothing typed", 1) }
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            event.flags = flags
            if let text { let units = Array(text.utf16); event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units) }
            event.post(tap: .cghidEventTap)
            usleep(12_000)
        }
    }

    // MARK: Mouse

    static func click(_ path: [String], in app: AXUIElement, reveals: Bool) {
        let home = CGEvent(source: nil)?.location ?? .zero
        var at = home
        if reveals { glide(&at, to: CGPoint(x: 700, y: 0)); usleep(1_200_000) }
        guard let bar = attribute(app, "AXMenuBar") else { return end("no menu bar", 1) }
        var level = children(bar as! AXUIElement)
        for (depth, name) in path.enumerated() {
            guard let item = level.first(where: { title($0) == name || title($0) == name + "…" }) else {
                // An open menu is closed again by a click beside it.
                if depth > 0 { mouse(.leftMouseDown, home); mouse(.leftMouseUp, home) }
                return end("no \(name) among \(level.map(title).filter { !$0.isEmpty })", 1)
            }
            let place = frame(item), middle = CGPoint(x: place.midX, y: place.midY)
            // Sideways into a submenu, or it closes.
            if depth > 1 { glide(&at, to: CGPoint(x: place.minX + 12, y: at.y)) }
            glide(&at, to: middle)
            usleep(120_000)
            if depth == 0 || depth == path.count - 1 { mouse(.leftMouseDown, middle); usleep(60_000); mouse(.leftMouseUp, middle) }
            usleep(450_000)
            level = children(item).first.map(children) ?? []
        }
        mouse(.mouseMoved, home)
        print("clicked \(path.joined(separator: " > "))")
    }

    static func mouse(_ type: CGEventType, _ point: CGPoint) { CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap) }

    static func glide(_ from: inout CGPoint, to: CGPoint) {
        for step in 1...12 {
            let part = CGFloat(step) / 12
            mouse(.mouseMoved, CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part))
            usleep(12_000)
        }
        from = to
    }

    // MARK: Accessibility

    static func element(_ app: NSRunningApplication) -> AXUIElement {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 3)
        return element
    }
    static func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? { var value: AnyObject?; AXUIElementCopyAttributeValue(element, name as CFString, &value); return value }
    static func children(_ element: AXUIElement) -> [AXUIElement] { attribute(element, "AXChildren") as? [AXUIElement] ?? [] }
    static func title(_ element: AXUIElement) -> String { attribute(element, "AXTitle") as? String ?? "" }
    static func frame(_ element: AXUIElement) -> CGRect {
        var origin = CGPoint.zero, size = CGSize.zero
        if let value = attribute(element, "AXPosition") { AXValueGetValue(value as! AXValue, .cgPoint, &origin) }
        if let value = attribute(element, "AXSize") { AXValueGetValue(value as! AXValue, .cgSize, &size) }
        return CGRect(origin: origin, size: size)
    }
}
