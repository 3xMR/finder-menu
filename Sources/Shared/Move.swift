import Cocoa

// Check only the advertised types while building the menu. Read paths on activation.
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
