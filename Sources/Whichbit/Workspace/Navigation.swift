import SwiftUI

// Store references, never copies of documents or editing sessions.
struct ReadingHistory {
    enum Direction { case back, forward }
    struct Place {
        let chat: UUID
        let panel: Panel?
        let query: String
        let passage: Int?

        init?(_ panel: Panel?, chat: UUID, query: String, passage: Int?) {
            switch panel {
            case .source, .output, nil: break
            default: return nil
            }
            self.chat = chat
            self.panel = panel
            self.query = panel == nil ? "" : query
            self.passage = passage
        }

        func matches(_ other: Place) -> Bool {
            chat == other.chat && panel?.id == other.panel?.id
        }

        func exists(in book: Notebook) -> Bool {
            guard chat == book.chatID || book.history?.contains(where:{ $0.id == chat }) == true else { return false }
            return switch panel {
            case .source(let id): book.sources.contains { $0.id == id }
            case .output(let id): book.outputs.contains { $0.id == id }
            default: true
            }
        }
    }

    private var previous = [Place]()
    private var next = [Place]()
    var restoring = false

    mutating func record(_ panel: Panel?, chat: UUID, query: String, passage: Int?) {
        guard !restoring, let place = Place(panel,chat:chat,query:query,passage:passage) else { return }
        previous.append(place)
        if previous.count > 40 { previous.removeFirst() }
        next.removeAll()
    }

    func destination(_ direction: Direction, from current: Place, in book: Notebook) -> Place? {
        let stack = direction == .back ? previous : next
        return stack.last { !$0.matches(current) && $0.exists(in:book) }
    }

    mutating func move(_ direction: Direction, from current: Place, to target: Place) {
        if direction == .back {
            while let entry = previous.popLast(), !entry.matches(target) {}
            next.append(current)
        } else {
            while let entry = next.popLast(), !entry.matches(target) {}
            previous.append(current)
        }
    }
}

extension Desk {
    private var currentReading: ReadingHistory.Place? {
        guard !navigationBlocked, page == .notebook, fly == nil, !renamingTitle else { return nil }
        return ReadingHistory.Place(panel,chat:book.chatID,query:readerQuery,passage:outputPassage)
    }

    func canNavigate(_ direction: ReadingHistory.Direction) -> Bool {
        guard let currentReading else { return false }
        return readingHistory.destination(direction,from:currentReading,in:book) != nil
    }

    func navigate(_ direction: ReadingHistory.Direction) {
        guard let currentReading,
              let target = readingHistory.destination(direction,from:currentReading,in:book) else { return }
        readingHistory.move(direction,from:currentReading,to:target)
        readingHistory.restoring = true
        defer { readingHistory.restoring = false }
        if target.chat != book.chatID { openChat(target.chat,in:book.id) }
        if let item = target.panel {
            show(item,query:target.query)
            if let passage = target.passage { focusPassage(passage) }
        } else {
            dismissDrawer()
        }
    }
}

extension Desk {
    func toggle(_ source: Source) {
        if let i = book.sources.firstIndex(where:{ $0.id == source.id }) { book.sources[i].selected.toggle(); save(debounce:true) }
    }
    func select(_ id: UUID?) {
        var sources = book.sources
        for i in sources.indices { sources[i].selected = id == nil || sources[i].id == id }
        book.sources = sources
        save(debounce:true)
    }
    func selectMatches(_ matches: Set<UUID>, included: Bool) {
        var sources = book.sources
        for i in sources.indices where matches.contains(sources[i].id) { sources[i].selected = included }
        book.sources = sources
        save(debounce:true)
    }
    func startChat() {
        guard !navigationBlocked else { return }
        page = .notebook
        fly = nil
        resetConversationView()
        archiveChat()
        focusRequest += 1
    }

    var suggestions: [String] {
        if book.example && book.selected.count == book.sources.count {
            return ["Summarize the Elk Ridge field notes", "How do redwoods get water from fog?", "Find limitations in the forest survey"]
        }
        return ["Summarize the main ideas", "Show how the sources connect", "Identify gaps in the evidence"]
    }

