import SwiftUI

struct DetailPanel: View {
    let desk: Desk
    let inset: Bool
    var body: some View {
        Group {
            if let panel = desk.panel {
                VStack(spacing:0) {
                    toolbar(panel)
                    contents(panel)
                        .frame(maxWidth:desk.large ? 760:.infinity,maxHeight:.infinity,alignment:.top)
                        .id(panel.id)
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private func toolbar(_ panel: Panel) -> some View {
        let passage = desk.outputPassage != nil
        let parent = passage ? title(panel) : desk.drawer?.rawValue
        return HStack(spacing:3) {
            if let parent {
                Button {
                    if passage { desk.outputPassage = nil }
                    else { desk.closePanel() }
                } label: {
                    HStack(spacing:4) {
                        Image(systemName:"chevron.left").font(.captionUI)
                        Text(parent).font(.control).lineLimit(1)
                    }.foregroundStyle(Color.muted).padding(.horizontal,6).frame(height:28)
                }.buttonStyle(HoverStyle()).accessibilityLabel("Back to " + parent)
            }
            if parent == nil || passage {
                Text(passage ? "Passages":title(panel)).font(.ui.weight(.semibold)).lineLimit(1).padding(.leading,8)
            } else if case .passages = panel {
                Text("Passages").font(.heading)
            }
            Spacer(minLength:2)
            if case .source = panel {
                IconButton("ellipsis","Source actions") { desk.openFly(.source) }.trigger(.source)
            }
            if case .output = panel, !passage {
                IconButton("ellipsis","Saved item actions") { desk.openFly(.output) }.trigger(.output)
            }
            IconButton(desk.large ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right",desk.large ? "Return to split view":"Expand") { desk.large.toggle() }
            IconButton("xmark","Close " + (desk.drawer?.rawValue ?? "panel")) { desk.dismissDrawer() }
        }.frame(height:WindowMetrics.header).padding(.leading,inset && !desk.isFullScreen ? WindowMetrics.controlsInset : WindowMetrics.leading).padding(.trailing,10).background(WindowDragGestureView())
    }
    func title(_ panel: Panel) -> String {
        switch panel {
        case .source: "Source"
        case .output(let id): desk.book.outputs.first { $0.id == id }?.format.rawValue ?? "Saved"
        case .note: "New note"
        case .passages: "Passages"
        case .generate: "Create"
        case .paste: "Add source"
        }
    }
    @ViewBuilder func contents(_ panel: Panel) -> some View {
        switch panel {
        case .source(let id):
            if let source = desk.book.sources.first(where:{ $0.id == id }) { Reader(desk:desk,source:source).id(source.id) }
        case .output(let id):
            if let output = desk.book.outputs.first(where:{ $0.id == id }) { Viewer(desk:desk,output:output).id(output.id) }
        case .generate(let format): GenerationPanel(desk:desk,format:format)
        case .note(let turn): NotePanel(desk:desk,turn:turn)
        case .passages(let refs,let index,_): PassageView(desk:desk,refs:refs,initial:index)
        case .paste: AddPanel(desk:desk)
        }
    }
}

struct EditableTitle: View {
    let desk: Desk
    let title: String
    var save: (String) -> Void
    @State private var editing = false
    @State private var value = ""
    @State private var hover = false
    @FocusState private var focus: Bool
    var body: some View {
        if editing {
            HStack {
                TextField("Title",text:$value).textFieldStyle(.plain).font(.itemTitle).focused($focus)
                    .onSubmit(commit).onExitCommand { editing = false }
                IconButton("checkmark","Save title",action:commit).disabled(value.trimmed.isEmpty)
            }.onAppear { desk.renamingTitle = true; value = title; focus = true }
                .onDisappear { desk.renamingTitle = false }
                .onChange(of:focus) { _,on in if !on && editing { commit() } }
        } else {
            Button { editing = true } label: {
                HStack(spacing:7) {
                    Text(title).font(.itemTitle).tracking(-0.35).multilineTextAlignment(.leading).lineLimit(3).fixedSize(horizontal:false,vertical:true)
                    Image(systemName:"pencil").foregroundStyle(Color.muted).opacity(hover ? 1:0)
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(RowPressStyle()).accessibilityHint("Rename title").onHover { hover = $0 }.help("Rename")
        }
    }
    func commit() {
        if !value.trimmed.isEmpty, value.trimmed != title { save(value.trimmed.limited(160)) }
        editing = false
    }
}

struct LinkEntry: View {
    @Bindable var desk: Desk
    private var valid: Bool {
        guard let url = URL(string:desk.address.trimmed) else { return false }
        return url.scheme == "https" && url.host != nil && url.user == nil && url.password == nil
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("Add a link").font(.heading)
                Spacer()
                IconButton("xmark","Close") { desk.fly = nil }
            }
            Entry(prompt:"https://",text:$desk.address,icon:"link",autofocus:true,submit:save)
            Text(!desk.address.isEmpty && !valid ? "Use an HTTPS link without a username or password." : "Save a snapshot of a public web page or PDF.").muted().fixedSize(horizontal:false,vertical:true)
            HStack {
                Action("Paste text",nil,.quiet) { desk.show(.paste) }
                Spacer()
                Action("Add source","plus",.primary,action:save).disabled(!valid || desk.importing)
            }
        }.padding(16).frame(width:356).onChange(of:desk.address) { desk.rememberPaste() }
    }
    func save() {
        guard valid, !desk.importing, let url = URL(string:desk.address.trimmed), url.scheme == "https" else { return }
        desk.files([url])
    }
}

struct AddPanel: View {
    @Bindable var desk: Desk
    var canSave: Bool { !desk.importing && !desk.importTitle.trimmed.isEmpty && !desk.importText.trimmed.isEmpty }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Paste text").font(.itemTitle)
            Entry(prompt:"Source title",text:$desk.importTitle,autofocus:true)
            WritingArea(text:$desk.importText,prompt:"Paste your text here…",plain:true)
            HStack {
                Text("\(desk.importText.count) characters").muted()
                Spacer()
                Action("Add source","plus",.primary,action:save).disabled(!canSave).keyboardShortcut("s")
            }
        }.padding(.horizontal,20).padding(.top,10).padding(.bottom,18)
            .onChange(of:desk.importText) { desk.rememberPaste() }
            .onChange(of:desk.importTitle) { desk.rememberPaste() }
    }
    func save() {
        guard canSave else { return }
        do {
            try desk.add(Importer.make(desk.importTitle,"Text",[Page(label:"Text",text:desk.importText.trimmed)]))
            desk.importText = ""; desk.importTitle = ""; desk.rememberPaste(); desk.closePanel(); desk.message("Source added")
        } catch { desk.error = error.localizedDescription }
    }
}

struct NotePanel: View {
    @Bindable var desk: Desk
    let turn: Turn?
    @State private var preview = false
    @AppStorage("readingSize") private var size = "Default"
    var key: String { desk.book.id.uuidString + (turn?.id.uuidString ?? "new") }
    var title: String { desk.noteTitles[key] ?? turn?.question.limited(48) ?? "" }
    var value: String { desk.drafts[key] ?? turn?.answer ?? "" }
    var body: some View {
        VStack(spacing:14) {
            TextField("Note title",text:Binding(get:{ title },set:{ desk.noteTitles[key] = $0 }),prompt:Text(""),axis:.vertical).lineLimit(1...3)
                .textFieldStyle(.plain).fieldHint("Note title",empty:title.isEmpty).font(.itemTitle)
            HStack {
                Text("Draft").font(.sectionLabel).foregroundStyle(Color.muted)
                Spacer()
                Action(preview ? "Edit" : "Preview",preview ? "pencil":"eye",.quiet) { preview.toggle() }
            }
            if preview {
                ScrollView {
                    Text(References.format(value,count:turn?.evidence.count ?? 0))
                        .font(.reading(size)).lineSpacing(5).textSelection(.enabled)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .environment(\.openURL,OpenURLAction { _ in .discarded })
                }
            } else {
                WritingArea(text:Binding(get:{ value },set:{ desk.drafts[key] = $0 }),prompt:"Start writing…",plain:true,autofocus:true)
            }
            HStack {
                if !value.isEmpty { Text("\(value.split(whereSeparator:\.isWhitespace).count) words").muted() }
                Spacer()
                Action("Discard",nil,.quiet) { clear() }
                Action("Save note",nil,.primary) {
                    let name = title.trimmed.isEmpty ? value.trimmed.limited(60) : title.trimmed
                    let note = Output(title:name,format:.note,model:turn?.model ?? "",body:value.trimmed,evidence:turn?.evidence ?? [],selectedCount:turn?.selectedCount)
                    desk.book.outputs.insert(note,at:0)
                    desk.save()
                    clear()
                    desk.show(.output(note.id))
                    desk.message("Note saved")
                }.keyboardShortcut("s").disabled(value.trimmed.isEmpty)
            }
        }.padding(.horizontal,20).padding(.top,10).padding(.bottom,18)
    }
    func clear() { desk.noteTitles[key] = nil; desk.drafts[key] = nil; desk.closePanel() }
}
struct Reader: View {
    @Bindable var desk: Desk
    let source: Source
    @AppStorage("readingSize") private var size = "Default"
    @State private var lines = [ReaderLine]()
    @State private var loadedQuery: String?
    @State private var position = ScrollPosition()
    @State private var words: Int?
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:12) {
                EditableTitle(desk:desk,title:source.title) { title in
                    if let i = desk.book.sources.firstIndex(where:{ $0.id == source.id }) {
                        desk.book.sources[i].title = title; desk.book.example = false; desk.save()
                    }
                }
                HStack(spacing:8) {
                    Image(systemName:source.symbol)
                    Text(source.kind)
                    if let words { Text("·"); Text("\(words) words") }
                    Spacer()
                    if let link = source.origin,let url = URL(string:link),url.scheme == "https" {
                        Link(destination:url) { Label("Original",systemImage:"arrow.up.right") }.foregroundStyle(Color.muted)
                    }
                }.muted()
                if let id = source.derivedFrom {
                    if let original = desk.book.outputs.first(where:{ $0.id == id }) {
                        Button("Derived from " + original.title) { desk.show(.output(id)) }.lineLimit(1)
                    } else { Text("Derived from a Studio item that was removed").muted() }
                }
                Entry(prompt:"Find in source",text:$desk.readerQuery,icon:"magnifyingglass")
            }.padding(.horizontal,20).padding(.top,10).padding(.bottom,20)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:13) {
                    if loadedQuery != desk.readerQuery {
                        ProgressView("Preparing text…").controlSize(.small)
                    } else if lines.isEmpty {
                        EmptyLabel(icon:"magnifyingglass",title:"No matches",detail:"Try another word or clear the search.")
                    } else {
                        ForEach(lines.indices,id:\.self) { i in
                            let line = lines[i]
                            if line.heading { Text(line.text).font(.captionUI).foregroundStyle(Color.muted) }
                            else { Text(highlight(line.text)).font(.reading(size)).lineSpacing(5).fixedSize(horizontal:false,vertical:true) }
                        }
                    }
                }.textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,22).padding(.bottom,28)
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for:CGFloat.self) { $0.visibleRect.minY } action: { _,y in
                if loadedQuery == desk.readerQuery && position.isPositionedByUser {
                    desk.readerOffsets[source.revision] = (desk.readerQuery,max(0,y))
                }
            }
            .task(id:desk.readerQuery) {
                let query = desk.readerQuery
                do {
                    if loadedQuery != nil && !query.isEmpty { try await Task.sleep(for:.milliseconds(120)) }
                    let result = try await ReaderLine.prepare(source,query:query)
                    try Task.checkCancellation()
                    lines = result
                    loadedQuery = query
                    let saved = desk.readerOffsets[source.revision]
                    position.scrollTo(y:saved?.query == query ? saved?.y ?? 0 : 0)
                    Performance.event("Reader prepared")
                } catch { return }
            }
            Rule()
            HStack {
                Button { desk.toggle(source) } label: {
                    Label(source.selected ? "Included in all chats":"Use in all chats",systemImage:source.selected ? "checkmark.circle.fill":"circle")
                }.buttonStyle(HoverStyle()).muted()
                Spacer()
                Action("Summarize","text.alignleft") {
                    desk.generate(focus:"Summarize " + source.title + " and identify its key evidence.",only:source.id)
                }.help("Ask about this source only").disabled(desk.busy)
            }.padding(.horizontal,16).padding(.vertical,12)
        }.task(id:source.id) { words = await Task.detached { source.words }.value }
    }
    func highlight(_ value: String) -> AttributedString {
        var result = AttributedString(value)
        guard !desk.readerQuery.isEmpty else { return result }
        var start = result.startIndex
        while start < result.endIndex, let match = result[start...].range(of:desk.readerQuery,options:[.caseInsensitive,.diacriticInsensitive]), match.upperBound > start {
            result[match].backgroundColor = Color.yellow.opacity(0.32)
            start = match.upperBound
        }
        return result
    }
}
// Keep the selected excerpt in one predictable place. Nearby references stay
// scannable, even when a local model draws on many long chunks.
struct PassageView: View {
    let desk: Desk
    let refs: [Evidence]
    let initial: Int
    @AppStorage("readingSize") private var size = "Default"
    private var selected: Int { min(max(0,initial - 1),max(0,refs.count - 1)) }
    var body: some View {
        if refs.isEmpty {
            EmptyLabel(icon:"text.quote",title:"No passages",detail:"This item has no saved source excerpts.")
        } else {
            let ref = refs[selected]
            VStack(alignment:.leading,spacing:0) {
                ScrollView {
                    VStack(alignment:.leading,spacing:0) {
                        HStack(alignment:.top,spacing:10) {
                            number(selected,true)
                            VStack(alignment:.leading,spacing:5) {
                                Text(ref.title).font(.system(size:18,weight:.semibold)).tracking(-0.25)
                                if !ref.location.isEmpty { Text(ref.location).muted() }
                            }
                        }.padding(.bottom,18)
                        VStack(alignment:.leading,spacing:14) {
                            ForEach(Array(ref.text.components(separatedBy:"\n\n").enumerated()),id:\.offset) { _,paragraph in
                                if !paragraph.trimmed.isEmpty {
                                    Text(paragraph.trimmed).font(.reading(size)).lineSpacing(5)
                                        .fixedSize(horizontal:false,vertical:true)
                                }
                            }
                        }.textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                        if refs.count > 1 {
                            Rule().padding(.vertical,22)
                            Text("Other passages").font(.sectionLabel).foregroundStyle(Color.muted).padding(.bottom,8)
                            ForEach(refs.indices,id:\.self) { i in
                                if i != selected {
                                    Button { desk.focusPassage(i + 1) } label: {
                                        HStack(spacing:10) {
                                            number(i,false)
                                            VStack(alignment:.leading,spacing:3) {
                                                Text(refs[i].title).font(.ui.weight(.medium)).lineLimit(1)
                                                if refs[i].location != ref.location && !refs[i].location.isEmpty {
                                                    Text(refs[i].location).muted().lineLimit(1)
                                                }
                                            }
                                            Spacer(minLength:2)
                                            Image(systemName:"chevron.right").font(.caption).foregroundStyle(Color.faint)
                                        }.padding(.vertical,8).padding(.horizontal,7)
                                    }.buttonStyle(HoverStyle()).padding(.horizontal,-7)
                                }
                            }
                        }
                    }.padding(.horizontal,20).padding(.bottom,24).padding(.top,12)
                }.id(selected)
                Rule()
                HStack(spacing:3) {
                    Text("\(selected + 1) of \(refs.count)").monospacedDigit().muted()
                    Spacer()
                    CopyButton(desk:desk,title:"Copy passage") { ref.text }.id(selected)
                    if refs.count > 1 {
                    IconButton("chevron.left","Previous passage") { desk.focusPassage(selected) }.disabled(selected == 0)
                    IconButton("chevron.right","Next passage") { desk.focusPassage(selected + 2) }.disabled(selected + 1 == refs.count)
                    }
                }.padding(.leading,20).padding(.trailing,10).padding(.vertical,10)
            }
        }
    }
    private func number(_ i: Int,_ active: Bool) -> some View {
        Text("\(i + 1)").font(.captionUI).monospacedDigit().foregroundStyle(active ? Color.paper:.muted)
            .frame(width:22,height:22).background(active ? Color.ink:.track,in:Circle())
    }
}
