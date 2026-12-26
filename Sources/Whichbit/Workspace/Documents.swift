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
    func files(_ urls: [URL]) {
        guard !busy, !urls.isEmpty else { return }
        fly = nil
        run("Reading files…") { [unowned self] in
            var failures = [String]()
            let width = ProcessInfo.processInfo.physicalMemory <= 8 * 1024 * 1024 * 1024 ? 1 : 2
            for start in stride(from:0,to:urls.count,by:width) {
                try Task.checkCancellation()
                let end = min(start+width,urls.count)
                activity = "Reading " + String(start+1) + " of " + String(urls.count) + " · " + urls[start].lastPathComponent
                let batch = await Importer.batch(Array(urls[start..<end]))
                for (offset,result) in batch.enumerated() {
                    try Task.checkCancellation()
                    do { try add(result.get()) }
                    catch { failures.append(urls[start+offset].lastPathComponent + " — " + error.localizedDescription) }
                }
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
