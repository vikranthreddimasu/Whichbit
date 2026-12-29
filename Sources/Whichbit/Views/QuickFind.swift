import SwiftUI

struct QuickFind: View {
    private struct SearchKey: Equatable { let query: String; let count: Int }
    let desk: Desk
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focus: Bool
    @State private var matches = [LibraryHit]()
    @State private var searching = true

    private func available(_ hit: LibraryHit) -> Bool {
        if !desk.navigationBlocked { return true }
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
        var active = desk.book
        active.chatDraft = desk.question.isEmpty ? nil : desk.question
        let others = desk.others
        guard let titles = try? await LibraryHit.titleResults(text,active:active,others:others),
              !Task.isCancelled, query == text else { return }
        matches = titles
        index = matches.firstIndex(where:available) ?? 0
        searching = matches.isEmpty && !text.trimmed.isEmpty
        guard !text.trimmed.isEmpty else { return }
        defer { if !Task.isCancelled { searching = false } }
        try? await Task.sleep(for:.milliseconds(75))
        guard !Task.isCancelled else { return }
        var ids = Set(matches.map(\.id))
        let store = desk.store
        for id in [active.id] + others.map(\.id) {
            let loaded = active.id == id ? active : nil
            let worker = Task.detached(priority:.userInitiated) {
                let book = try loaded ?? store.load(id)
                return LibraryHit.search(text,in:[book])
            }
            do {
                let results = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, text == query else { return }
                for start in stride(from:0,to:results.count,by:100) {
                    let batch = results[start..<min(start+100,results.count)].filter { ids.insert($0.id).inserted }
                    matches.append(contentsOf:batch)
                    if !matches.isEmpty { searching = false }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                }
            } catch {
                guard !Task.isCancelled else { return }
                let title = loaded?.title ?? others.first { $0.id == id }?.title ?? "notebook"
                desk.error = "Could not search " + title + ". " + error.localizedDescription
            }
        }
    }

    func open(_ hit: LibraryHit) {
        guard !searching && available(hit) else { return }
        if hit.id.book != desk.book.id {
            guard !desk.navigationBlocked, let target = desk.others.first(where:{ $0.id == hit.id.book }) else { return }
            desk.openNotebook(target) { reveal(hit) }
            return
        }
        reveal(hit)
    }
    private func reveal(_ hit: LibraryHit) {
        guard hit.id.book == desk.book.id else { return }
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
                Button("Esc") { desk.back() }.buttonStyle(HoverStyle(corner:5)).muted().padding(.horizontal,6).padding(.vertical,3).box(.wash,radius:5).accessibilityLabel("Dismiss search")
            }.padding(17)
            Rule()
            if searching && matches.isEmpty {
                // Keep focus stable while the initial title list arrives.
                if query.trimmed.isEmpty { Color.clear.frame(height:80) }
                else { ProgressView().controlSize(.small).frame(height:80) }
            } else if matches.isEmpty {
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
                Text(desk.navigationBlocked ? "Finish the current task to switch chats" : "All notebooks").lineLimit(1)
                Spacer()
                Text("↑ ↓  Navigate     ↵  Open")
            }.muted().padding(.horizontal,16).frame(height:38)
        }.frame(width:568).task { await Task.yield(); focus = true }
            .task(id:SearchKey(query:query,count:desk.others.count)) { await update() }
    }
}
