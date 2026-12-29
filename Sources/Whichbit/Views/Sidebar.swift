import SwiftUI

struct NotebookSidebar: View {
    let desk: Desk
    @Environment(\.accessibilityReduceMotion) private var reduced
    private struct ChatRow: Identifiable {
        let id: ChatRowID
        let chat: NotebookSummary.Chat
    }

    private var notebooks: [NotebookSummary] {
        desk.catalog.sorted {
            if ($0.pinned == true) != ($1.pinned == true) { return $0.pinned == true }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:4) {
                IconButton("sidebar.left","Hide sidebar  ⌘1",tint:.faint) { desk.showSidebar = false }
                Spacer(minLength:0)
                IconButton("chevron.left","Back  ⌘[",tint:.faint) { desk.navigate(.back) }.disabled(!desk.canNavigate(.back))
                IconButton("chevron.right","Forward  ⌘]",tint:.faint) { desk.navigate(.forward) }.disabled(!desk.canNavigate(.forward))
            }.padding(.leading,desk.isFullScreen ? 2 : WindowMetrics.controlsInset - 23).frame(height:WindowMetrics.header).background(WindowDragGestureView())
            HStack {
                Text("Whichbit").font(.system(size:20,weight:.semibold)).tracking(-0.25)
                Spacer()
                IconButton("books.vertical","Open library  ⌘O") { desk.openLibrary() }.disabled(desk.navigationBlocked)
            }.padding(.leading,8).padding(.trailing,4).frame(height:48).padding(.bottom,10)
            SideRow(symbol:"square.and.pencil",name:"New chat") { desk.startChat() }.help("New chat  ⌘T").disabled(desk.navigationBlocked)
            SideRow(symbol:"magnifyingglass",name:"Search") { desk.fly = .search }.help("Search  ⌘K")
            HStack {
                Text("Notebooks").font(.workspace(14.5)).foregroundStyle(Color.faint)
                Spacer()
                IconButton("plus","New notebook  ⌘N") { desk.fly = .create }.disabled(desk.navigationBlocked)
            }.padding(.leading,8).padding(.trailing,4).frame(height:34).padding(.top,16)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing:2) {
                        ForEach(notebooks) { book in
                            SidebarHover { notebookRow(book,over:$0) }.id(book.id)
                            if desk.expandedNotebooks.contains(book.id) { conversations(book) }
                        }
                    }.padding(.bottom,12)
                }
                .onChange(of:desk.book.id,initial:true) { _, id in
                    desk.expandedNotebooks.insert(id)
                    proxy.scrollTo(id)
                }
                .onChange(of:desk.book.chatID) { _,_ in
                    desk.expandedNotebooks.insert(desk.book.id)
                    proxy.scrollTo(ChatRowID(notebook:desk.book.id,chat:desk.book.chatID))
                }
            }
            if case .downloading = desk.engine.activity {
                SideRow(symbol:"arrow.down.circle",name:"Downloading model",key:desk.engine.progress?.formatted(.percent.precision(.fractionLength(0))) ?? "") { desk.settings(.models) }
            }
            if case .failed = desk.engine.activity {
                SideRow(symbol:"exclamationmark.circle",name:"Download failed") { desk.settings(.models) }
            }
            SideRow(symbol:"gearshape",name:"Settings") { desk.settings() }.help("Settings  ⌘,").padding(.vertical,9)
        }.foregroundStyle(Color.navigation).padding(.horizontal,9)
    }

    private func notebookRow(_ book: NotebookSummary,over: Bool) -> some View {
        let active = book.id == desk.book.id
        let open = desk.expandedNotebooks.contains(book.id)
        let selected = active && !open
        let disclosure = open ? "Collapse" : "Expand"
        return HStack(spacing:0) {
            Button {
                setExpanded(!open,book.id)
            } label: {
                ZStack {
                    Image(systemName:"folder")
                        .font(.system(size:14)).foregroundStyle(open ? Color.navigation : Color.muted).opacity(over ? 0:1)
                    Image(systemName:"chevron.right").font(.system(size:11,weight:.semibold))
                        .rotationEffect(.degrees(open ? 90:0)).opacity(over ? 1:0)
                }.foregroundStyle(Color.muted).frame(width:28,height:28)
                    .animation(reduced ? nil : .easeOut(duration:0.1),value:over)
            }.buttonStyle(HoverStyle(corner:6))
                .accessibilityLabel(disclosure + " " + book.title)
                .accessibilityValue(open ? "Expanded":"Collapsed")
                .help(disclosure + " chats")
            Button {
                desk.openNotebook(book)
                setExpanded(true,book.id)
            } label: {
                Text(book.title).font(.workspace(15)).foregroundStyle(active ? Color.ink : Color.navigation)
                    .lineLimit(1).truncationMode(.tail).padding(.leading,4)
                    .frame(maxWidth:.infinity,alignment:.leading).frame(height:32)
            }.buttonStyle(RowPressStyle()).disabled(desk.navigationBlocked).help(book.title)
                .accessibilityAddTraits(active ? .isSelected:[])
                .onKeyPress(.leftArrow) { setExpanded(false,book.id); return .handled }
                .onKeyPress(.rightArrow) { setExpanded(true,book.id); return .handled }
            RowAccessory(pinned:book.pinned == true,visible:over,symbol:"square.and.pencil",title:"New chat in " + book.title) {
                desk.openNotebook(book) { desk.startChat() }
                setExpanded(true,book.id)
            }.disabled(desk.navigationBlocked)
        }.padding(.leading,3).padding(.trailing,4)
            .navigationRow(selected:selected,hovered:over)
    }

    private func setExpanded(_ open: Bool,_ id: UUID) {
        withAnimation(reduced ? nil : .easeOut(duration:0.15)) {
            if open { desk.expandedNotebooks.insert(id) }
            else { desk.expandedNotebooks.remove(id) }
        }
    }

    @ViewBuilder private func conversations(_ book: NotebookSummary) -> some View {
        let all = desk.expandedLists.contains(book.id)
        let chats = book.chats
        let visible = all ? chats : chats.enumerated().compactMap { i, chat in
            i < 5 || chat.pinned == true || chat.id == book.chatID ? chat : nil
        }
        ForEach(visible.map { ChatRow(id:ChatRowID(notebook:book.id,chat:$0.id),chat:$0) }) { item in
            SidebarHover { conversation(item,hovered:$0) }.id(item.id)
        }
        if all || visible.count < chats.count {
            Button {
                withAnimation(reduced ? nil : .easeOut(duration:0.15)) {
                    if all { desk.expandedLists.remove(book.id) } else { desk.expandedLists.insert(book.id) }
                }
            } label: {
                Text(all ? "Show fewer" : "Show all (\(chats.count))").muted()
                    .padding(.horizontal,10).frame(height:30)
            }.buttonStyle(HoverStyle()).frame(maxWidth:.infinity,alignment:.leading).padding(.leading,25)
        }
    }

    private func conversation(_ item: ChatRow,hovered: Bool) -> some View {
        let row = item.id
        let chat = item.chat
        let selected = desk.book.id == row.notebook && row.chat == desk.book.chatID
        let over = hovered || desk.fly == .chat(row)
        return HStack(spacing:0) {
            Button {
                if !selected {
                    if let target = desk.others.first(where:{ $0.id == row.notebook }) {
                        desk.openNotebook(target) { desk.openChat(row.chat,in:row.notebook) }
                    } else { desk.openChat(row.chat,in:row.notebook) }
                }
                desk.focusRequest += 1
            } label: {
                Text(chat.title).lineLimit(1).truncationMode(.tail).font(.workspace(15))
                    .foregroundStyle(selected ? Color.ink : Color.navigation)
                    .padding(.leading,35).frame(maxWidth:.infinity,alignment:.leading).frame(height:32)
            }.buttonStyle(RowPressStyle()).help(chat.title)
                .accessibilityAddTraits(selected ? .isSelected:[])
                .accessibilityValue(chat.pinned == true ? "Pinned":"")
                .accessibilityAction(named:"Chat actions") { desk.openFly(.chat(row)) }
                .onKeyPress(.leftArrow) { setExpanded(false,row.notebook); return .handled }
            RowAccessory(pinned:chat.pinned == true,visible:over,symbol:"ellipsis",title:"Actions for " + chat.title) {
                desk.openFly(.chat(row))
            }.disabled(desk.busy)
        }.padding(.trailing,4).navigationRow(selected:selected,hovered:over)
            .disabled(desk.navigationBlocked)
            .secondaryClick { if !desk.busy { desk.openFly(.chat(row)) } }
            .trigger(.chat(row))
    }
}

// Keep pointer changes local so moving across rows doesn't rebuild the catalog.
private struct SidebarHover<Content: View>: View {
    @State private var hovered = false
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        content(hovered)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .onDisappear { hovered = false }
    }
}
