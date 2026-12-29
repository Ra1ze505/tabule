import AppKit
import Darwin
struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) {description = text}
}
func wait(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element,name as CFString,&value) == .success, let value else {return nil}
    return (value as! AXUIElement)
}
func event(_ code: CGKeyCode, _ down: Bool, _ flags: CGEventFlags) {
    let key = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
    key.flags = flags
    if code == 55 || code == 56 { key.type = .flagsChanged }
    key.post(tap: .cghidEventTap)
}
func tab() {
    event(48,true,.maskCommand)
    event(48,false,.maskCommand)
}
func cancel() {
    event(53,true,.maskCommand)
    event(53,false,.maskCommand)
    event(55,false,[])
}
func test() throws {
    guard AXIsProcessTrusted() else { throw Failure("Run from a terminal with Accessibility access") }
    let ws = NSWorkspace.shared
    let previous = ws.frontmostApplication
    guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: "app.tabule.switcher").first else {throw Failure("Tabule not running")}
    let fixture = Process()
    fixture.executableURL = URL(fileURLWithPath: ".build/TabuleFixture")
    try fixture.run()
    var held = false
    defer {
        if held { cancel() }
        if fixture.isRunning { fixture.terminate() }
        previous?.activate(options: [])
    }
    wait(1)
    let pid = fixture.processIdentifier
    let root = AXUIElementCreateApplication(pid)
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(root,kAXWindowsAttribute as CFString,&value)
    let windows = value as? [AXUIElement] ?? []
    guard windows.count == 2 else {throw Failure("fixture window count " + String(windows.count))}
    let testApp = NSRunningApplication(processIdentifier: pid)
    if ws.frontmostApplication?.processIdentifier != pid {
        _ = testApp?.activate(options: [])
        _ = AXUIElementSetAttributeValue(root, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        wait(0.65)
    }
    guard ws.frontmostApplication?.processIdentifier == pid else {throw Failure("fixture not active after activation")}
    func focus(_ target: AXUIElement) throws {
        _ = AXUIElementSetAttributeValue(target,kAXMainAttribute as CFString,kCFBooleanTrue)
        _ = AXUIElementPerformAction(target,kAXRaiseAction as CFString)
        wait(0.52)
        guard let current = element(root,kAXFocusedWindowAttribute),CFEqual(current,target) else {throw Failure("fixture focus")}
    }
    try focus(windows[1])
    try focus(windows[0])
    func visiblePanel() -> Bool {
        let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly,kCGNullWindowID) as? [[String:Any]] ?? []
        return list.contains {
            guard ($0[kCGWindowOwnerPID as String] as? pid_t) == running.processIdentifier,
                  let bounds = $0[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation:bounds) else {return false}
            return frame.width > 300 && frame.height > 100 && ($0[kCGWindowLayer as String] as? Int ?? 0) > 0
        }
    }
    guard ws.frontmostApplication?.processIdentifier == pid, !visiblePanel() else {throw Failure("unexpected front app or panel")}
    event(55,true,.maskCommand)
    held = true
    tab()
    wait(0.4)
    guard visiblePanel() else {throw Failure("overlay did not appear")}
    print("PASS Cmd+Tab shows Tabule panel")
    cancel()
    held = false
    wait(0.3)
    guard !visiblePanel(), ws.frontmostApplication?.processIdentifier == pid,
          let same = element(root,kAXFocusedWindowAttribute),CFEqual(same,windows[0]) else {throw Failure("Esc cancellation")}
    print("PASS Esc keeps original window")
    event(55,true,.maskCommand)
    held = true
    tab()
    wait(0.17)
    guard visiblePanel(),ws.frontmostApplication?.processIdentifier == pid else {throw Failure("second overlay")}
    tab()
    event(56,true,[.maskCommand,.maskShift])
    event(56,false,.maskCommand)
    wait(0.14)
    event(55,false,[])
    held = false
    wait(0.65)
    guard !visiblePanel(), ws.frontmostApplication?.processIdentifier == pid,
          let next = element(root,kAXFocusedWindowAttribute),CFEqual(next,windows[1]) else {throw Failure("Tab, Shift and Cmd release selected wrong window")}
    print("PASS Tab forward, Shift backward, release focuses the other same-title window")
    event(55,true,.maskCommand)
    tab()
    event(55,false,[])
    wait(0.5)
    guard !visiblePanel(), ws.frontmostApplication?.processIdentifier == pid,
          let back = element(root,kAXFocusedWindowAttribute),CFEqual(back,windows[0]) else {throw Failure("quick switch")}
    print("PASS quick switch back")

    // Shift must move *before* release. Moving right while Shift is down should
    // undo exactly that step. A deferred Shift implementation would lose it.
    event(55, true, .maskCommand)
    held = true
    tab()
    wait(0.18)
    guard visiblePanel(), ws.frontmostApplication?.processIdentifier == pid else {
        throw Failure("Shift test overlay")
    }
    event(56, true, [.maskCommand, .maskShift])
    wait(0.12)
    event(124, true, [.maskCommand, .maskShift])
    event(124, false, [.maskCommand, .maskShift])
    event(56, false, .maskCommand)
    event(55, false, [])
    held = false
    wait(0.55)
    guard !visiblePanel(), ws.frontmostApplication?.processIdentifier == pid,
          let afterShift = element(root, kAXFocusedWindowAttribute), CFEqual(afterShift, windows[1]) else {
        throw Failure("Shift did not move on press")
    }
    print("PASS Shift down takes one step before release")

    // Advance to the third card, then hold Shift long enough to reach the
    // first card and stay there. No system key-repeat events are posted.
    event(55, true, .maskCommand)
    held = true
    tab()
    wait(0.18)
    guard visiblePanel(), ws.frontmostApplication?.processIdentifier == pid else {
        throw Failure("Shift hold test overlay")
    }
    tab()
    event(56, true, [.maskCommand, .maskShift])
    wait(0.86)
    event(56, false, .maskCommand)
    guard visiblePanel(), ws.frontmostApplication?.processIdentifier == pid else {
        throw Failure("overlay dismissed during Shift hold")
    }
    event(55, false, [])
    held = false
    wait(0.55)
    guard !visiblePanel(), ws.frontmostApplication?.processIdentifier == pid,
          let afterHold = element(root, kAXFocusedWindowAttribute), CFEqual(afterHold, windows[1]) else {
        throw Failure("Shift hold did not stop at the first card")
    }
    print("PASS holding Shift stops on the original window")
}
do { try test() } catch {print("FAIL",error);exit(1)}
