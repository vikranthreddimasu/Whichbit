import SwiftUI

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
