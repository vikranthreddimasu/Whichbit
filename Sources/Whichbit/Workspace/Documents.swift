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
        restoreCopy(url)
    }

    func restoreCopy(_ url: URL) {
        let original = currentRow
        restoring?.cancel()
        restoring = Task {
            do {
                let copy = try await Task.detached(priority:.userInitiated) { [store] in
                    try store.restore(url)
                }.value
                guard !Task.isCancelled else { return }
                if original == currentRow && !navigationBlocked { switchTo(copy,new:true) }
                else {
                    others.insert(NotebookSummary(copy),at:0)
                    queue(copy)
                    message("Restored " + copy.title + " in Library")
                }
            } catch {
                if !Task.isCancelled { self.error = url.lastPathComponent + " — " + error.localizedDescription }
            }
        }
    }

    func backup(failed: Bool = false) {
        let value: Notebook
        if failed, let id = store.failures.keys.first, let pending = try? store.load(id) { value = pending }
        else { value = book }
        export(value.title,ext:"folio") { [store] in try store.backup(value) }
    }
    func export(_ name: String, ext: String, data: @escaping @Sendable () throws -> Data) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name.replacingOccurrences(of:"/",with:"-") + "." + ext
        panel.allowedContentTypes = [UTType(filenameExtension:ext) ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        message("Exporting " + url.lastPathComponent + "…")
        exports.async {
            do {
                try data().write(to:url,options:.atomic)
                Task { @MainActor in self.message("Exported " + url.lastPathComponent) }
            } catch {
                Task { @MainActor in self.error = url.lastPathComponent + " — " + error.localizedDescription }
            }
        }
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
