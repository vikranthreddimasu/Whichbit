import SwiftUI

struct TriggerKey: PreferenceKey {
    static var defaultValue: [Fly:Anchor<CGRect>] { [:] }
    static func reduce(value: inout [Fly:Anchor<CGRect>],nextValue: () -> [Fly:Anchor<CGRect>]) {
        value.merge(nextValue(),uniquingKeysWith:{ _,last in last })
    }
}
extension View {
    func trigger(_ id: Fly) -> some View { anchorPreference(key:TriggerKey.self,value:.bounds) { [id:$0] } }
    func secondaryClick(_ action: @escaping () -> Void) -> some View {
        overlay(SecondaryClick(action:action))
    }
}

private struct SecondaryClick: NSViewRepresentable {
    let action: () -> Void
    final class Target: NSView {
        var action: (() -> Void)?
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent,
                  event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            else { return nil }
            return super.hitTest(point)
        }
        override func rightMouseDown(with event: NSEvent) { action?() }
        override func mouseDown(with event: NSEvent) { action?() }
    }
    func makeNSView(context: Context) -> Target { Target() }
    func updateNSView(_ view: Target,context: Context) { view.action = action }
}

// The menu stays inside its own window and flips above triggers near the bottom.
struct AttachedLayout: Layout {
    let target: CGRect?
    func sizeThatFits(proposal: ProposedViewSize,subviews: Subviews,cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }
    func placeSubviews(in bounds: CGRect,proposal: ProposedViewSize,subviews: Subviews,cache: inout ()) {
        guard let view = subviews.first else { return }
        let size = view.sizeThatFits(.unspecified)
        var x = bounds.midX - size.width/2
        var y = bounds.minY + max(54,(bounds.height-size.height)*0.34)
        if let r = target {
            x = bounds.minX + (r.midX > bounds.width*0.56 ? r.maxX-size.width : r.minX)
            y = bounds.minY + (r.maxY+size.height+16 <= bounds.height ? r.maxY+6:r.minY-size.height-6)
        }
        x = max(bounds.minX+10,min(x,bounds.maxX-size.width-10))
        y = max(bounds.minY+40,min(y,bounds.maxY-size.height-10))
        view.place(at:CGPoint(x:x,y:y),anchor:.topLeading,proposal:ProposedViewSize(size))
    }
}
private struct MenuOption: Equatable, Sendable {
    let id: String
    let checked: Bool
    let action: @MainActor @Sendable () -> Void
    static func == (lhs: Self,rhs: Self) -> Bool { lhs.id == rhs.id && lhs.checked == rhs.checked }
}
private struct MenuOptionsKey: PreferenceKey {
    static let defaultValue = [MenuOption]()
    static func reduce(value: inout [MenuOption],nextValue: () -> [MenuOption]) { value += nextValue() }
}
private extension EnvironmentValues {
    @Entry var highlightedOption: String? = nil
    @Entry var menuSelection: Binding<Int?> = .constant(nil)
}

private struct MenuKeys: ViewModifier {
    var focusFirst = false
    @State private var options = [MenuOption]()
    @State private var selected: Int?
    @FocusState private var focused: Bool
    var highlight: String? {
        if let selected,options.indices.contains(selected) { return options[selected].id }
        return nil
    }
    func body(content: Content) -> some View {
        ScrollViewReader { reader in
            content
                .environment(\.highlightedOption,highlight)
                .environment(\.menuSelection,$selected)
                .onPreferenceChange(MenuOptionsKey.self) { items in
                    Task { @MainActor in
                        if focusFirst && options.isEmpty && !items.isEmpty { selected = 0 }
                        options = items
                    }
                }
                .focusable(!focusFirst).focusEffectDisabled().focused($focused)
                .task { if !focusFirst { await Task.yield(); focused = true } }
                .onKeyPress(.downArrow) { step(1) }
                .onKeyPress(.upArrow) { step(-1) }
                .onKeyPress(.return) {
                    guard let selected,options.indices.contains(selected) else { return .ignored }
                    options[selected].action()
                    return .handled
                }
                .onChange(of:highlight) { _,id in if let id { reader.scrollTo(id) } }
        }
    }
    func step(_ delta: Int) -> KeyPress.Result {
        guard !options.isEmpty else { return .ignored }
        selected = ((selected ?? (delta == 1 ? -1:0)) + delta + options.count) % options.count
        return .handled
    }
}

