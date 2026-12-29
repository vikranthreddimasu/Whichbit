import SwiftUI

struct ActivityStrip: View {
    let desk: Desk
    @State private var details = false
    var body: some View {
        let unfinished = desk.journal.state.unfinished?[desk.book.id] ?? []
        if (desk.setupReturn != nil && desk.engine.ready) || !unfinished.isEmpty || desk.busy || desk.imports != nil || desk.completedTask != nil {
            VStack(spacing:0) {
                Rule()
                if let intent = desk.setupReturn, desk.engine.ready {
                    HStack {
                        Text("Model ready").font(.heading)
                        Spacer()
                        Action("Return to " + (intent.format?.rawValue ?? (intent.source == nil ? "chat":"source"))) {
                            desk.returnFromSetup()
                        }.disabled(intent.row.notebook != desk.book.id)
                        IconButton("xmark","Dismiss model reminder") { desk.setupReturn = nil }
                    }.padding(.horizontal,16).frame(height:42)
                }
                if !unfinished.isEmpty && !desk.importing {
                    HStack {
                        Text("Interrupted import · \(unfinished.count) files").help(unfinished.map(\.lastPathComponent).joined(separator:"\n"))
                        Spacer()
                        Action("Retry import") { desk.files(unfinished) }
                        Action("Discard") { desk.journal.state.unfinished?[desk.book.id] = nil }
                    }.padding(.horizontal,16).frame(height:42)
                }
                if let row = desk.destination, let id = desk.requestID {
                    HStack(spacing:10) {
                        ProgressView().controlSize(.small)
                        Text(desk.activeFormat?.rawValue ?? "Answer").font(.heading)
                        Text(desk.taskTitle).lineLimit(1).truncationMode(.middle)
                        TimelineView(.periodic(from:.now,by:1)) { tick in
                            let idle = Int(tick.date.timeIntervalSince(desk.lastProgress))
                            Text(idle >= 12 ? "No update for \(idle)s · " + desk.activity : desk.activity)
                                .muted().lineLimit(1).help(desk.activity)
                        }.layoutPriority(1)
                        Spacer()
                        Text(desk.startedAt,style:.timer).monospacedDigit().muted().frame(width:64)
                        if !desk.showingJob || desk.page != .notebook || desk.large || desk.activeFormat != nil && desk.panel?.id != desk.activeFormat?.rawValue {
                            Action("Go to task") { desk.reveal(row) }
                        }
                        Action("Stop " + (desk.activeFormat?.rawValue ?? "answer")) {
                            if desk.requestID == id { desk.job?.cancel() }
                        }
                    }.padding(.horizontal,16).frame(height:42)
                }
                if let session = desk.imports {
                    HStack(spacing:10) {
                        if desk.importing { ProgressView().controlSize(.small) }
                        Text(session.title).font(.heading).lineLimit(1)
                        Text("\(session.added) added · \(session.remaining) pending").muted()
                        if let row = session.rows.first(where:{ $0.pending }) {
                            Text(row.stage + " · " + row.title).lineLimit(1).truncationMode(.middle)
                        } else {
                            Text(session.rows.contains { !$0.warnings.isEmpty } ? "Check page coverage" : "\(session.rows.count-session.added) skipped or unsuccessful").muted()
                        }
                        Spacer()
                        Button("Details") { details.toggle() }
                            .popover(isPresented:$details) { ImportDetails(desk:desk,session:session) }
                        if desk.importing { Action("Stop import") { session.cancel() } }
                        else { IconButton("xmark","Dismiss import report") { desk.imports = nil } }
                    }.id(session.notebook).padding(.horizontal,16).frame(height:42)
                }
                if let result = desk.completedTask {
                    HStack {
                        Text(result.title).lineLimit(1)
                        Spacer()
                        Action("Open") { desk.completedTask = nil; desk.reveal(result.row,output:result.output) }
                        IconButton("xmark","Dismiss task") { desk.completedTask = nil }
                    }.padding(.horizontal,16).frame(height:42)
                }
            }.background(Color.soft)
        }
    }
}

private struct ImportDetails: View {
    let desk: Desk
    let session: ImportSession
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Adding to " + session.title).font(.heading)
            ScrollView {
                LazyVStack(spacing:12) {
                    ForEach(session.rows.indices,id:\.self) { i in
                        let row = session.rows[i]
                        HStack {
                            VStack(alignment:.leading,spacing:3) {
                                Text(row.title).lineLimit(1).truncationMode(.middle)
                                Text(row.failure ?? (row.stopped ? "Stopped" : row.ready != nil ? "Ready" : row.duplicate != nil ? "Already added" : row.stage)).muted()
                            }
                            Spacer()
                            if row.pending { Action("Stop") { session.stop(i) } }
                            if let id = row.duplicate ?? row.ready {
                                Action(row.ready == nil ? "Open existing":"Open") {
                                    dismiss()
                                    if let target = desk.catalog.first(where:{ $0.id == session.notebook }) {
                                        desk.openNotebook(target) { desk.show(.source(id)) }
                                    }
                                }
                            }
                        }
                        if row.pending, let page = row.preview {
                            VStack(alignment:.leading,spacing:6) {
                                Text("Preview · Page \(page.number) · Available to chat when complete").font(.captionUI)
                                Text(verbatim:page.excerpt).lineLimit(6).textSelection(.enabled)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }
                        if !row.warnings.isEmpty { Text(row.warnings).foregroundStyle(Color.danger).textSelection(.enabled) }
                    }
                }
            }.frame(height:session.rows.count == 1 && session.rows.first?.preview == nil ? 110 : 280)
            let failed = session.rows.filter { $0.failure != nil || $0.stopped }
            if !failed.isEmpty && !desk.importing {
                if desk.book.id == session.notebook {
                    HStack {
                        Action("Choose replacement…") { dismiss(); desk.chooseFiles() }
                        Action("Paste text") { dismiss(); desk.show(.paste) }
                    }
                }
                Action("Retry unfinished files") {
                    dismiss()
                    if let target = desk.catalog.first(where:{ $0.id == session.notebook }) {
                        desk.openNotebook(target) { desk.files(failed.map(\.url)) }
                    }
                }
            }
        }.padding(16).frame(width:400)
    }
}

struct InterruptedAnswer: View {
    let desk: Desk
    let item: InterruptedRequest
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Label(item.reason + " · " + (item.format?.rawValue ?? "Incomplete answer"),systemImage:"pause.circle").font(.heading)
            Text(item.prompt).textSelection(.enabled)
            if !item.partial.isEmpty {
                Text(References.format(item.partial,count:0)).lineSpacing(5).textSelection(.enabled)
                    .environment(\.openURL,OpenURLAction { _ in .discarded })
            }
            HStack {
                Action("Retry") { desk.retryRequest(item) }.disabled(desk.busy)
                Action("Copy") { _ = desk.copy(item.partial.isEmpty ? item.prompt:item.partial) }
                Action("Discard",nil,.quiet) { desk.discard(item) }
            }
        }.padding(14).frame(maxWidth:.infinity,alignment:.leading).box(.soft)
    }
}
