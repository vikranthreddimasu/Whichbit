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
        guard !busy, page == .notebook, fly == nil, !renamingTitle else { return nil }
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

struct ConversationLog: Codable, Identifiable {
    var id = UUID()
    var turns: [Turn]
    var name: String?
    var pinned: Bool?
    var date: Date?
    var draft: String?
    var title: String { name ?? turns.first?.question ?? draft?.trimmed.limited(80) ?? "New chat" }
    var isBlank: Bool { turns.isEmpty && name == nil && draft == nil && pinned != true }
}
extension Engine {
    var displayName: String {
        ModelChoice.title(for:model).replacingOccurrences(of:":",with:" ").limited(22)
    }
}
extension Desk {
    func toggle(_ source: Source) {
        if let i = book.sources.firstIndex(where:{ $0.id == source.id }) { book.sources[i].selected.toggle(); save() }
    }
    func select(_ id: UUID?) {
        var sources = book.sources
        for i in sources.indices { sources[i].selected = id == nil || sources[i].id == id }
        book.sources = sources
        save()
    }
    func selectMatches(_ matches: Set<UUID>, included: Bool) {
        var sources = book.sources
        for i in sources.indices where matches.contains(sources[i].id) { sources[i].selected = included }
        book.sources = sources
        save()
    }
    func startChat() {
        guard !busy else { return }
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
        question = chat.draft ?? ""
        save()
    }
    private func storeCurrent() {
        var current = book.currentChat
        current.draft = question.isEmpty ? nil : question
        if !current.isBlank { book.history = [current] + (book.history ?? []) }
    }
    func archiveChat() {
        guard !busy, !book.turns.isEmpty || book.chatName != nil || book.chatPinned == true || !question.trimmed.isEmpty else { return }
        storeCurrent()
        activate(ConversationLog(turns:[],date:Date()))
    }
    func resume(_ thread: ConversationLog) {
        guard !busy, let i = book.history?.firstIndex(where:{ $0.id == thread.id }),
              let next = book.history?.remove(at:i) else { return }
        storeCurrent()
        activate(next)
    }
    func moveChat(_ delta: Int) {
        guard !busy else { return }
        let chats = book.chats
        guard chats.count > 1, let current = chats.firstIndex(where:{ $0.id == book.chatID }) else { return }
        let next = (current + delta % chats.count + chats.count) % chats.count
        openChat(chats[next].id,in:book.id)
        focusRequest += 1
    }
    func openChat(_ id: UUID, in notebook: UUID) {
        guard !busy else { return }
        if book.id != notebook, let target = others.first(where:{ $0.id == notebook }) { switchTo(target) }
        guard book.id == notebook else { return }
        if book.chatID == id { resetConversationView() }
        else if let next = book.history?.first(where:{ $0.id == id }) { resume(next) }
    }
    func chat(at row: ChatRowID) -> ConversationLog? {
        let target = book.id == row.notebook ? book : others.first { $0.id == row.notebook }
        guard let target else { return nil }
        return target.chatID == row.chat ? target.currentChat : target.history?.first { $0.id == row.chat }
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

struct LibraryHit: Identifiable, Sendable {
    enum Target: Hashable, Sendable {
        case notebook, chat(UUID,UUID?), source(UUID,String), output(UUID)
    }
    struct ID: Hashable { let book: UUID; let target: Target }
    let id: ID
    let title: String
    let icon: String
    let kind: String

    static func search(_ query: String, in books: [Notebook]) -> [Self] {
        let value = query.trimmed
        func matches(_ text: String) -> Bool { text.localizedCaseInsensitiveContains(value) }
        var titles = [Self]()
        var details = [Self]()
        for book in books {
            if Task.isCancelled { return [] }
            func hit(_ target: Target, _ title: String, _ icon: String, _ label: String? = nil) -> Self {
                Self(id:ID(book:book.id,target:target),title:title.limited(120),icon:icon,kind:label ?? book.title.limited(21))
            }
            if value.isEmpty || matches(book.title) { titles.append(hit(.notebook,book.title,"folder","Notebook")) }
            for chat in book.chats where !chat.isBlank {
                if value.isEmpty || matches(chat.title) || (chat.draft.map(matches) ?? false) {
                    let turn = !value.isEmpty && chat.name == nil && matches(chat.title) ? chat.turns.first?.id : nil
                    titles.append(hit(.chat(chat.id,turn),chat.title,"bubble.left"))
                }
                if !value.isEmpty {
                    for turn in chat.turns where matches(turn.question) || matches(turn.answer) {
                        if Task.isCancelled { return [] }
                        if chat.name == nil && turn.id == chat.turns.first?.id && matches(chat.title) { continue }
                        details.append(hit(.chat(chat.id,turn.id),turn.question,"bubble.left"))
                    }
                }
                if Task.isCancelled { return [] }
            }
            if value.isEmpty { continue }
            for source in book.sources {
                if Task.isCancelled { return [] }
                if matches(source.title) { titles.append(hit(.source(source.id,""),source.title,source.symbol)) }
                else if source.pages.contains(where:{ !Task.isCancelled && matches($0.text) }) {
                    details.append(hit(.source(source.id,value),source.title,source.symbol))
                }
            }
            for output in book.outputs {
                if Task.isCancelled { return [] }
                let result = hit(.output(output.id),output.title,output.format.symbol)
                if matches(output.title) { titles.append(result) }
                else if matches(output.content) { details.append(result) }
            }
        }
        return titles + details
    }
}

struct QuickFind: View {
    let desk: Desk
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focus: Bool
    @State private var matches = [LibraryHit]()
    @State private var searching = true

    private func available(_ hit: LibraryHit) -> Bool {
        if !desk.busy { return true }
        if case .chat = hit.id.target { return false }
        return hit.id.book == desk.book.id
    }

    private func step(_ delta: Int) {
        guard !searching else { return }
        var next = index + delta
        while matches.indices.contains(next) {
            if available(matches[next]) { index = next; return }
            next += delta
        }
    }

    private func update() async {
        searching = true
        let text = query
        if !text.isEmpty { try? await Task.sleep(for:.milliseconds(100)) }
        guard !Task.isCancelled else { return }
        var active = desk.book
        active.chatDraft = desk.question.isEmpty ? nil : desk.question
        let books = [active] + desk.others
        let worker = Task.detached(priority:.userInitiated) { LibraryHit.search(text,in:books) }
        let results = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, text == query else { return }
        matches = results
        index = results.firstIndex(where:available) ?? 0
        searching = false
    }

    func open(_ hit: LibraryHit) {
        guard !searching && available(hit) else { return }
        if hit.id.book != desk.book.id {
            guard !desk.busy, let target = desk.others.first(where:{ $0.id == hit.id.book }) else { return }
            desk.switchTo(target)
        }
        desk.fly = nil
        desk.large = false
        switch hit.id.target {
        case .notebook: desk.dismissDrawer()
        case .chat(let id,let turn):
            desk.dismissDrawer()
            desk.openChat(id,in:hit.id.book)
            desk.jump = turn
        case .source(let id,let highlight): desk.show(.source(id),query:highlight)
        case .output(let id): desk.show(.output(id))
        }
    }
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Image(systemName:"magnifyingglass").foregroundStyle(Color.muted)
                TextField("Search all notebooks",text:$query,prompt:Text("")).textFieldStyle(.plain).font(.system(size:16)).focused($focus)
                    .fieldHint("Search all notebooks",empty:query.isEmpty).font(.system(size:16))
                    .onSubmit { if matches.indices.contains(index) { open(matches[index]) } }
                    .onKeyPress(.downArrow) { step(1); return .handled }
                    .onKeyPress(.upArrow) { step(-1); return .handled }
                Button("Esc") { desk.fly = nil }.buttonStyle(HoverStyle(corner:5)).muted().padding(.horizontal,6).padding(.vertical,3).box(.wash,radius:5).accessibilityLabel("Dismiss search")
            }.padding(17)
            Rule()
            if searching && matches.isEmpty { ProgressView().controlSize(.small).frame(height:80) } else if matches.isEmpty {
                EmptyLabel(icon:"magnifyingglass",title:query.isEmpty ? "Nothing to search yet":"No results",detail:query.isEmpty ? "Add a source or write a note to get started.":"Try another word or phrase.")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing:2) {
                            ForEach(Array(matches.enumerated()),id:\.element.id) { i,result in
                                SideRow(symbol:result.icon,name:result.title,key:result.kind,selected:i == index && available(result),action:{ open(result) })
                                    .disabled(searching || !available(result)).id(result.id)
                            }
                        }.padding(8)
                    }.frame(height:min(340,CGFloat(matches.count)*35+16))
                        .onChange(of:index) { _,i in if matches.indices.contains(i) { proxy.scrollTo(matches[i].id) } }
                }
            }
            Rule()
            HStack {
                Text(desk.busy ? "Finish the current task to switch chats" : "All notebooks").lineLimit(1)
                Spacer()
                Text("↑ ↓  Navigate     ↵  Open")
            }.muted().padding(.horizontal,16).frame(height:38)
        }.frame(width:568).task { await Task.yield(); focus = true }.task(id:query) { await update() }
    }
}
