import AppKit
import UniformTypeIdentifiers

extension Desk {
    func add(_ source: Source, persist: Bool = true) throws {
        guard !book.sources.contains(where: { $0.pages == source.pages }) else { throw Problem("This text is already in the notebook.") }
        book.sources.append(source)
        book.example = false
        if persist { save() }
    }
    func files(_ urls: [URL]) {
        guard !busy, !urls.isEmpty else { return }
        fly = nil
        run("Reading files…") { [unowned self] in
            let initialCount = book.sources.count
            defer { if book.sources.count != initialCount { save() } }
            var failures = [String]()
            for (i,url) in urls.enumerated() {
                try Task.checkCancellation()
                activity = "Reading \(i+1) of \(urls.count) · \(url.lastPathComponent)"
                do {
                    let source = try await Importer.file(url)
                    try Task.checkCancellation()
                    try add(source,persist:false)
                } catch { failures.append(url.lastPathComponent + " — " + error.localizedDescription) }
            }
            try Task.checkCancellation()
            if !failures.isEmpty { self.error = failures.joined(separator:"\n") }
            else { message(urls.count == 1 ? "Source added" : "\(urls.count) sources added") }
        }
    }
    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Importer.extensions.compactMap { UTType(filenameExtension:$0) }
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { files(panel.urls) }
    }

    func restore() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension:"folio") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            var copy = try Notebook.decode(Data(contentsOf:url))
            copy.id = UUID()
            switchTo(copy,new:true)
        } catch { self.error = error.localizedDescription }
    }

    func backup() { flush(); export(book.title,ext:"folio") { try JSONEncoder().encode(book) } }

    func export(_ name: String, ext: String, data: () throws -> Data) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name.replacingOccurrences(of:"/",with:"-") + "." + ext
        panel.allowedContentTypes = [UTType(filenameExtension:ext) ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try data().write(to:url,options:.atomic); message("Exported " + url.lastPathComponent) }
        catch { self.error = error.localizedDescription }
    }
    @discardableResult func copy(_ text: String, inline: Bool = false) -> Bool {
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(text, forType:.string) else {
            message("Couldn’t copy to the clipboard")
            return false
        }
        if !inline { message("Copied to clipboard") }
        return true
    }
}
