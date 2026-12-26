import SwiftUI

struct SourcesPanel: View {
    @Bindable var desk: Desk
    @State private var hover: UUID?

    var body: some View {
        let sources = desk.book.sources
        let included = sources.filter(\.selected).count
        let query = desk.sourceFilter.trimmed
        let results = sources.filter {
            (!desk.includedOnly || $0.selected) && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.kind.localizedCaseInsensitiveContains(query))
        }
        VStack(spacing:0) {
            HStack(spacing:6) {
                Text("Sources").font(.heading)
                Spacer()
                IconButton("plus","Add sources  ⌘I") { desk.openFly(.sidebarAdd) }.trigger(.sidebarAdd).disabled(desk.busy)
                IconButton("xmark","Close sources") { desk.dismissDrawer() }
            }.padding(.leading,20).padding(.trailing,10).frame(height:WindowMetrics.header).background(WindowDragGestureView())
            if sources.isEmpty {
                EmptyLabel(icon:"doc.on.doc",title:"No sources yet",detail:"Drop files here, paste text or add a link.")
                Action("Add sources","plus",.primary) { desk.fly = .add }.disabled(desk.busy)
                Spacer()
            } else {
                if sources.count > 6 || !desk.sourceFilter.isEmpty {
                    Entry(prompt:"Find by title or type",text:$desk.sourceFilter,icon:"magnifyingglass").padding(.horizontal,14).padding(.bottom,8)
                }
                HStack(spacing:4) {
                    Button { desk.includedOnly.toggle() } label: {
                        HStack(spacing:5) {
                            Image(systemName:desk.includedOnly ? "line.3.horizontal.decrease.circle.fill":"line.3.horizontal.decrease.circle")
                            Text("\(included) of \(sources.count) included")
                        }.font(.small).foregroundStyle(desk.includedOnly ? Color.create:Color.muted)
                            .padding(.horizontal,6).frame(height:28)
                    }.selectedRow(desk.includedOnly).buttonStyle(HoverStyle()).accessibilityAddTraits(desk.includedOnly ? .isSelected:[]).help(desk.includedOnly ? "Show all sources":"Show included sources")
                    Spacer()
                    if !results.isEmpty {
                        let all = results.allSatisfy(\.selected)
                        let filtered = !query.isEmpty || desk.includedOnly
                        Button(all ? (filtered ? "Clear shown":"Clear all") : (filtered ? "Select shown":"Select all")) {
                            desk.selectMatches(Set(results.map(\.id)),included:!all)
                            if all { desk.includedOnly = false }
                        }.buttonStyle(HoverStyle()).font(.control).padding(.trailing,7)
                    }
                }.padding(.horizontal,12).padding(.bottom,7)
                Rule().padding(.horizontal,16)
                ScrollView {
                    LazyVStack(spacing:1) {
                        ForEach(results) { source in sourceRow(source) }
                        if results.isEmpty {
                            Text("No matching sources").muted().padding(.top,24)
                            Action("Clear filters",nil,.quiet) { desk.sourceFilter = ""; desk.includedOnly = false }
                        }
                    }.padding(9)
                }.id(query)
            }
        }
    }
    private func sourceRow(_ source: Source) -> some View {
        let over = hover == source.id || desk.fly == .row(source.id)
        return HStack(spacing:0) {
            Button { desk.show(.source(source.id)) } label: {
                HStack(spacing:9) {
                    Image(systemName:source.symbol).foregroundStyle(Color.muted).frame(width:17)
                    Text(source.title).lineLimit(1).truncationMode(.middle)
                }.foregroundStyle(source.selected ? Color.navigation:Color.faint)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .padding(.leading,8).padding(.trailing,3)
                    .frame(height:36).contentShape(Rectangle())
            }.buttonStyle(RowPressStyle()).help(source.title + " · " + source.kind)
                .accessibilityAction(named:"Source actions") { desk.openFly(.row(source.id)) }
            RowAccessory(pinned:false,visible:over,symbol:"ellipsis",title:"Actions for " + source.title) {
                desk.openFly(.row(source.id))
            }
            Button { desk.toggle(source) } label: {
                Image(systemName:source.selected ? "checkmark.circle.fill":"circle")
                    .font(.system(size:14,weight:.medium)).foregroundStyle(over ? Color.ink:Color.faint)
                    .frame(width:28,height:36).contentShape(Rectangle())
            }.buttonStyle(HoverStyle()).padding(.trailing,4)
                .accessibilityLabel((source.selected ? "Exclude ":"Include ") + source.title)
                .accessibilityValue(source.selected ? "Included":"Excluded")
                .help(source.selected ? "Exclude from answers":"Include in answers")
        }
            .navigationRow(selected:false,hovered:over)
            .onHover { inside in if inside { hover = source.id } else if hover == source.id { hover = nil } }
            .trigger(.row(source.id))
            .secondaryClick { desk.openFly(.row(source.id)) }
    }

}

extension Source {
    var symbol: String {
        switch kind {
        case "Web": "globe"
        case "PDF": "doc.richtext"
        case "Scan": "photo"
        case "Survey","CSV","TSV": "tablecells"
        case "Memo","Note": "note.text"
        default: "doc.text"
        }
    }
}
