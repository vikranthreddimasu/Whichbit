import SwiftUI

struct ActivityStrip: View {
    let desk: Desk
    @State private var details = false
    var body: some View {
        if desk.busy || desk.imports != nil || desk.completedTask != nil {
            VStack(spacing:0) {
                Rule()
                if let row = desk.destination, let id = desk.requestID {
                    HStack(spacing:10) {
                        ProgressView().controlSize(.small)
                        Text(desk.activeFormat?.rawValue ?? "Answer").font(.heading)
                        Text(desk.taskTitle).lineLimit(1).truncationMode(.middle)
                        Text(desk.activity).muted().lineLimit(1).layoutPriority(1)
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
                            Text("\(session.rows.count-session.added) skipped or unsuccessful").muted()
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
                    }
                }
            }.frame(height:min(310,CGFloat(session.rows.count)*64))
            let failed = session.rows.filter { $0.failure != nil || $0.stopped }
            if !failed.isEmpty && !desk.importing {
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
