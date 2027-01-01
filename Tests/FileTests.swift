import Foundation

func testValidFilenames() {
    for name in ["notes.md", ".env", "Makefile", "a b.txt", "...", "  padded.txt  ", "colon:name"] {
        check(isValidFilename(name), "\(name.debugDescription) should be allowed")
    }
    // Empty names, and anything that would point outside the folder.
    for name in ["", "   ", "\n", ".", "..", " .. ", "/", "a/b", "../x", "/etc/hosts"] {
        check(!isValidFilename(name), "\(name.debugDescription) should be rejected")
    }
}

// Test shared encoding without touching the actual Finder Menu preferences.
func testDocumentTemplateMetadata() {
    let old = FileTemplate(id: "old-template", filename: "notes.txt")
    checkEqual(decodeFileTemplate(["id": old.id, "filename": old.filename]), old)
    check(encodeFileTemplate(old)["hasDocument"] == nil, "empty templates keep their original format")
    let document = FileTemplate(filename: "Untitled.xlsx", hasDocument: true)
    checkEqual(decodeFileTemplate(encodeFileTemplate(document)), document)
    check(decodeFileTemplate(["id": "../invalid", "filename": "bad.docx", "hasDocument": true]) == nil,
          "document identifiers must be UUIDs")
    check(decodeFileTemplate(["id": document.id, "filename": "bad.docx", "hasDocument": "true"]) == nil,
          "malformed document metadata must not become an empty template")

    let source = URL(fileURLWithPath: "/tmp/workbook.xlsx")
    checkEqual(documentTemplateFilename("My Workbook", matching: source), "My Workbook.xlsx")
    checkEqual(documentTemplateFilename("  My Workbook.XLSX  ", matching: source), "My Workbook.XLSX")
    checkEqual(documentTemplateFilename("My Workbook.docx", matching: source), nil)
    checkEqual(documentTemplateFilename("../bad", matching: source), nil)
    checkEqual(documentTemplateFilename(".", matching: source), nil)
}

func testDocumentTemplateStorage() throws {
    let root = URL(fileURLWithPath: try makeTempFolder(), isDirectory: true)
    let store = DocumentTemplateStorage(directory: root.appendingPathComponent("templates", isDirectory: true))
    let source = root.appendingPathComponent("source.xlsx")
    let original = Data([0x50, 0x4b, 0x03, 0x04, 0x00, 0xff, 0x7f])
    try original.write(to: source)

    let document = FileTemplate(filename: "Untitled.xlsx", hasDocument: true)
    try store.importDocument(from: source, for: document)
    checkEqual(try store.contents(for: document), original)

    // Managed bytes are independent of changes to (or loss of) the original document.
    let changed = Data([0x11, 0x22])
    try changed.write(to: source)
    let imported = try store.contents(for: document)
    checkEqual(imported, original)

    // Document creation uses the same non-overwriting path as ordinary blank files.
    let destination = root.appendingPathComponent(document.filename)
    try writeNewFile(imported, to: destination)
    checkEqual(try Data(contentsOf: destination), original)
    do {
        try writeNewFile(changed, to: destination)
        check(false, "writing over an existing document succeeded")
    } catch { }
    checkEqual(try Data(contentsOf: destination), original)
    let nextName = unusedFilename(document.filename, in: root.path)
    checkEqual(nextName, "Untitled 2.xlsx")
    try writeNewFile(imported, to: root.appendingPathComponent(nextName))
    checkEqual(try Data(contentsOf: root.appendingPathComponent(nextName)), original)

    let blank = FileTemplate(filename: "empty.txt")
    let blankContents = try store.contents(for: blank)
    checkEqual(blankContents, Data())
    try writeNewFile(blankContents, to: root.appendingPathComponent(blank.filename))
    checkEqual(try Data(contentsOf: root.appendingPathComponent(blank.filename)), Data())

    // Removing a managed template never removes the original source or a created document.
    try store.removeDocument(for: document)
    checkEqual(try Data(contentsOf: source), changed)
    checkEqual(try Data(contentsOf: destination), original)
    do {
        _ = try store.contents(for: document)
        check(false, "missing template unexpectedly read as an empty file")
    } catch { }

    let invalid = FileTemplate(id: "../source.xlsx", filename: "unsafe.xlsx", hasDocument: true)
    do {
        try store.importDocument(from: source, for: invalid)
        check(false, "unsafe identifier accepted")
    } catch { }
    do {
        try store.importDocument(from: root, for: document)
        check(false, "directory accepted as a document")
    } catch { }
}

func testUnusedFilename() throws {
    let dir = try makeTempFolder()
    func touch(_ name: String) {
        FileManager.default.createFile(atPath: (dir as NSString).appendingPathComponent(name), contents: nil)
    }
    checkEqual(unusedFilename("notes.md", in: dir), "notes.md")
    touch("notes.md")
    checkEqual(unusedFilename("notes.md", in: dir), "notes 2.md")
    touch("notes 2.md")
    checkEqual(unusedFilename("notes.md", in: dir), "notes 3.md")
    touch("Makefile")
    checkEqual(unusedFilename("Makefile", in: dir), "Makefile 2")
    touch(".env")
    checkEqual(unusedFilename(".env", in: dir), ".env 2")
    // A broken symlink still takes the name.
    try FileManager.default.createSymbolicLink(atPath: dir + "/link.txt", withDestinationPath: dir + "/missing")
    checkEqual(unusedFilename("link.txt", in: dir), "link 2.txt")
}

// Links name a path; the helper only acts on the folder it resolves to.
func testFolderForLink() throws {
    let root = try makeTempFolder()
    let sub = root + "/sub folder"
    let app = root + "/Some.app"
    try FileManager.default.createDirectory(atPath: sub, withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: sub + "/file.txt", contents: nil)
    try FileManager.default.createDirectory(atPath: app + "/Contents", withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: app + "/Info.plist", contents: nil)
    try FileManager.default.createSymbolicLink(atPath: root + "/Alias.app", withDestinationPath: app)

    checkEqual(folder(for: sub), sub)
    checkEqual(folder(for: sub + "/"), sub)
    checkEqual(folder(for: root + "/sub folder/../sub folder"), sub)
    checkEqual(folder(for: sub + "/file.txt"), sub)
    // Packages count as files, also through a symlink, and never become the folder themselves.
    checkEqual(folder(for: app), root)
    checkEqual(folder(for: root + "/Alias.app"), root)
    checkEqual(folder(for: app + "/Info.plist"), nil)
    // Only existing absolute paths, even when a relative one exists from the current folder.
    checkEqual(folder(for: root + "/missing"), nil)
    checkEqual(folder(for: ""), nil)
    let cwd = FileManager.default.currentDirectoryPath
    FileManager.default.changeCurrentDirectoryPath(root)
    checkEqual(folder(for: "sub folder"), nil)
    FileManager.default.changeCurrentDirectoryPath(cwd)
}