    private func resetConversationView() {
        fly = nil
        page = .notebook
        panel = nil
        large = false
        jump = nil
        retry = nil
        error = nil
    }
    private func activate(_ chat: ConversationLog) {
        if panel == nil { readingHistory.record(nil,chat:book.chatID,query:"",passage:nil) }
        resetConversationView()
        book.setCurrent(chat)
        question = journal.state.composers[currentRow] ?? (destination == currentRow && chat.draft == recoveryPrompt ? "" : (chat.draft ?? ""))
        save()
    }
    private func storeCurrent() {
        var current = book.currentChat
        current.draft = persistedDraft
        if !current.isBlank || destination == currentRow || !interrupted.isEmpty { book.history = [current] + (book.history ?? []) }
    }
    func archiveChat() {
        guard !navigationBlocked, destination == currentRow || !interrupted.isEmpty || !book.turns.isEmpty || book.chatName != nil || book.chatPinned == true || !question.trimmed.isEmpty else { return }
        storeCurrent()
        activate(ConversationLog(turns:[],date:Date()))
    }
    func resume(_ thread: ConversationLog) {
        guard !navigationBlocked, let i = book.history?.firstIndex(where:{ $0.id == thread.id }),
              let next = book.history?.remove(at:i) else { return }
        storeCurrent()
        activate(next)
    }
    func moveChat(_ delta: Int) {
        guard !navigationBlocked else { return }
        let chats = book.chats
        guard chats.count > 1, let current = chats.firstIndex(where:{ $0.id == book.chatID }) else { return }
        let next = (current + delta % chats.count + chats.count) % chats.count
        openChat(chats[next].id,in:book.id)
        focusRequest += 1
    }
    func openChat(_ id: UUID, in notebook: UUID) {
        guard !navigationBlocked else { return }
        if book.id != notebook, let target = others.first(where:{ $0.id == notebook }) { switchTo(target) }
        guard book.id == notebook else { return }
        if book.chatID == id { resetConversationView() }
        else if let next = book.history?.first(where:{ $0.id == id }) { resume(next) }
    }
    func chat(at row: ChatRowID) -> NotebookSummary.Chat? {
        catalog.first { $0.id == row.notebook }?.chats.first { $0.id == row.chat }
    }
    func editChat(_ id: UUID, name: String? = nil, pin: Bool? = nil) {
        editChat(ChatRowID(notebook:book.id,chat:id),name:name,pin:pin)
    }
    func editChat(_ row: ChatRowID, name: String? = nil, pin: Bool? = nil) {
        guard !busy, chat(at:row) != nil else { return }
        if row.notebook != book.id {
            updateOther(row.notebook) { $0.editChat(row.chat,name:name,pin:pin) }
            return
        }
        book.editChat(row.chat,name:name,pin:pin)
        fly = nil
        save()
    }
    func deleteChat(_ row: ChatRowID) {
        guard !busy, chat(at:row) != nil else { return }
        if row.notebook == book.id { deleteChat(row.chat); return }
        journal.forget(row)
        updateOther(row.notebook) { target in
            if target.chatID == row.chat {
                let next = target.history?.first ?? ConversationLog(turns:[])
                target.history?.removeAll { $0.id == next.id }
                target.setCurrent(next)
            } else {
                target.history?.removeAll { $0.id == row.chat }
            }
        }
    }
    func deleteChat(_ id: UUID) {
        guard !busy else { return }
        journal.forget(ChatRowID(notebook:book.id,chat:id))
        if book.chatID == id {
            let next = book.history?.first ?? ConversationLog(turns:[])
            book.history?.removeAll { $0.id == next.id }
            activate(next)
        } else {
            book.history?.removeAll { $0.id == id }
            save()
        }
    }

}

private extension Notebook {
    mutating func setCurrent(_ chat: ConversationLog) {
        activeChatID = chat.id
        turns = chat.turns
        chatName = chat.name
        chatDate = chat.date
        chatPinned = chat.pinned
        chatDraft = chat.draft
    }

    mutating func editChat(_ id: UUID,name: String?,pin: Bool?) {
        if chatID == id {
            if let name { chatName = name }
            if let pin { chatPinned = pin }
        } else if let i = history?.firstIndex(where:{ $0.id == id }) {
            if let name { history?[i].name = name }
            if let pin { history?[i].pinned = pin }
        }
    }
}
