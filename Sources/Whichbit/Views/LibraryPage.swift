import SwiftUI

struct LibraryPage: View {
    let desk: Desk
    @State private var query = ""
    var results: [Notebook] { ([desk.book]+desk.others).filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) } }
    var body: some View {
        VStack(spacing:0) {
            HStack {
                IconButton("arrow.left","Back to notebook") { desk.back() }
                Text("Library").font(.heading)
                Spacer()
                IconButton("gearshape","Settings") { desk.settings() }
            }.padding(.leading,desk.isFullScreen ? WindowMetrics.leading : WindowMetrics.controlsInset).padding(.trailing,16).frame(height:WindowMetrics.header).background(WindowDragGestureView())
            ScrollView {
                VStack(alignment:.leading,spacing:21) {
                    HStack(spacing:10) {
                        Text("Notebooks").pageHeading()
                        Spacer()
                        Action("Restore","arrow.down.doc") { desk.restore() }
                        Action("New notebook","plus",.primary) { desk.fly = .create }
                    }
                    Entry(prompt:"Search notebooks",text:$query,icon:"magnifyingglass")
                    if results.isEmpty { EmptyLabel(icon:"books.vertical",title:"No notebooks found",detail:"Try a different title or create a notebook.") }
                    else {
                        LazyVStack(spacing:2) {
                            ForEach(results) { book in
                                Button { desk.switchTo(book) } label: {
                                    HStack(spacing:14) {
                                        Image(systemName:book.pinned == true ? "pin.fill":"folder").font(.system(size:17)).foregroundStyle(Color.muted).frame(width:26)
                                        VStack(alignment:.leading,spacing:5) {
                                            Text(book.title).font(.heading).lineLimit(1)
                                            let count = (book.history?.count ?? 0) + (book.currentChat.isBlank ? 0 : 1)
                                            Text("\(count) " + (count == 1 ? "chat":"chats") + " · \(book.sources.count) " + (book.sources.count == 1 ? "source":"sources") + " · \(book.outputs.count) saved").muted()
                                        }
                                        Spacer()
                                        if book.id == desk.book.id { Text("Current").muted() }
                                        Text(book.modified.formatted(date:.abbreviated,time:.omitted)).muted()
                                        Image(systemName:"chevron.right").font(.caption).foregroundStyle(Color.faint)
                                    }.padding(.horizontal,11).padding(.bottom,10)
                                }.buttonStyle(HoverStyle())
                            }
                        }
                    }
                }.frame(maxWidth:740).padding(.horizontal,38).padding(.vertical,32).frame(maxWidth:.infinity)
            }
        }
    }
}
