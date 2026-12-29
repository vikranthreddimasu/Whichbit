import Foundation
import CryptoKit
import Observation

struct ImportRow: Identifiable {
    let id = UUID()
    let url: URL
    var stage = "Queued"
    var preview: PageUpdate?
    var skipped = IndexSet()
    var limited = IndexSet()
    var warnings: String {
        [(skipped,"No text"),(limited,"Limited text")].compactMap { pages,title in
            guard !pages.isEmpty else { return nil }
            let list = pages.prefix(10).map(String.init).joined(separator:", ")
            return title + " on pages " + list + (pages.count > 10 ? "…" : "")
        }.joined(separator:" · ")
    }
    mutating func receive(_ page: PageUpdate) {
        if page.excerpt.isEmpty { skipped.insert(page.number) }
        else {
            if preview == nil { preview = page }
            if page.limited { limited.insert(page.number) }
        }
    }
    var ready: UUID?
    var duplicate: UUID?
    var failure: String?
    var stopped = false
    var pending: Bool { ready == nil && duplicate == nil && failure == nil && !stopped }
    var title: String { url.isFileURL ? url.lastPathComponent : url.host ?? "Web page" }
}

/// Cache identifiers only. Removing a source automatically invalidates its entry.
/// Concurrent identical scans share one extraction and retain independent row state.
actor ExtractionPool {
    struct Key: Hashable, Sendable {
        let notebook: UUID
        let suffix: String
        let digest: SHA256.Digest
    }
    struct Result: Sendable {
        var source: Source
        let key: Key?
    }
    private var pending = [Key:Task<Source,Error>]()
    private(set) var extractionCount = 0

    func read(_ url: URL, notebook: UUID, known: [Key:Source],
              pageUpdate: @escaping @Sendable (PageUpdate) -> Void = { _ in },
              progress: @escaping @Sendable (String) -> Void) async throws -> Result {
        try Task.checkCancellation()
        if !url.isFileURL {
            return Result(source:try await Importer.web(url.absoluteString,pageUpdate:pageUpdate,progress:progress),key:nil)
        }
        let suffix = url.pathExtension.lowercased()
        guard ["pdf","jpg","jpeg","png","tiff","heic"].contains(suffix) else {
            return Result(source:try await Importer.file(url),key:nil)
        }
        let data = try await Importer.bytes(url)
        let key = Key(notebook:notebook,suffix:suffix,digest:SHA256.hash(data:data))
        if let existing = known[key] { return Result(source:existing,key:key) }
        if let task = pending[key] {
            do { return Result(source:try await task.value,key:key) }
            catch where task.isCancelled && !Task.isCancelled {
                // Stopping the original row must not stop an independent duplicate.
                extractionCount += 1
                return Result(source:try await Importer.extract(url,data:data,pageUpdate:pageUpdate,progress:progress),key:key)
            }
        }
        extractionCount += 1
        let task = Task { try await Importer.extract(url,data:data,pageUpdate:pageUpdate,progress:progress) }
        pending[key] = task
        defer { pending[key] = nil }
        let source = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        return Result(source:source,key:key)
    }
}

@MainActor @Observable final class ImportSession {
    let notebook: UUID
    let title: String
    var rows: [ImportRow]
    var workers = [Int:Task<ExtractionPool.Result,Error>]()
    var task: Task<Void,Never>?
    var next = 0
    var known = [ExtractionPool.Key:Source]()
    var remaining: Int { rows.filter(\.pending).count }
    var added: Int { rows.filter { $0.ready != nil }.count }
    init(_ book: Notebook,_ urls: [URL]) {
        notebook = book.id
        title = book.title
        rows = urls.map { ImportRow(url:$0) }
    }
    func stop(_ index: Int) {
        guard rows[index].pending else { return }
        rows[index].stopped = true
        workers[index]?.cancel()
    }
    func cancel() {
        for i in rows.indices { stop(i) }
        task?.cancel()
    }
}

