import Foundation
import Synchronization

/// Sidebar data is deliberately a different type from a writable notebook.
struct NotebookSummary: Codable, Identifiable, Sendable {
    struct Chat: Codable, Identifiable, Sendable {
        let id: UUID
        let title: String
        let pinned: Bool?
        let firstTurn: UUID?
        let blank: Bool

        init(_ log: ConversationLog) {
            id = log.id
            title = log.title
            pinned = log.pinned
            firstTurn = log.name == nil ? log.turns.first?.id : nil
            blank = log.isBlank
        }
    }
    struct Title: Codable, Sendable {
        let id: UUID
        let title, icon: String
    }
    let id, chatID: UUID
    let title: String
    let modified: Date
    let pinned: Bool?
    let chats: [Chat]
    let sources, outputs: [Title]

    init(_ book: Notebook) {
        id = book.id
        chatID = book.chatID
        title = book.title
        modified = book.modified
        pinned = book.pinned
        chats = book.chats.map(Chat.init)
        sources = book.sources.map { Title(id:$0.id,title:$0.title,icon:$0.symbol) }
        outputs = book.outputs.map { Title(id:$0.id,title:$0.title,icon:$0.format.symbol) }
    }
}

extension Library {
    private struct Stamp: Codable, Equatable {
        let size, number: UInt64
        let modified: Date
        init(_ url: URL) throws {
            let attrs = try FileManager.default.attributesOfItem(atPath:url.path)
            size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
            number = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
            modified = attrs[.modificationDate] as? Date ?? .distantPast
        }
    }
    private struct Record: Codable {
        let stamp: Stamp
        let summary: NotebookSummary
    }

    func catalogURL(_ id: UUID) -> URL {
        folder.appending(path:".catalog-v1").appending(path:id.uuidString + ".json")
    }

    func pruneCatalog(keeping ids: Set<UUID>) {
        let folder = folder.appending(path:".catalog-v1")
        let files = (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? []
        for file in files where file.pathExtension == "json" {
            guard let id = UUID(uuidString:file.deletingPathExtension().lastPathComponent),
                  !ids.contains(id), !FileManager.default.fileExists(atPath:url(id).path) else { continue }
            try? FileManager.default.removeItem(at:file)
        }
    }

    func load(_ id: UUID) throws -> Notebook {
        let book = try Notebook.decode(Data(contentsOf:url(id)))
        guard book.id == id else { throw Problem("Unexpected notebook identifier.") }
        return book
    }

    func cacheSummary(_ book: Notebook) throws {
        let path = catalogURL(book.id)
        try FileManager.default.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true)
        let record = try Record(stamp:Stamp(url(book.id)),summary:NotebookSummary(book))
        try JSONEncoder().encode(record).write(to:path,options:.atomic)
    }

    func summary(_ id: UUID) throws -> NotebookSummary {
        let stamp = try Stamp(url(id))
        if let data = try? Data(contentsOf:catalogURL(id)),
           let record = try? JSONDecoder().decode(Record.self,from:data),
           record.summary.id == id, record.stamp == stamp { return record.summary }
        let book = try load(id)
        if try Stamp(url(id)) == stamp { try? cacheSummary(book) }
        return NotebookSummary(book)
    }

    func inventory(previous: String?) throws -> (Notebook?, [UUID], [String]) {
        let manager = FileManager.default
        try manager.createDirectory(at:folder,withIntermediateDirectories:true)
        let files = try manager.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.contentModificationDateKey])
        var skipped = [String]()
        var dates = [UUID:Date]()
        for file in files where file.pathExtension == "folio" {
            guard let id = UUID(uuidString:file.deletingPathExtension().lastPathComponent),
                  url(id).lastPathComponent == file.lastPathComponent else { skipped.append(file.lastPathComponent); continue }
            dates[id] = (try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        var ids = dates.keys.sorted { dates[$0]! > dates[$1]! }
        if let i = ids.firstIndex(where:{ $0.uuidString == previous }) { ids.insert(ids.remove(at:i),at:0) }
        while let id = ids.first {
            ids.removeFirst()
            do { return (try load(id),ids,skipped) }
            catch { skipped.append(url(id).lastPathComponent) }
        }
        return (nil,[],skipped)
    }
}

/// Only the writer queue touches files during saves. Pending snapshots remain
/// readable until the matching revision is committed, including after failure.
final class NotebookStore: Sendable {
    let library: Library
    private let writer = DispatchQueue(label:"Whichbit.store",qos:.utility)
    private struct Pending {
        let revision: UUID
        let book: Notebook
    }
    private struct State {
        var pending = [UUID:Pending]()
        var failures = [UUID:String]()
        var writes = 0
    }
    private let state = Mutex(State())
    init(_ library: Library) { self.library = library }
    var failures: [UUID:String] { state.withLock { $0.failures } }
    var writes: Int { state.withLock { $0.writes } }
    func load(_ id: UUID) throws -> Notebook {
        if let book = state.withLock({ $0.pending[id]?.book }) { return book }
        return try library.load(id)
    }

    func enqueue(_ book: Notebook, debounce: Bool = false, notify: @escaping @MainActor @Sendable () -> Void = {}) {
        let revision = UUID()
        let id = book.id
        state.withLock { $0.pending[id] = Pending(revision:revision,book:book) }
        writer.asyncAfter(deadline:.now() + (debounce ? 0.2 : 0)) { [self] in
            guard state.withLock({ $0.pending[id]?.revision == revision }) else { return }
            write(id)
            Task { @MainActor in notify() }
        }
    }

    private func write(_ id: UUID) {
        guard let item = state.withLock({ $0.pending[id] }) else { return }
        do {
            let interval = Performance.begin("Persist notebook")
            defer { Performance.end("Persist notebook",interval) }
            try library.save(item.book)
            state.withLock {
                $0.writes += 1
                if $0.pending[id]?.revision == item.revision {
                    $0.pending[id] = nil
                    $0.failures[id] = nil
                }
            }
        } catch {
            state.withLock {
                if $0.pending[id]?.revision == item.revision {
                    $0.failures[id] = item.book.title + " — " + error.localizedDescription
                }
            }
        }
    }

    /// Drain one notebook after a burst without blocking the UI or other callers.
    func drain(_ id: UUID) async -> Bool {
        await withCheckedContinuation { continuation in
            writer.async { [self] in
                write(id)
                continuation.resume(returning:failures[id] == nil)
            }
        }
    }

    func flush() {
        writer.sync {
            for id in state.withLock({ Array($0.pending.keys) }) { write(id) }
        }
    }

    /// Called only after the user explicitly abandons a failed quit-time save.
    /// Delayed debounce callbacks must not try that revision again.
    func discardPendingOnExit() {
        writer.sync { state.withLock { $0.pending.removeAll() } }
    }

    func restore(_ url: URL) throws -> Notebook {
        var copy = try Notebook.decode(Data(contentsOf:url))
        copy.id = UUID()
        return copy
    }

    func backup(_ book: Notebook) throws -> Data {
        var copy = book
        copy.chatDraft = nil
        if var history = copy.history {
            for index in history.indices { history[index].draft = nil }
            copy.history = history
        }
        return try JSONEncoder().encode(copy)
    }

    func trash(_ id: UUID) throws {
        try writer.sync {
            write(id)
            if let failure = failures[id] { throw Problem(failure) }
            try FileManager.default.trashItem(at:library.url(id),resultingItemURL:nil)
            try? FileManager.default.removeItem(at:library.catalogURL(id))
        }
    }
}
