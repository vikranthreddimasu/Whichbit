import SwiftUI

struct NotebookSidebar: View {
    let desk: Desk
    @Environment(\.accessibilityReduceMotion) private var reduced
    private struct ChatRow: Identifiable {
        let id: ChatRowID
        let chat: NotebookSummary.Chat
    }
    @State private var hoveredChat: ChatRowID?
    @State private var hover: UUID?

    private var notebooks: [NotebookSummary] {
        desk.catalog.sorted {
            if ($0.pinned == true) != ($1.pinned == true) { return $0.pinned == true }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:4) {
                if !desk.isFullScreen { Spacer(minLength:WindowMetrics.controlsInset - 12) }
                IconButton("sidebar.left","Hide sidebar  ⌘1",tint:.faint) { desk.showSidebar = false }
                if desk.isFullScreen { Spacer() }
                IconButton("chevron.left","Back  ⌘[",tint:.faint) { desk.navigate(.back) }.disabled(!desk.canNavigate(.back))
                IconButton("chevron.right","Forward  ⌘]",tint:.faint) { desk.navigate(.forward) }.disabled(!desk.canNavigate(.forward))
            }.padding(.leading,2).frame(height:WindowMetrics.header).background(WindowDragGestureView())
            HStack {
                Text("Whichbit").font(.system(size:20,weight:.semibold)).tracking(-0.55)
                Spacer()
                IconButton("books.vertical","Open library  ⌘O") { desk.openLibrary() }.disabled(desk.navigationBlocked)
            }.padding(.leading,10).padding(.trailing,4).frame(height:42).padding(.bottom,7)
            SideRow(symbol:"square.and.pencil",name:"New chat",key:"⌘T") { desk.startChat() }.disabled(desk.navigationBlocked)
            SideRow(symbol:"magnifyingglass",name:"Search",key:"⌘K") { desk.fly = .search }
            HStack {
                Text("Notebooks").font(.sectionLabel).foregroundStyle(Color.faint)
                Spacer()
                IconButton("plus","New notebook  ⌘N") { desk.fly = .create }.disabled(desk.navigationBlocked)
            }.padding(.leading,10).padding(.trailing,4).frame(height:34).padding(.top,16)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing:2) {
                        ForEach(notebooks) { book in
                            notebookRow(book).id(book.id)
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
            SideRow(symbol:"gearshape",name:"Settings",key:"⌘,") { desk.settings() }.padding(.vertical,9)
        }.foregroundStyle(Color.navigation).padding(.horizontal,10)
    }

    private func notebookRow(_ book: NotebookSummary) -> some View {
        let active = book.id == desk.book.id
        let open = desk.expandedNotebooks.contains(book.id)
        let over = hover == book.id
        let selected = active && !open
        let disclosure = open ? "Collapse" : "Expand"
        return HStack(spacing:0) {
            Button {
                setExpanded(!open,book.id)
            } label: {
                ZStack {
                    Image(systemName:open ? "folder.fill" : "folder")
                        .font(.system(size:14)).opacity(over ? 0:1)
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
                Text(book.title).font(.system(size:14,weight:active ? .semibold:.medium))
                    .lineLimit(1).truncationMode(.middle).padding(.leading,4)
                    .frame(maxWidth:.infinity,alignment:.leading).frame(height:32)
            }.buttonStyle(RowPressStyle()).disabled(desk.navigationBlocked).help(book.title)
                .accessibilityAddTraits(active ? .isSelected:[])
                .onKeyPress(.leftArrow) { setExpanded(false,book.id); return .handled }
                .onKeyPress(.rightArrow) { setExpanded(true,book.id); return .handled }
            RowAccessory(pinned:book.pinned == true,visible:over,symbol:"square.and.pencil",title:"New chat in " + book.title) {
                desk.openNotebook(book) { desk.startChat() }
                setExpanded(true,book.id)
            }.disabled(desk.navigationBlocked)
        }.padding(.leading,5.5).padding(.trailing,4)
            .navigationRow(selected:selected,hovered:over)
            .onHover { inside in if inside { hover = book.id } else if hover == book.id { hover = nil } }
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
            conversation(item).id(item.id)
        }
        if all || visible.count < chats.count {
            Button {
                withAnimation(reduced ? nil : .easeOut(duration:0.15)) {
                    if all { desk.expandedLists.remove(book.id) } else { desk.expandedLists.insert(book.id) }
                }
            } label: {
                Text(all ? "Show fewer" : "Show all (\(chats.count))").muted()
                    .padding(.horizontal,10).frame(height:30)
            }.buttonStyle(HoverStyle()).frame(maxWidth:.infinity,alignment:.leading).padding(.leading,28)
        }
    }

    private func conversation(_ item: ChatRow) -> some View {
        let row = item.id
        let chat = item.chat
        let selected = desk.book.id == row.notebook && row.chat == desk.book.chatID
        let over = hoveredChat == row || desk.fly == .chat(row)
        return HStack(spacing:0) {
            Button {
                if !selected {
                    if let target = desk.others.first(where:{ $0.id == row.notebook }) {
                        desk.openNotebook(target) { desk.openChat(row.chat,in:row.notebook) }
                    } else { desk.openChat(row.chat,in:row.notebook) }
                }
                desk.focusRequest += 1
            } label: {
                Text(chat.title).lineLimit(1).truncationMode(.middle).font(.workspace(14))
                    .foregroundStyle(selected ? Color.ink : Color.navigation)
                    .padding(.leading,10).frame(maxWidth:.infinity,alignment:.leading).frame(height:32)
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
            .onHover { inside in if inside { hoveredChat = row } else if hoveredChat == row { hoveredChat = nil } }
            .secondaryClick { if !desk.busy { desk.openFly(.chat(row)) } }
            .trigger(.chat(row)).padding(.leading,28)
    }
}
