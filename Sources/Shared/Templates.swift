import Foundation

// User-defined New File templates. The extension only reads their metadata to build the
// New File submenu. Document contents are stored locally by the helper, not in preferences
// or in the findermenu:// URL.
struct FileTemplate: Equatable {
    var id = UUID().uuidString
    var filename: String
    var hasDocument = false
}

private let templatesKey = "FileTemplates"

// Keeping the metadata format compatible with older name-only templates allows an upgrade
// without migrating or rewriting any existing preferences.
func decodeFileTemplate(_ entry: Any) -> FileTemplate? {
    guard let dict = entry as? [String: Any], let id = dict["id"] as? String,
          let filename = dict["filename"] as? String, isValidFilename(filename) else { return nil }
    guard dict["hasDocument"] == nil || dict["hasDocument"] is Bool else { return nil }
    let hasDocument = dict["hasDocument"] as? Bool ?? false
    guard !hasDocument || UUID(uuidString: id) != nil else { return nil }
    return FileTemplate(id: id, filename: filename, hasDocument: hasDocument)
}

func encodeFileTemplate(_ template: FileTemplate) -> [String: Any] {
    var entry: [String: Any] = ["id": template.id, "filename": template.filename]
    if template.hasDocument { entry["hasDocument"] = true }
    return entry
}

var fileTemplates: [FileTemplate] {
    get {
        // Decode each entry on its own, so one malformed entry doesn't hide (and later overwrite) the rest.
        (settings.array(forKey: templatesKey) ?? []).compactMap(decodeFileTemplate)
    }
    set {
        settings.set(newValue.map(encodeFileTemplate), forKey: templatesKey)
    }
}

func fileTemplate(id: String) -> FileTemplate? {
    fileTemplates.first { $0.id == id }
}

// Saving a name that's already a template keeps the existing one.
func saveFileTemplate(filename: String) {
    guard isValidFilename(filename), !fileTemplates.contains(where: { $0.filename == filename }) else { return }
    fileTemplates.append(FileTemplate(filename: filename))
}

// Only the helper imports and removes documents. A managed copy makes the template independent
// of the original file, including an original on a disconnected network drive.
struct DocumentTemplateStorage {
    let directory: URL

    static var standard: DocumentTemplateStorage {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return DocumentTemplateStorage(directory: support
            .appendingPathComponent("local.findermenu", isDirectory: true)
            .appendingPathComponent("DocumentTemplates", isDirectory: true))
    }

    private func payloadURL(for template: FileTemplate) throws -> URL {
        guard template.hasDocument, let id = UUID(uuidString: template.id) else {
            throw DocumentTemplateError.invalidDocument
        }
        // A UUID, never a user-supplied path, identifies the local managed copy.
        return directory.appendingPathComponent(id.uuidString, isDirectory: false)
    }

    func importDocument(from source: URL, for template: FileTemplate) throws {
        let source = source.resolvingSymlinksInPath()
        guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw DocumentTemplateError.invalidDocument
        }
        let contents = try Data(contentsOf: source, options: .mappedIfSafe)
        let destination = try payloadURL(for: template)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeNewFile(contents, to: destination)
    }

    func contents(for template: FileTemplate) throws -> Data {
        guard template.hasDocument else { return Data() }
        let source = try payloadURL(for: template)
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw DocumentTemplateError.invalidDocument
        }
        return try Data(contentsOf: source, options: .mappedIfSafe)
    }

    func removeDocument(for template: FileTemplate) throws {
        guard template.hasDocument else { return }
        try FileManager.default.removeItem(at: payloadURL(for: template))
    }
}

enum DocumentTemplateError: LocalizedError {
    case invalidDocument, invalidFilename, duplicateFilename

    var errorDescription: String? {
        switch self {
        case .invalidDocument: return NSLocalizedString("Choose an existing, regular document file.", comment: "")
        case .invalidFilename: return NSLocalizedString("Choose a valid filename with the document’s original extension.", comment: "")
        case .duplicateFilename: return NSLocalizedString("A template with this filename already exists.", comment: "")
        }
    }
}

// Preserve a document's format when the user changes its default output name. Add an omitted
// extension automatically, but don't let a Word document be presented as an Excel workbook.
func documentTemplateFilename(_ name: String, matching source: URL) -> String? {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard isValidFilename(name) else { return nil }
    let ext = source.pathExtension
    guard !ext.isEmpty else { return name }
    let nameExtension = (name as NSString).pathExtension
    if nameExtension.isEmpty { return name + "." + ext }
    return nameExtension.caseInsensitiveCompare(ext) == .orderedSame ? name : nil
}

// The same non-overwriting write is used for empty files and for actual document bytes.
func writeNewFile(_ contents: Data, to destination: URL) throws {
    try contents.write(to: destination, options: .withoutOverwriting)
}

func importFileTemplate(from source: URL, filename: String, replacingExisting: Bool) throws {
    guard let filename = documentTemplateFilename(filename, matching: source) else {
        throw DocumentTemplateError.invalidFilename
    }
    var templates = fileTemplates
    let index = templates.firstIndex { $0.filename == filename }
    guard index == nil || replacingExisting else { throw DocumentTemplateError.duplicateFilename }
    let template = FileTemplate(filename: filename, hasDocument: true)
    let storage = DocumentTemplateStorage.standard
    // Import successfully before replacing settings, so a failed copy cannot destroy an old template.
    try storage.importDocument(from: source, for: template)
    let previous = index.map { templates[$0] }
    if let index { templates[index] = template } else { templates.append(template) }
    fileTemplates = templates
    if let previous { try? storage.removeDocument(for: previous) }
}

func removeFileTemplate(id: String) {
    let previous = fileTemplate(id: id)
    fileTemplates = fileTemplates.filter { $0.id != id }
    if let previous { try? DocumentTemplateStorage.standard.removeDocument(for: previous) }
}

func removeAllFileTemplates() {
    let previous = fileTemplates
    fileTemplates = []
    for template in previous { try? DocumentTemplateStorage.standard.removeDocument(for: template) }
}

// The rules for any New File name, typed or saved as a template: no empty names, no path separators.
func isValidFilename(_ name: String) -> Bool {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return !name.isEmpty && !name.contains("/") && name != "." && name != ".."
}
