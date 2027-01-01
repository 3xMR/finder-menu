import Cocoa
import Carbon.HIToolbox

enum NativeMoveError: LocalizedError {
    case permission, automation, clipboard, focus, destination, shortcut

    var errorDescription: String? {
        switch self {
        case .permission:
            return NSLocalizedString("Allow Finder Menu in System Settings → Privacy & Security → Accessibility, then try Move again.", comment: "")
        case .automation:
            return NSLocalizedString("Allow Finder Menu to control Finder in System Settings → Privacy & Security → Automation.", comment: "")
        case .clipboard:
            return NSLocalizedString("Copy the items again before choosing Move.", comment: "")
        case .focus:
            return NSLocalizedString("Bring Finder to the front and finish editing any text before choosing Move.", comment: "")
        case .destination:
            return NSLocalizedString("Finder could not confirm the destination. Open the folder and press ⌥⌘V.", comment: "")
        case .shortcut:
            return NSLocalizedString("Move stopped. Check the copied items and press ⌥⌘V in the destination folder.", comment: "")
        }
    }
}

func matchesMoveDestination(_ path: String, insertionPath: String?) -> Bool {
    guard path.hasPrefix("/"), let insertionPath, insertionPath.hasPrefix("/") else { return false }
    // A Finder alias can report the resolved path, including for network mounts.
    func resolved(_ value: String) -> String {
        URL(fileURLWithPath: value, isDirectory: true).resolvingSymlinksInPath().path
    }
    return resolved(path) == resolved(insertionPath)
}

// Ask Finder which container will receive new items. AXDocument can be absent
// even for ordinary Finder windows. No user-provided text enters this script.
let insertionScript = """
tell application id "com.apple.finder"
    set destinationFolder to insertion location as alias
    return POSIX path of destinationFolder
end tell
"""

private func insertionPath() throws -> String {
    var error: NSDictionary?
    let result = NSAppleScript(source: insertionScript)?.executeAndReturnError(&error)
    if error?[NSAppleScript.errorNumber] as? Int == -1743 { throw NativeMoveError.automation }
    guard let path = result?.stringValue, error == nil else { throw NativeMoveError.destination }
    return path
}

private func editingText(_ pid: pid_t) -> Bool {
    var focus: CFTypeRef?
    var role: CFTypeRef?
    guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute as CFString, &focus) == .success,
          let focus, CFGetTypeID(focus) == AXUIElementGetTypeID(),
          AXUIElementCopyAttributeValue(focus as! AXUIElement, kAXRoleAttribute as CFString, &role) == .success,
          let name = role as? String else { return false }
    return [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(name)
}

func requestFinderMove(to path: String, generation: Int) throws {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
        throw NativeMoveError.focus
    }
    let history = MoveHistory(defaults: settings, finderPID: app.processIdentifier)
    guard !history.consumed(generation), copiedFiles(on: .general, generation: generation) != nil else { throw NativeMoveError.clipboard }
    guard AXIsProcessTrusted() else {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        throw NativeMoveError.permission
    }
    // Launch Services can briefly give the URL handler focus. Never steal
    // focus from another app or send a shortcut to an unverified destination.
    if NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() {
        app.activate(options: [])
    }
    let pid = app.processIdentifier
    for _ in 0..<10 {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { break }
        Thread.sleep(forTimeInterval: 0.03)
    }
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { throw NativeMoveError.focus }
    let target = try insertionPath()
    guard matchesMoveDestination(path, insertionPath: target) else { throw NativeMoveError.destination }
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
          let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
        throw NativeMoveError.shortcut
    }
    guard !editingText(pid), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
        throw NativeMoveError.focus
    }
    guard NSPasteboard.general.changeCount == generation, !history.consumed(generation) else {
        throw NativeMoveError.clipboard
    }
    // Send once, directly to Finder. Never retry or perform a filesystem move.
    for event in [down, up] {
        event.flags = [.maskCommand, .maskAlternate]
        event.postToPid(pid)
    }
    // Finder owns the result, including Stop in a conflict dialog.
    history.recordHandoff(generation)
}