struct MenuLine: View {
    let icon: String
    let name: String
    var detail = ""
    var checked = false
    var danger = false
    var identifier: String? = nil
    var action: @MainActor @Sendable () -> Void
    @Environment(\.highlightedOption) private var highlight
    @Environment(\.menuSelection) private var selection
    @Environment(\.isEnabled) private var enabled
    @FocusState private var keyboardFocus: Bool
    var key: String { identifier ?? icon + name }
    var body: some View {
        Button(action:action) {
            HStack(spacing:10) {
                Image(systemName:icon).font(.system(size:14)).frame(width:18).foregroundStyle(danger ? Color.danger:.muted)
                Text(name).lineLimit(1).truncationMode(.middle).foregroundStyle(danger ? Color.danger:.ink)
                Spacer(minLength:5)
                if !detail.isEmpty { Text(detail).font(.system(size:12)).foregroundStyle(Color.faint).fixedSize() }
                if checked { Image(systemName:"checkmark").font(.system(size:12,weight:.semibold)) }
            }.font(.ui).padding(.horizontal,9).frame(height:33)
        }.buttonStyle(HoverStyle()).accessibilityAddTraits(checked ? .isSelected:[])
            .selectedRow(highlight == key).id(key)
            .focusable(!danger || highlight == key).focusEffectDisabled(highlight == key).focused($keyboardFocus)
            .task(id:highlight) {
                guard highlight == key else { return }
                await Task.yield()
                if !Task.isCancelled { keyboardFocus = true }
            }
            .onHover { if $0 && highlight != nil { selection.wrappedValue = nil } }
            .preference(key:MenuOptionsKey.self,value:enabled ? [MenuOption(id:key,checked:checked,action:action)] : [])
    }
}
struct MenuTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.captionUI).foregroundStyle(Color.muted).lineLimit(1)
            .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10).padding(.vertical,7)
    }
}
enum Removal { case chat(ChatRowID,String), book, source(Source), output(Output) }

