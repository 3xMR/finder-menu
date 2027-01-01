import Cocoa

func testMoveDestination() {
    let path = "/Users/example/Work & Files"
    check(matchesMoveDestination(path, insertionPath: path + "/"), "folder with trailing slash")
    check(!matchesMoveDestination(path, insertionPath: nil), "missing target")
    check(!matchesMoveDestination(path, insertionPath: path.lowercased()), "different case")
    check(!matchesMoveDestination(path, insertionPath: "/Users/example/Other"), "different tab")
    check(!matchesMoveDestination(path, insertionPath: "file://other/Users/example/Work & Files"), "non-path")
    check(matchesMoveDestination("/", insertionPath: "/"), "root")
    check(!matchesMoveDestination(path, insertionPath: path + "/child"), "nested folder")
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

func testMoveTitles() {
    func file(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/" + name) }
    checkEqual(moveMenuTitle(for: []), nil)
    checkEqual(moveMenuTitle(for: [file("Report.xlsx")]), "Move “Report.xlsx” Here")
    checkEqual(moveMenuTitle(for: [file("Tax 100%")]), "Move “Tax 100%” Here")
    checkEqual(moveMenuTitle(for: [file("First\nSecond")]), "Move “First Second” Here")
    checkEqual(moveMenuTitle(for: [file("a"), file("b"), file("c")]), "Move 3 Items Here")
    let long = String(repeating: "🍎", count: 40) + ".xlsx"
    let short = String(repeating: "🍎", count: 24) + "…" + String(repeating: "🍎", count: 10) + ".xlsx"
    checkEqual(moveMenuTitle(for: [file(long)]), "Move “\(short)” Here")
}

func testSingleUseMove() throws {
    let suite = "FinderMenuTests.\(UUID().uuidString)"
    let helper = UserDefaults(suiteName: suite)!
    defer { helper.removePersistentDomain(forName: suite) }
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let url = URL(fileURLWithPath: try makeTempFolder())
    board.clearContents()
    check(board.writeObjects([url as NSURL]), "copy failed")
    let first = board.changeCount
    let history = MoveHistory(defaults: helper, finderPID: 123)
    check(!history.consumed(first), "first copy hidden before handoff")
    history.recordHandoff(first)
    let menu = MoveHistory(defaults: UserDefaults(suiteName: suite)!, finderPID: 123)
    check(menu.consumed(first), "menu still available after handoff")
    check(history.consumed(first), "helper would accept duplicate request")
    checkEqual(copiedFiles(on: board, generation: first)?.first?.path, url.path)
    check(!MoveHistory(defaults: helper, finderPID: 456).consumed(first),
          "reused clipboard count hidden in a new Finder session")
    board.clearContents()
    check(board.writeObjects([url as NSURL]), "recopy failed")
    check(!menu.consumed(board.changeCount), "copying the same item again should restore Move")
}