extension Desk {
    var importing: Bool { imports?.task != nil }
    func files(_ urls: [URL], width: Int? = nil) {
        guard !importing, !urls.isEmpty else { return }
        fly = nil
        let session = ImportSession(book,urls)
        imports = session
        let local = urls.filter(\.isFileURL)
        let newFiles = Set(local)
        let prior = journal.state.unfinished?[book.id]?.filter { !newFiles.contains($0) } ?? []
        if !local.isEmpty {
            if journal.state.unfinished == nil { journal.state.unfinished = [:] }
            journal.state.unfinished?[book.id] = prior + local
            journal.checkpoint()
        }
        let ids = Dictionary(uniqueKeysWithValues:book.sources.map { ($0.id,$0) })
        importKeys = importKeys.filter { $0.key.notebook != book.id || ids[$0.value] != nil }
        session.known = importKeys.filter { $0.key.notebook == book.id }.compactMapValues { ids[$0] }
        let capacity = max(1,width ?? (ProcessInfo.processInfo.physicalMemory <= 8 * 1024 * 1024 * 1024 ? 1 : 2))
        session.task = Task {
            let interval = Performance.begin("Import")
            defer { Performance.end("Import",interval); session.task = nil }
            await withTaskGroup(of:Void.self) { group in
                for _ in 0..<min(capacity,urls.count) {
                    group.addTask { await self.consume(session) }
                }
            }
            session.known.removeAll()
            let saved = await store.drain(session.notebook)
            savingError = store.failures.values.first
            if saved && !local.isEmpty {
                journal.state.unfinished?[session.notebook] = prior.isEmpty ? nil : prior
                journal.checkpoint()
            }
            for i in session.rows.indices { session.rows[i].preview = nil }
            if saved && session.rows.allSatisfy({ $0.ready != nil && $0.warnings.isEmpty }) {
                message(session.added == 1 ? "Source added to " + session.title : "\(session.added) sources added to " + session.title)
                if imports === session { imports = nil }
            }
        }
    }

    private func consume(_ session: ImportSession) async {
        while !Task.isCancelled, session.next < session.rows.count {
            let i = session.next
            session.next += 1
            guard session.rows[i].pending else { continue }
            let url = session.rows[i].url
            session.rows[i].stage = url.isFileURL ? "Reading" : "Downloading"
            let target = session.notebook
            let worker = Task { [pool] in
                try await pool.read(url,notebook:target,known:session.known,pageUpdate:{ update in
                    Task { @MainActor in
                        if !session.rows[i].stopped { session.rows[i].receive(update) }
                    }
                }) { stage in
                    Task { @MainActor in
                        if session.rows[i].pending { session.rows[i].stage = stage }
                    }
                }
            }
            session.workers[i] = worker
            defer { session.workers[i] = nil }
            do {
                let result = try await worker.value
                guard session.rows[i].pending else { continue }
                try await publish(result,session:session,index:i)
                if let key = result.key, session.rows[i].ready != nil { session.known[key] = result.source }
                if !url.isFileURL && !session.rows[i].stopped {
                    if book.id == session.notebook && address == url.absoluteString { address = ""; rememberPaste() }
                    if importDrafts[session.notebook]?.address == url.absoluteString {
                        importDrafts[session.notebook]?.address = ""
                        journal.state.pastes[session.notebook]?.address = ""
                    }
                }
            } catch {
                if !session.rows[i].stopped { session.rows[i].failure = error.localizedDescription }
            }
        }
    }

    /// Compare immutable pages away from the UI. Recheck revisions after each
    /// suspension so a navigation, edit, or answer cannot be overwritten.
    private func publish(_ result: ExtractionPool.Result,session: ImportSession,index: Int) async throws {
        let id = session.notebook
        let source = result.source
        while session.rows[index].pending {
            try Task.checkCancellation()
            if let inactiveEdit { await inactiveEdit.value; continue }
            let active = id == book.id
            let version = active ? book.modified : others.first(where:{ $0.id == id })?.modified
            guard let version else { throw Problem("This notebook is no longer available.") }
            let snapshot = active ? book : try await Task.detached { [store] in try store.load(id) }.value
            let duplicate = await Task.detached {
                let interval = Performance.begin("Compare pages")
                defer { Performance.end("Compare pages",interval) }
                return snapshot.sources.first { $0.id == source.id || $0.pages == source.pages }?.id
            }.value
            guard session.rows[index].pending, inactiveEdit == nil, active == (book.id == id),
                  version == (active ? book.modified : others.first(where:{ $0.id == id })?.modified) else { continue }
            if let duplicate {
                session.rows[index].duplicate = duplicate
                if let key = result.key { importKeys[key] = duplicate }
                return
            }
            let later = Set(session.rows.dropFirst(index+1).compactMap(\.ready))
            var updated = active ? book : snapshot
            let position = updated.sources.firstIndex { later.contains($0.id) } ?? updated.sources.endIndex
            updated.sources.insert(source,at:position)
            updated.example = false
            updated.modified = Date()
            if active {
                book = updated
                save(debounce:session.remaining > 1)
            } else if let i = others.firstIndex(where:{ $0.id == id }) {
                others[i] = NotebookSummary(updated)
                queue(updated,debounce:session.remaining > 1)
            }
            if let key = result.key {
                if importKeys.count >= 512 { importKeys.removeAll(keepingCapacity:true) }
                importKeys[key] = source.id
            }
            session.rows[index].ready = source.id
            Performance.event("Source ready")
        }
    }
}
