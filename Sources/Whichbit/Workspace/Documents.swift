import AppKit
import UniformTypeIdentifiers

extension Desk {
    func add(_ source: Source, persist: Bool = true) throws {
        let fingerprint = source.pages.hashValue
        fingerprints[source.revision] = fingerprint
        guard !book.sources.contains(where: { existing in
            if fingerprints[existing.revision] == nil { fingerprints[existing.revision] = existing.pages.hashValue }
            return fingerprints[existing.revision] == fingerprint && existing.pages == source.pages
        }) else { throw Problem("This text is already in the notebook.") }
        book.sources.append(source)
        book.example = false
        if persist { save() }
    }
    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Importer.extensions.compactMap { UTType(filenameExtension:$0) }
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { files(panel.urls) }
    }
    func restore() {
        guard !navigationBlocked else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension:"folio") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let copy = try store.restore(url)
            switchTo(copy,new:true)
        } catch { self.error = error.localizedDescription }
    }

    func backup(failed: Bool = false) {
        flush()
        let value: Notebook
        if failed, let id = store.failures.keys.first, let pending = try? store.load(id) { value = pending }
        else { value = book }
        export(value.title,ext:"folio") { try store.backup(value) }
    }
    func export(_ name: String, ext: String, data: () throws -> Data) {
        flush()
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
