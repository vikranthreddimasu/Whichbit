import Foundation

struct Library: Sendable {
    let folder: URL
    // Preserve the original on-disk location and .folio backups across app renames.
    static let shared: Library = {
        #if DEBUG
        if Bundle.main.bundleIdentifier == "studio.folio.review" {
            return Library(folder:URL.temporaryDirectory.appending(path:"WhichbitReview-\(ProcessInfo.processInfo.processIdentifier)"))
        }
        #endif
        return Library(folder:URL.applicationSupportDirectory.appending(path:"Folio/Notebooks"))
    }()
    func url(_ id: UUID) -> URL { folder.appending(path:id.uuidString + ".folio") }
    func open() throws -> ([Notebook], [String]) {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var books = [Notebook]()
        var skipped = [String]()
        for file in try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) where file.pathExtension == "folio" {
            do {
                let book = try Notebook.decode(Data(contentsOf:file))
                guard file.lastPathComponent == url(book.id).lastPathComponent else { throw Problem("Unexpected filename") }
                books.append(book)
            } catch { skipped.append(file.lastPathComponent) }
        }
        return (books.sorted { $0.modified > $1.modified }, skipped)
    }
    func save(_ book: Notebook) throws {
        try JSONEncoder().encode(book).write(to:url(book.id),options:.atomic)
        try? cacheSummary(book)
    }
}
