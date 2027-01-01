import Cocoa

func testMove() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: try makeTempFolder())
    let dest = root.appendingPathComponent("dest")
    let folder = root.appendingPathComponent("folder")
    let file = root.appendingPathComponent("a & b.txt")
    let child = folder.appendingPathComponent("child")
    for dir in [dest, child] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
    let bytes = Data("contents".utf8)
    try bytes.write(to: file)
    let conflict = dest.appendingPathComponent(file.lastPathComponent)
    try Data().write(to: conflict)
    do {
        try moveFiles([folder, file], into: dest)
        check(false, "accepted conflict")
    } catch { }
    check(fm.fileExists(atPath: folder.path), "partial move on conflict")
    checkEqual(try Data(contentsOf: conflict), Data())
    try fm.removeItem(at: conflict)
    do {
        try moveFiles([folder], into: child)
        check(false, "accepted recursive move")
    } catch { }
    try moveFiles([folder, file], into: dest)
    check(!fm.fileExists(atPath: folder.path) && !fm.fileExists(atPath: file.path), "originals remain")
    check(fm.fileExists(atPath: dest.appendingPathComponent("folder/child").path), "folder missing")
    checkEqual(try Data(contentsOf: conflict), bytes)
}

func testMoveMenu() throws {
    checkEqual(menuItems.map { menuGroup($0.id) }, [0, 0, 1, 1, 2, 2, 3])
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.clearContents()
    let url = URL(fileURLWithPath: try makeTempFolder())
    check(board.writeObjects([url as NSURL]), "could not populate private pasteboard")
    let generation = board.changeCount
    checkEqual(copiedFiles(on: board, generation: generation)?.map(\.path), [url.path])
    board.clearContents()
    board.writeObjects([url as NSURL])
    check(copiedFiles(on: board, generation: generation) == nil, "accepted changed clipboard")
    board.clearContents()
    board.setString(url.path, forType: .string)
    check(copiedFiles(on: board, generation: board.changeCount) == nil, "accepted text")
}
