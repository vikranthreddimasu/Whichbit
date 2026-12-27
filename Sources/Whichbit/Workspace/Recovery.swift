import Foundation
import Observation

/// Stored beside the library, never inside an exported notebook.
struct InterruptedRequest: Codable, Identifiable {
    let id: UUID
    let row: ChatRowID
    let prompt: String
    let format: Format?
    let sources: Set<UUID>
    let limit: Int
    let model: String
    let singleSource: Bool
    var partial = ""
    var reason = "Interrupted"
}

struct StudyProgress: Codable, Equatable {
    var index = 0
    var answers = [Int:String]()
    var flipped = false
    var speech = 0
    var rate = 0.47

    func restored(for output: Output) -> Self {
        var value = self
        if !output.items.indices.contains(index) { value.index = 0; value.flipped = false }
        value.answers = answers.filter { output.items.indices.contains($0.key) }
        if !(0..<output.items.count * 2).contains(speech) { value.speech = 0 }
        value.rate = min(0.58,max(0.36,rate))
        return value
    }
}

struct RecoveryState: Codable {
    var study: [UUID:[UUID:StudyProgress]]? = [:]
    var unfinished: [UUID:[URL]]? = [:]
    var requests = [InterruptedRequest]()
    var composers = [ChatRowID:String]()
    var editors = [String:String]()
    var titles = [String:String]()
    var pastes = [UUID:Desk.NotebookDraft]()
}

/// A small, serial, atomic journal. Typing never serializes the whole notebook.
@MainActor @Observable final class RecoveryJournal {
    private let file: URL
    private let writer = DispatchQueue(label:"Whichbit.recovery",qos:.utility)
    private var scheduled: Task<Void,Never>?
    private var revision = 0
    private var dirty = false
    private var unreadable = false
    var issue: String?
    var state = RecoveryState() {
        didSet {
            revision += 1
            dirty = true
            scheduled?.cancel()
            scheduled = Task { [weak self] in
                do { try await Task.sleep(for:.milliseconds(300)) } catch { return }
                self?.checkpoint()
            }
        }
    }

    init(folder: URL) {
        file = folder.appending(path:".recovery-v1.json")
        if FileManager.default.fileExists(atPath:file.path) {
            do { state = try JSONDecoder().decode(RecoveryState.self,from:Data(contentsOf:file)) }
            catch {
                unreadable = true
                issue = "Local drafts couldn’t be read. Retry will preserve a copy and save current drafts."
            }
        }
    }

    private nonisolated static func write(_ value: RecoveryState, to file: URL) -> String? {
        do {
            try JSONEncoder().encode(value).write(to:file,options:.atomic)
            return nil
        } catch { return "Local drafts couldn’t be saved. " + error.localizedDescription }
    }

    func repair() {
        guard unreadable else { flush(); return }
        do {
            let backup = file.deletingLastPathComponent().appending(path:".recovery-damaged-" + UUID().uuidString)
            try FileManager.default.copyItem(at:file,to:backup)
            unreadable = false
            dirty = true
            flush()
        } catch { issue = "Couldn’t back up unreadable drafts. " + error.localizedDescription }
    }

    func checkpoint() {
        guard dirty, !unreadable else { return }
        scheduled?.cancel()
        let version = revision
        writer.async { [state,file,weak self] in
            let failure = Self.write(state,to:file)
            Task { @MainActor [weak self] in
                guard let self, self.revision == version else { return }
                self.issue = failure
                self.dirty = failure != nil
            }
        }
    }

    func flush() {
        guard dirty, !unreadable else { return }
        scheduled?.cancel()
        revision += 1
        issue = writer.sync { Self.write(state,to:file) }
        dirty = issue != nil
    }

    func forget(_ row: ChatRowID) {
        state.composers[row] = nil
        state.requests.removeAll { $0.row == row }
    }

    func forgetNotebook(_ id: UUID) {
        state.composers = state.composers.filter { $0.key.notebook != id }
        state.requests.removeAll { $0.row.notebook == id }
        state.pastes[id] = nil
        state.study?[id] = nil
        state.unfinished?[id] = nil
        state.editors = state.editors.filter { !$0.key.hasPrefix(id.uuidString) }
        state.titles = state.titles.filter { !$0.key.hasPrefix(id.uuidString) }
        checkpoint()
    }
}

extension Desk {
    var interrupted: [InterruptedRequest] {
        journal.state.requests.filter { item in
            item.row == currentRow && item.id != requestID &&
                !book.turns.contains { $0.id == item.id } && !book.outputs.contains { $0.id == item.id }
        }
    }

    func discard(_ item: InterruptedRequest) {
        journal.state.requests.removeAll { $0.id == item.id }
        if question == item.prompt && item.format == nil && journal.state.composers[currentRow] == nil {
            composerText = ""
            save()
        }
        journal.checkpoint()
    }

    func retryRequest(_ item: InterruptedRequest) {
        guard !busy, item.row == currentRow else { return }
        guard item.sources.isSubset(of:Set(book.sources.map(\.id))) else {
            error = "A source used by this request was removed. Review Sources before asking again."
            return
        }
        guard engine.ready, engine.model == item.model else {
            error = "Choose " + item.model + " in Local models to retry this request."
            return
        }
        generate(item.format,focus:item.prompt,limit:item.limit,only:item.singleSource ? item.sources.first : nil,
                 selection:item.sources,replacing:item.id)
    }

    func reveal(_ row: ChatRowID, output: UUID? = nil) {
        if row.notebook != book.id {
            guard let target = others.first(where:{ $0.id == row.notebook }) else { return }
            openNotebook(target) { [weak self] in self?.reveal(row,output:output) }
            return
        }
        openChat(row.chat,in:row.notebook)
        if let output { show(.output(output)) }
        else if row == destination, let activeFormat { show(.generate(activeFormat)) }
        else { dismissDrawer() }
    }
}
