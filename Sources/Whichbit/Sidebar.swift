import SwiftUI

private enum Rail {
    static let row: CGFloat = 34
    static let label = Font.workspace(15.5)
    static let section = Font.system(size:15,weight:.regular)
}

struct SourcesPane: View {
    let desk: Desk
    @State private var expanded = true
    @State private var showSaved = true
    @State private var hover: UUID?

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                if !desk.isFullScreen { Spacer(minLength:WindowMetrics.controlsInset - 10) }
                IconButton("sidebar.left","Hide sidebar  ⌘1",tint:.faint) { desk.showSources = false }
                if desk.isFullScreen { Spacer() }
                IconButton("chevron.left","Back  ⌘[",tint:.faint) { desk.navigate(.back) }
                    .disabled(!desk.canNavigate(.back))
                IconButton("chevron.right","Forward  ⌘]",tint:.faint) { desk.navigate(.forward) }
                    .disabled(!desk.canNavigate(.forward))
            }.padding(.leading,2).frame(height:WindowMetrics.header).background(WindowDragGestureView())
            HStack(spacing:11) {
                Button { desk.openFly(.sidebarBooks) } label: {
                    HStack(spacing:8) {
                        Text("Whichbit").font(.system(size:21,weight:.semibold)).tracking(-0.5)
                        Image(systemName:"chevron.down").font(.system(size:10)).foregroundStyle(Color.faint)
                    }.padding(.horizontal,8).frame(height:34)
                }.buttonStyle(HoverStyle()).trigger(.sidebarBooks).disabled(desk.busy)
                    .accessibilityLabel("Whichbit, switch notebooks").help("Switch notebooks")
                Spacer(minLength:0)
                Button { desk.fly = .create } label: {
                    Image(systemName:"plus").font(.system(size:15,weight:.medium))
                        .foregroundStyle(Color.create).frame(width:31,height:31)
                        .background(Color.create.opacity(0.12),in:Circle())
                }.buttonStyle(HoverStyle(tint:.create,corner:16)).disabled(desk.busy)
                    .accessibilityLabel("New notebook").help("New notebook  ⌘N")
                IconButton("magnifyingglass","Search notebook  ⌘K") { desk.fly = .search }
            }.frame(height:48).padding(.trailing,10).padding(.bottom,10)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    navigation("square.and.pencil","New chat") { desk.startChat() }.disabled(desk.busy).help("New chat  ⌘T")
                    navigation("note.text","New note") { desk.show(.note(nil)) }.help("New note  ⇧⌘N")
                    navigation("books.vertical","Library") { desk.openLibrary() }.disabled(desk.busy).help("Library  ⌘O")
                    section("Sources",isOpen:$expanded) {
                        IconButton("plus","Add sources") { desk.openFly(.sidebarAdd) }.trigger(.sidebarAdd).disabled(desk.busy)
                    }
                    if expanded {
                        if desk.book.sources.isEmpty {
                            navigation("plus","Add sources") { desk.fly = .add }.disabled(desk.busy)
                        }
                        ForEach(desk.book.sources) { source in sourceRow(source) }
                    }
                    section("Saved",isOpen:$showSaved) {
                        IconButton("plus","New note") { desk.show(.note(nil)) }
                    }
                    if showSaved {
                        ForEach(desk.book.outputs.prefix(8)) { item in
                            Button { desk.show(.output(item.id)) } label: {
                                HStack(spacing:6) {
                                    Text(item.title).lineLimit(1)
                                    Spacer(minLength:0)
                                    Image(systemName:item.format.symbol).font(.system(size:13))
                                        .foregroundStyle(Color.faint).frame(width:28)
                                }.padding(.leading,8).padding(.trailing,10).frame(height:Rail.row)
                            }.buttonStyle(HoverStyle()).selectedRow(desk.panel?.id == item.id.uuidString)
                                .help(item.title + " · " + item.format.rawValue)
                        }
                        if desk.book.outputs.count > 8 {
                            navigation("ellipsis","View all") {
                                desk.panel = nil; desk.large = false; desk.showStudio = true; desk.studioNotes = true
                            }
                        }
                        if desk.book.outputs.isEmpty { navigation("note.text","Write a note") { desk.show(.note(nil)) } }
                    }
                    if let threads = desk.book.history, !threads.isEmpty {
                        Text("Chats").font(Rail.section).foregroundStyle(Color.faint)
                            .padding(.leading,8).frame(height:Rail.row).padding(.top,16)
                        ForEach(threads) { thread in
                            Button {
                                desk.panel = nil; desk.large = false; desk.resume(thread)
                            } label: {
                                Text(thread.title).lineLimit(1).padding(.horizontal,8)
                                    .frame(maxWidth:.infinity,alignment:.leading).frame(height:Rail.row)
                            }.buttonStyle(HoverStyle()).disabled(desk.busy).help(thread.title)
                        }
                    }
                }.padding(.bottom,14)
            }.scrollIndicators(.automatic)
            if case .downloading = desk.engine.activity {
                navigation("arrow.down.circle","Downloading model " + (desk.engine.progress?.formatted(.percent.precision(.fractionLength(0))) ?? "")) {
                    desk.settings(.models)
                }
            }
            if case .failed = desk.engine.activity {
                navigation("exclamationmark.circle","Download failed") { desk.settings(.models) }
            }
            navigation("gearshape","Settings") { desk.settings() }.help("Settings  ⌘,")
                .foregroundStyle(Color.faint).padding(.top,6).padding(.bottom,9)
        }.font(Rail.label).tracking(0.22).foregroundStyle(Color.navigation).padding(.horizontal,10)
        .onChange(of:desk.book.id) { expanded = true; showSaved = true; hover = nil }
        .onChange(of:desk.book.sources.count) { expanded = true }
        .onChange(of:desk.book.outputs.count) { showSaved = true }
    }

    private func navigation(_ symbol: String,_ title: String,action: @escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(spacing:8) {
                Image(systemName:symbol).font(.system(size:14)).frame(width:18)
                Text(title).lineLimit(1)
                Spacer(minLength:0)
            }.padding(.horizontal,8).frame(height:Rail.row)
        }.buttonStyle(HoverStyle())
    }

    private func sourceRow(_ source: Source) -> some View {
        let active = desk.panel?.id == source.id.uuidString
        let over = hover == source.id || desk.fly == .row(source.id)
        return HStack(spacing:0) {
            Button { desk.show(.source(source.id)) } label: {
                Text(source.title).lineLimit(1).foregroundStyle(source.selected ? Color.navigation:Color.faint)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .padding(.leading,8).padding(.trailing,over ? 31:6)
                    .frame(height:Rail.row).contentShape(Rectangle())
            }.buttonStyle(.plain).help(source.title + " · " + source.kind)
                .overlay(alignment:.trailing) {
                    if over {
                        IconButton("ellipsis","Source actions") { desk.openFly(.row(source.id)) }
                    }
                }
                .accessibilityAction(named:"Source actions") { desk.openFly(.row(source.id)) }
            Button { desk.toggle(source) } label: {
                Image(systemName:source.selected ? "checkmark":"circle")
                    .font(.system(size:12,weight:.medium)).foregroundStyle(over ? Color.ink:Color.faint)
                    .frame(width:28,height:Rail.row).contentShape(Rectangle())
            }.buttonStyle(HoverStyle()).padding(.trailing,10)
                .accessibilityLabel((source.selected ? "Exclude ":"Include ") + source.title)
                .accessibilityValue(source.selected ? "Included":"Excluded")
                .help(source.selected ? "Exclude from answers":"Include in answers")
        }.selectedRow(active)
            .background(Color.ink.opacity(over && !active ? 0.055:0),in:.rect(cornerRadius:8))
            .onHover { inside in if inside { hover = source.id } else if hover == source.id { hover = nil } }
            .trigger(.row(source.id))
            .secondaryClick { desk.openFly(.row(source.id)) }
    }

    private func section<Content: View>(_ label: String,isOpen: Binding<Bool>,@ViewBuilder controls: () -> Content) -> some View {
        HStack(spacing:3) {
            Button { isOpen.wrappedValue.toggle() } label: {
                HStack(spacing:6) {
                    Text(label).font(Rail.section)
                    if !isOpen.wrappedValue { Image(systemName:"chevron.right").font(.caption2) }
                    Spacer()
                }.foregroundStyle(Color.faint).frame(height:Rail.row).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityValue(isOpen.wrappedValue ? "Expanded":"Collapsed")
            controls()
        }.padding(.leading,8).padding(.trailing,10).padding(.top,17)
    }
}
