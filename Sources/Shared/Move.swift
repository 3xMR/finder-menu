import Cocoa

// The menu and helper must agree on the entire selection and clipboard generation.
func copiedFiles(on board: NSPasteboard, generation: Int) -> [URL]? {
    guard board.changeCount == generation,
          let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
          !urls.isEmpty, urls.count == board.pasteboardItems?.count,
          board.changeCount == generation else { return nil }
    return urls
}

func menuGroup(_ id: String) -> Int {
    switch id {
    case "new-file", "move": return 0
    case "terminal", "open-with": return 1
    case "copy-path", "copy-name": return 2
    default: return 3
    }
}

func moveMenuTitle(for files: [URL]) -> String? {
    guard let first = files.first else { return nil }
    if files.count > 1 {
        return String(format: NSLocalizedString("Move %@ Items Here", comment: ""), files.count.formatted())
    }

    // Keep the extension visible and avoid splitting composed characters.
    let name = first.lastPathComponent.components(separatedBy: .controlCharacters).joined(separator: " ")
    let label = name.count > 40 ? String(name.prefix(24)) + "…" + name.suffix(15) : name
    return String(format: NSLocalizedString("Move “%@” Here", comment: ""), label)
}

// Clipboard counts can repeat after login. Scope the last handoff to the
// running Finder instance and never persist filenames or clipboard contents.
struct MoveHistory {
    let defaults: UserDefaults
    let finderPID: pid_t
    private let key = "LastFinderMove"

    func consumed(_ generation: Int) -> Bool {
        guard let last = defaults.dictionary(forKey: key),
              let uptime = last["uptime"] as? Double,
              uptime <= ProcessInfo.processInfo.systemUptime else { return false }
        return last["pid"] as? Int == Int(finderPID) && last["generation"] as? Int == generation
    }

    func recordHandoff(_ generation: Int) {
        defaults.set(["pid": Int(finderPID), "uptime": ProcessInfo.processInfo.systemUptime, "generation": generation], forKey: key)
    }
}