struct FlyContent: View {
    let desk: Desk
    let fly: Fly
    @State private var removing: Removal?
    var body: some View {
        Group {
            if let removing { RemovalView(desk:desk,item:removing) }
            else {
                switch fly {
                case .search: QuickFind(desk:desk)
                case .web: LinkEntry(desk:desk)
                case .renameChat(let id): NameEntry(desk:desk,rename:true,chatID:id)
                case .create,.rename: NameEntry(desk:desk,rename:fly == .rename)
                case .studioScope: ScopeMenu(desk:desk).modifier(MenuKeys())
                default:
                    VStack(spacing:1) { lines }.padding(6).frame(width:width)
                        .modifier(MenuKeys(focusFirst:focusFirstAction))
                }
            }
        }.font(.ui).onExitCommand { desk.back() }
    }
    var focusFirstAction: Bool {
        switch fly {
        case .chat, .output, .source, .row, .actions: true
        default: false
        }
    }
    var width: CGFloat {
        switch fly {
        case .models,.books: 292
        case .suggestions: 354
        case .actions: 272
        case .add,.composerAdd,.sidebarAdd: 264
        default: 232
        }
    }
    var rule: some View { Rule().padding(.vertical,4).padding(.horizontal,5) }
    @ViewBuilder var lines: some View {
        switch fly {
        case .suggestions:
            MenuTitle("Suggested questions")
            ForEach(desk.suggestions.indices,id:\.self) { index in
                let question = desk.suggestions[index]
                MenuLine(icon:["text.alignleft","arrow.triangle.branch","scope"][index],name:question) {
                    desk.composerText = question
                    desk.generate(focus:question)
                }
            }
        case .chat(let id):
            if let chat = desk.chat(at:id) {
                MenuLine(icon:"pencil",name:"Rename chat",detail:id.chat == desk.book.chatID && id.notebook == desk.book.id ? "⌥⌘R":"") { desk.fly = .renameChat(id) }
                MenuLine(icon:"pin",name:chat.pinned == true ? "Unpin chat":"Pin chat",detail:id.chat == desk.book.chatID && id.notebook == desk.book.id ? "⌥⌘P":"") { desk.editChat(id,pin:chat.pinned != true) }
                rule
                MenuLine(icon:"trash",name:"Delete chat",danger:true) { removing = .chat(id,chat.title) }
            }
        case .actions:
            MenuTitle(desk.book.example ? "Sample notebook · Fictional field study" : desk.book.title)
            MenuLine(icon:"pin",name:desk.book.pinned == true ? "Unpin notebook":"Pin notebook") {
                desk.book.pinned = desk.book.pinned != true
                desk.save()
                desk.fly = nil
            }
            MenuLine(icon:"pencil",name:"Rename") { desk.fly = .rename }
            MenuLine(icon:"square.and.arrow.up",name:"Export notebook",detail:"⇧⌘E") { desk.fly = nil; desk.backup() }
            MenuLine(icon:"doc.text",name:"Export Markdown") { desk.fly = nil; desk.export(desk.book.title,ext:"md") { [book = desk.book] in Data(book.markdown.utf8) } }
            rule
            MenuLine(icon:"trash",name:"Move to Trash",danger:true) { removing = .book }.disabled(desk.busy || (desk.importing && desk.imports?.notebook == desk.book.id))
        case .books:
            MenuTitle("Notebooks")
            ForEach(desk.catalog.prefix(7)) { book in
                MenuLine(icon:"book.closed",name:book.title,checked:book.id == desk.book.id,identifier:book.id.uuidString) { desk.openNotebook(book) }
            }
            rule
            MenuLine(icon:"plus",name:"New notebook",detail:"⌘N") { desk.fly = .create }
            MenuLine(icon:"books.vertical",name:"Open library",detail:"⌘O") { desk.openLibrary() }
        case .composerAdd,.sidebarAdd,.add:
            MenuTitle("Add sources")
            MenuLine(icon:"paperclip",name:"Choose files") { desk.fly = nil; desk.chooseFiles() }
            MenuLine(icon:"globe",name:"Web page or PDF link") { desk.showLinkEntry() }
            MenuLine(icon:"doc.on.clipboard",name:"Paste text") { desk.show(.paste) }
            rule
            Text("You can also drop files into the notebook.").font(.system(size:12)).foregroundStyle(Color.muted)
                .frame(maxWidth:.infinity,alignment:.leading).lineSpacing(2).padding(.horizontal,10).padding(.vertical,6)
        case .models:
            MenuTitle("Local models")
            ScrollView {
                VStack(spacing:1) {
                    ForEach(desk.engine.models) { model in
                        MenuLine(icon:"cpu",name:model.label,detail:model.bytes,checked:desk.engine.model == model.name,identifier:model.name) {
                            desk.engine.model = model.name; desk.fly = nil
                        }.help(model.name)
                    }
                }
            }.frame(height:min(270,CGFloat(desk.engine.models.count)*34))
            rule
            MenuLine(icon:"slider.horizontal.3",name:"Manage models") { desk.settings(.models) }
        case .row(let id): sourceLines(id)
        case .source:
            if case .source(let id) = desk.panel { sourceLines(id) }
        case .output:
            if case .output(let id) = desk.panel, let output = desk.book.outputs.first(where: { $0.id == id }) {
                MenuLine(icon:"doc.on.doc",name:"Copy Markdown") { desk.fly = nil; desk.copy(output.markdown) }
                MenuLine(icon:"doc.badge.plus",name:"Use as source") {
                    desk.fly = nil
                    do {
                        let label = output.format.rawValue + " · " + (output.model.isEmpty ? "Note" : output.model)
                        var source = try Importer.make(output.title,"Studio",[Page(label:label,text:output.content)])
                        source.derivedFrom = output.id
                        try desk.add(source)
                        desk.message("Added to sources")
                    }
                    catch { desk.error = error.localizedDescription }
                }
                rule
                MenuLine(icon:"doc.richtext",name:"Export PDF") { desk.fly = nil; desk.export(output.title,ext:"pdf") { try PrintExport.render(output) } }
                MenuLine(icon:"doc.text",name:output.format == .audio ? "Export script (Markdown)" : "Export Markdown") { desk.fly = nil; desk.export(output.title,ext:"md") { Data(output.markdown.utf8) } }
                if !output.items.isEmpty {
                    MenuLine(icon:"tablecells",name:"Export CSV") { desk.fly = nil; desk.export(output.title,ext:"csv") { Data(output.csv.utf8) } }
                }
                rule
                MenuLine(icon:"trash",name:"Delete",danger:true) { removing = .output(output) }
            }
        default: EmptyView()
        }
    }
    @ViewBuilder func sourceLines(_ id: UUID) -> some View {
        if let source = desk.book.sources.first(where:{ $0.id == id }) {
            if fly != .source { MenuLine(icon:"doc.text",name:"Open source") { desk.show(.source(id)) } }
            MenuLine(icon:"checkmark.circle",name:"Use only this source") { desk.select(id); desk.fly = nil }
            MenuLine(icon:"checkmark.circle.fill",name:"Select all sources") { desk.select(nil); desk.fly = nil }
            rule
            MenuLine(icon:"doc.on.doc",name:"Copy text") { desk.fly = nil; desk.copy(source.text) }
            MenuLine(icon:"arrow.down.doc",name:"Export text") { desk.fly = nil; desk.export(source.title,ext:"txt") { Data(source.text.utf8) } }
            rule
            MenuLine(icon:"trash",name:"Remove source",danger:true) { removing = .source(source) }.disabled(desk.busy)
        }
    }
}
struct RemovalView: View {
    let desk: Desk
    let item: Removal
    @FocusState private var cancelFocused: Bool
    var info: (String,String,String) {
        switch item {
        case .chat(_,let title): ("Delete chat?", "“" + title.limited(60) + "” will be deleted. Sources and saved work will stay in this notebook.","Delete")
        case .book: ("Move notebook to Trash?",desk.book.title + " and its contents can be recovered from the Trash.","Move to Trash")
        case .source(let source): ("Remove source?",source.title + " will be removed. Existing chats and saved work keep their cited passages.","Remove")
        case .output(let output): ("Delete " + output.format.rawValue.lowercased() + "?",output.title + " will be permanently deleted.","Delete")
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Text(info.0).font(.heading)
            Text(info.1).muted().lineSpacing(3).lineLimit(5).fixedSize(horizontal:false,vertical:true)
            HStack {
                Spacer()
                Action("Cancel",nil,.quiet) { desk.fly = nil }
                    .focused($cancelFocused).task { await Task.yield(); cancelFocused = true }
                Action(info.2,nil,.destructive) {
                    desk.fly = nil
                    switch item {
                    case .chat(let id,_): desk.deleteChat(id)
                    case .book: desk.deleteBook()
                    case .source(let source):
                        desk.book.sources.removeAll { $0.id == source.id }; desk.book.example = false; desk.save()
                        if desk.panel?.id == source.id.uuidString { desk.closePanel() }
                    case .output(let output):
                        desk.drafts[desk.book.id.uuidString + output.id.uuidString] = nil
                        desk.journal.state.study?[desk.book.id]?[output.id] = nil
                        desk.book.outputs.removeAll { $0.id == output.id }
                        if desk.completedTask?.output == output.id { desk.completedTask = nil }
                        desk.save()
                        desk.closePanel()
                    }
                }
            }.padding(.top,5)
        }.padding(17).frame(width:300)
    }
}
extension LocalModel {
    var label: String { ModelChoice.title(for:name) }
    var bytes: String { ByteCountFormatter.string(fromByteCount:size,countStyle:.file) }
}
struct ScopeMenu: View {
    let desk: Desk
    @State private var query = ""
    @State private var staged: Set<UUID>?
    init(desk: Desk) {
        self.desk = desk
        _staged = State(initialValue:desk.studioSelection)
    }
    var chosen: Set<UUID> { staged ?? Set(desk.book.selected.map(\.id)) }
    var results: [Source] { desk.book.sources.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) } }
    var body: some View {
        VStack(spacing:4) {
            HStack(spacing:0) {
                Text("This creation only").font(.heading)
                Spacer()
                Action("All",nil,.quiet) { staged = Set(desk.book.sources.map(\.id)) }
                Action("None",nil,.quiet) { staged = [] }
            }.padding(.leading,9).padding(.vertical,3)
            MenuLine(icon:"books.vertical",name:"Use notebook selection",checked:staged == nil) { staged = nil }
            if desk.book.sources.count > 6 { Entry(prompt:"Filter sources",text:$query,icon:"magnifyingglass").padding(.horizontal,5) }
            if results.isEmpty {
                Text(query.isEmpty ? "No sources yet":"No matching sources").muted().padding()
            } else {
                ScrollView {
                    LazyVStack(spacing:1) {
                        ForEach(results) { source in
                            MenuLine(icon:source.symbol,name:source.title,checked:chosen.contains(source.id),identifier:source.id.uuidString) {
                                var next = chosen
                                if !next.insert(source.id).inserted { next.remove(source.id) }
                                staged = next
                            }
                        }
                    }
                }.frame(height:min(246,CGFloat(results.count)*34))
            }
            Rule().padding(.horizontal,5)
            HStack {
                Text("\(chosen.count) selected").muted()
                Spacer()
                Action("Cancel",nil,.quiet) { desk.fly = nil }
                Action("Apply",nil,.primary) { desk.studioSelection = staged; desk.fly = nil }
            }.padding(5)
        }.padding(6).frame(width:296)
    }
}
struct NameEntry: View {
    let desk: Desk
    let rename: Bool
    var chatID: ChatRowID? = nil
    @State private var name = ""
    var valid: Bool { !name.trimmed.isEmpty && name.count <= 100 }
    var body: some View {
        VStack(alignment:.leading,spacing:17) {
            HStack {
                Text(chatID != nil ? "Rename chat":rename ? "Rename notebook":"New notebook").font(.system(size:17,weight:.semibold))
                Spacer()
                IconButton("xmark","Close") { desk.fly = nil }
            }
            Entry(prompt:chatID == nil ? "Notebook title":"Chat title",text:$name,autofocus:true,submit:save)
            HStack {
                if name.count > 100 { Text("Use up to 100 characters").foregroundStyle(Color.danger).font(.small) }
                Spacer()
                Action("Cancel",nil,.quiet) { desk.fly = nil }
                Action(rename ? "Save":"Create",nil,.primary,action:save).disabled(!valid)
            }
        }.padding(20).frame(width:408).onAppear { if let chatID { name = desk.chat(at:chatID)?.title.limited(100) ?? "" } else if rename { name = desk.book.title } }
    }
    func save() {
        guard valid else { return }
        if let chatID { desk.editChat(chatID,name:name.trimmed) }
        else if rename { desk.book.title = name.trimmed; desk.save(); desk.fly = nil }
        else { desk.switchTo(Notebook(title:name.trimmed),new:true) }
    }
}
