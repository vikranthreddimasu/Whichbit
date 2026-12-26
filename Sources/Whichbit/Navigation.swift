import SwiftUI

// Store references, never copies of documents or editing sessions.
struct ReadingHistory {
    enum Direction { case back, forward }
    struct Place {
        let panel: Panel?
        let query: String
        let passage: Int?

        init?(_ panel: Panel?, query: String, passage: Int?) {
            switch panel {
            case .source, .output, nil: break
            default: return nil
            }
            self.panel = panel
            self.query = panel == nil ? "" : query
            self.passage = passage
        }

        func exists(in book: Notebook) -> Bool {
            switch panel {
            case .source(let id): book.sources.contains { $0.id == id }
            case .output(let id): book.outputs.contains { $0.id == id }
            default: true
            }
        }
    }

    private var previous = [Place]()
    private var next = [Place]()
    var restoring = false

    mutating func record(_ panel: Panel?, query: String, passage: Int?) {
        guard !restoring, let place = Place(panel,query:query,passage:passage) else { return }
        previous.append(place)
        if previous.count > 40 { previous.removeFirst() }
        next.removeAll()
    }

    func destination(_ direction: Direction, from current: Place, in book: Notebook) -> Place? {
        let stack = direction == .back ? previous : next
        return stack.last { $0.panel?.id != current.panel?.id && $0.exists(in:book) }
    }

    mutating func move(_ direction: Direction, from current: Place, to target: Place) {
        if direction == .back {
            while let entry = previous.popLast(), entry.panel?.id != target.panel?.id {}
            next.append(current)
        } else {
            while let entry = next.popLast(), entry.panel?.id != target.panel?.id {}
            previous.append(current)
        }
    }
}

extension Desk {
    private var currentReading: ReadingHistory.Place? {
        guard page == .notebook, fly == nil, !renamingTitle else { return nil }
        return ReadingHistory.Place(panel,query:readerQuery,passage:outputPassage)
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
        if let item = target.panel {
            show(item,query:target.query)
            if let passage = target.passage { focusPassage(passage) }
        } else {
            closePanel()
        }
    }
}

struct ConversationLog: Codable, Identifiable {
    var id = UUID()
    var turns: [Turn]
    var title: String { turns.first?.question ?? "Conversation" }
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
        for i in book.sources.indices { book.sources[i].selected = id == nil || book.sources[i].id == id }
        save()
    }
    func startChat() {
        guard !busy else { return }
        page = .notebook
        fly = nil
        large = false
        archiveChat()
        focusRequest += 1
    }

    var suggestions: [String] {
        if book.example && book.selected.count == book.sources.count {
            return ["Summarize the Elk Ridge field notes", "How do redwoods get water from fog?", "Find limitations in the forest survey"]
        }
        return ["Summarize the main ideas", "Show how the sources connect", "Identify gaps in the evidence"]
    }

    func archiveChat() {
        guard !busy, !book.turns.isEmpty else { return }
        book.history = [ConversationLog(turns:book.turns)] + (book.history ?? [])
        book.turns = []
        question = ""
        save()
    }
    func resume(_ thread: ConversationLog) {
        guard !busy else { return }
        archiveChat()
        book.history?.removeAll { $0.id == thread.id }
        book.turns = thread.turns
        save()
    }
}

struct QuickFind: View {
    let desk: Desk
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focus: Bool
    struct Match: Identifiable {
        let id: UUID
        let title: String
        let icon: String
        let kind: String
        let open: () -> Void
    }
    @State private var matches = [Match]()
    func update() {
        var list = [Match]()
        let desk = self.desk
        let value = query.trimmed
        func match(_ text: String) -> Bool { value.isEmpty || text.localizedCaseInsensitiveContains(value) }
        for source in desk.book.sources where match(source.title) || match(source.text) {
            let highlight = match(source.title) ? "" : value
            list.append(Match(id:source.id,title:source.title,icon:source.symbol,kind:"Source") {
                desk.show(.source(source.id),query:highlight)
            })
        }
        for output in desk.book.outputs where match(output.title) || match(output.content) {
            list.append(Match(id:output.id,title:output.title,icon:output.format.symbol,kind:output.format.rawValue) { desk.show(.output(output.id)) })
        }
        for turn in desk.book.turns where match(turn.question) || match(turn.answer) {
            list.append(Match(id:turn.id,title:turn.question,icon:"bubble.left",kind:"Chat") { desk.fly = nil; desk.large = false; desk.jump = turn.id })
        }
        for thread in desk.book.history ?? [] where !desk.busy && thread.turns.contains(where:{ match($0.question) || match($0.answer) }) {
            list.append(Match(id:thread.id,title:thread.title,icon:"bubble.left",kind:"Past chat") { desk.fly = nil; desk.large = false; desk.resume(thread) })
        }
        matches = list
        index = 0
    }
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Image(systemName:"magnifyingglass").foregroundStyle(Color.muted)
                TextField("Search sources, notes, and chats",text:$query,prompt:Text("")).textFieldStyle(.plain).font(.system(size:16)).focused($focus)
                    .fieldHint("Search sources, notes, and chats",empty:query.isEmpty).font(.system(size:16))
                    .onSubmit { if matches.indices.contains(index) { matches[index].open() } }
                    .onKeyPress(.downArrow) { index = min(index+1,max(0,matches.count-1)); return .handled }
                    .onKeyPress(.upArrow) { index = max(0,index-1); return .handled }
                Button("Esc") { desk.fly = nil }.buttonStyle(.plain).muted().padding(.horizontal,6).padding(.vertical,3).box(.wash,radius:5)
            }.padding(17)
            Rule()
            if matches.isEmpty {
                EmptyLabel(icon:"magnifyingglass",title:query.isEmpty ? "Nothing to search yet":"No results",detail:query.isEmpty ? "Add a source or write a note to get started.":"Try another word from this notebook.")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing:2) {
                            ForEach(Array(matches.enumerated()),id:\.element.id) { i,result in
                                SideRow(symbol:result.icon,name:result.title,key:result.kind,selected:i == index,action:result.open).id(result.id)
                            }
                        }.padding(8)
                    }.frame(height:min(340,CGFloat(matches.count)*35+16))
                        .onChange(of:index) { _,i in if matches.indices.contains(i) { proxy.scrollTo(matches[i].id) } }
                }
            }
            Rule()
            HStack {
                Text(desk.book.title).lineLimit(1)
                Spacer()
                Text("↑ ↓  Navigate     ↵  Open")
            }.muted().padding(.horizontal,16).frame(height:38)
        }.frame(width:568).task { await Task.yield(); focus = true }.onChange(of:query,initial:true) { _,_ in update() }
    }
}
