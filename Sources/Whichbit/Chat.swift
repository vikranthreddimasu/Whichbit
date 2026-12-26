import SwiftUI

private enum ChatLayout {
    static let width: CGFloat = 810
    static let gutter: CGFloat = 24
    static let textInset: CGFloat = 16
}

private extension View {
    func chatColumn() -> some View {
        frame(maxWidth:ChatLayout.width).padding(.horizontal,ChatLayout.gutter)
    }
}

struct Conversation: View {
    @Bindable var desk: Desk
    let windowHeight: CGFloat
    @FocusState private var focused: Bool
    @AppStorage("readingSize") private var readingSize = "Default"
    @AppStorage("showSuggestions") private var showSuggestions = true
    var book: Notebook { desk.book }
    var empty: Bool { book.turns.isEmpty && desk.pending.isEmpty }
    var body: some View {
        VStack(spacing:0) {
            if empty { welcome }
            else { chatLog }
            if !empty || (desk.error == nil && desk.savingError == nil) { progress }
            VStack(spacing:-12) {
                contextBar.padding(.horizontal,14)
                composer
            }.chatColumn().padding(.top,12).padding(.bottom,18)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .onChange(of:desk.fly == nil) { _,closed in if !closed { desk.jump = nil } }
        .onChange(of:desk.focusRequest) { focused = true }
    }

    private var welcome: some View {
        GeometryReader { area in
            let compact = area.size.width < 600 || area.size.height < 370
            let size: CGFloat = compact ? 25 : 30
            VStack(spacing:compact ? 18:32) {
                if area.size.height > 180 {
                    WhichbitMark().stroke(Color.watermark,style:StrokeStyle(lineWidth:compact ? 2.3:3,lineCap:.round,lineJoin:.round))
                        .frame(width:compact ? 40:52,height:compact ? 40:52)
                        .accessibilityHidden(true)
                }
                if area.size.height > 94 {
                    Group {
                        if book.selected.isEmpty {
                            Text(book.sources.isEmpty ? "Add your first source" : "Choose sources to explore")
                        } else {
                            ViewThatFits(in:.horizontal) {
                                HStack(spacing:size * 0.26) {
                                    Text("What should we explore in")
                                    Button { desk.openFly(.welcomeBooks) } label: {
                                        Text(book.title + "?")
                                            .overlay(alignment:.bottom) {
                                                Canvas { context, size in
                                                    var line = Path()
                                                    line.move(to:CGPoint(x:0,y:0.5))
                                                    line.addLine(to:CGPoint(x:size.width,y:0.5))
                                                    context.stroke(line,with:.color(.faint),
                                                        style:StrokeStyle(lineWidth:0.8,lineCap:.round,dash:[0.4,1.8]))
                                                }.frame(height:1).allowsHitTesting(false)
                                            }
                                    }.buttonStyle(.plain).help("Switch notebooks")
                                        .accessibilityLabel("Switch notebooks, " + book.title)
                                        .trigger(.welcomeBooks).disabled(desk.busy)
                                }.fixedSize()
                                Text("What would you like to explore?")
                            }
                        }
                    }.font(.workspace(size)).tracking(0.22)
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
                }
                if book.sources.isEmpty {
                    HStack(spacing:6) {
                        Action("Files","paperclip",.quiet) { desk.chooseFiles() }
                        Action("Link","globe",.quiet) { desk.showLinkEntry() }
                        Action("Paste","doc.on.clipboard",.quiet) { desk.show(.paste) }
                    }.disabled(desk.busy)
                } else if book.selected.isEmpty {
                    Action("Select all sources","checkmark.circle") { desk.select(nil) }
                }
            }.padding(.horizontal,16).frame(width:area.size.width,height:area.size.height)
                .offset(y:-min(10,max(0,(area.size.height-380)*0.025)))
        }
    }

    private var contextBar: some View {
        HStack(spacing:12) {
            Button { desk.openFly(.books) } label: {
                HStack(spacing:7) {
                    Image(systemName:"book.closed")
                    Text(book.title).lineLimit(1).truncationMode(.middle)
                }.padding(.horizontal,7).frame(height:30)
            }.buttonStyle(HoverStyle()).trigger(.books).disabled(desk.busy)
                .help(book.example ? "Switch notebooks · Fictional field study" : "Switch notebooks")
            Button { desk.openFly(.scope) } label: {
                HStack(spacing:7) {
                    Image(systemName:"doc.on.doc")
                    Text(verbatim:scopeLabel)
                }.padding(.horizontal,7).frame(height:30).fixedSize()
            }.buttonStyle(HoverStyle()).trigger(.scope).help("Choose sources for answers")
            IconButton("ellipsis","Notebook actions") { desk.openFly(.actions) }.trigger(.actions)
            Spacer(minLength:0)
        }.padding(.horizontal,10).frame(height:44).padding(.bottom,12)
            .font(.workspace(14.5)).tracking(0.2).foregroundStyle(Color.ink)
            .background(Color.contextBar,in:.rect(cornerRadius:18))
    }

    private var scopeLabel: String {
        let n = book.selected.count
        if n != book.sources.count { return "\(n) of \(book.sources.count) sources" }
        return n == 1 ? "1 source" : "\(n) sources"
    }

    @ViewBuilder var progress: some View {
        if desk.busy && !(desk.activeFormat != nil && desk.panel?.id == desk.activeFormat?.rawValue) {
            HStack {
                ProgressView().controlSize(.small).tint(Color.muted)
                Text(desk.activity).lineLimit(1).foregroundStyle(Color.muted)
                Spacer()
                Text("⌘. to stop").muted().fixedSize()
            }.padding(.horizontal,ChatLayout.textInset).chatColumn().padding(.vertical,10)
        }
    }
    var chatLog: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:23) {
                    ForEach(book.turns) { turn in
                        bubble(turn.question).id(turn.id)
                        Answer(desk:desk,turn:turn)
                    }
                    if !desk.pending.isEmpty {
                        bubble(desk.pending)
                        if !desk.streaming.isEmpty { Text(desk.streaming).font(.reading(readingSize)).lineSpacing(5).textSelection(.enabled) }
                    }
                    Color.clear.frame(height:1).id("end")
                }.padding(.top,22).padding(.horizontal,ChatLayout.textInset).chatColumn().frame(maxWidth:.infinity)
            }
            .onChange(of:desk.jump,initial:true) { _,id in
                if let id { proxy.scrollTo(id,anchor:.top) }
                else if desk.jump == nil && !book.turns.isEmpty && desk.pending.isEmpty { proxy.scrollTo("end",anchor:.bottom) }
            }
            .onChange(of:desk.streaming) { _,_ in proxy.scrollTo("end",anchor:.bottom) }
            .onChange(of:book.turns.last?.id) { _,_ in proxy.scrollTo("end",anchor:.bottom) }
            .onChange(of:desk.pending) { _,_ in proxy.scrollTo("end",anchor:.bottom) }
        }
    }
    func bubble(_ text: String) -> some View {
        HStack {
            Spacer(minLength:45)
            Text(text).font(.reading(readingSize)).lineSpacing(4).textSelection(.enabled).padding(.horizontal,16).padding(.vertical,11)
                .background(Color.wash,in:.rect(cornerRadius:18))
        }
    }
    var composer: some View {
        VStack(spacing:20 + min(9,max(0,(windowHeight - 700) / 22))) {
            TextField("Ask about your sources",text:$desk.question,prompt:Text(""),axis:.vertical)
                .accessibilityLabel("Ask about your sources").font(.workspace(15.5)).lineLimit(1...6).textFieldStyle(.plain).focused($focused)
                .overlay(alignment:.topLeading) {
                    if desk.question.isEmpty {
                        Text(book.sources.isEmpty ? "Add sources to start asking questions" : "Ask about your sources…")
                            .font(.workspace(15.5)).foregroundStyle(Color.fieldHint).padding(.leading,1)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }.padding(.horizontal,4).padding(.top,6).frame(minHeight:28)
                .onSubmit { send() }
                .onKeyPress(.upArrow) {
                    guard desk.question.isEmpty,let last = book.turns.last else { return .ignored }
                    desk.question = last.question; return .handled
                }
                .onKeyPress(.return,phases:.down) { press in
                    if press.modifiers.contains(.shift) { return .ignored }
                    send(); return .handled
                }
            HStack(spacing:6) {
                Button { desk.openFly(.composerAdd) } label: {
                    Image(systemName:"plus").font(.system(size:16)).frame(width:30,height:30)
                }.buttonStyle(HoverStyle(corner:15)).trigger(.composerAdd).disabled(desk.busy)
                    .help("Add sources  ⌘I").accessibilityLabel("Add sources")
                if showSuggestions && !book.selected.isEmpty && desk.question.isEmpty {
                    Button { desk.openFly(.suggestions) } label: {
                        HStack(spacing:5) {
                            Text("Suggestions").lineLimit(1)
                            Image(systemName:"chevron.down").font(.system(size:10))
                        }.foregroundStyle(Color.muted).padding(.horizontal,6).frame(height:30)
                    }.buttonStyle(HoverStyle()).trigger(.suggestions).disabled(desk.busy)
                }
                Spacer(minLength:2)
                if desk.engine.ready {
                    Button { desk.openFly(.models) } label: {
                        HStack(spacing:5) {
                            Image(systemName:"cpu").font(.system(size:13)).accessibilityHidden(true)
                            Text(desk.engine.displayName).lineLimit(1).truncationMode(.middle)
                            Image(systemName:"chevron.down").font(.system(size:9,weight:.medium))
                        }.foregroundStyle(Color.ink).padding(.horizontal,7).frame(height:30)
                    }.selectedRow(desk.fly == .models).buttonStyle(HoverStyle()).trigger(.models).disabled(desk.busy).help("Choose a local model")
                } else {
                    Button(desk.engine.checking ? "Connecting…" : desk.engine.transfer != nil ? "View progress" : "Set up model") { desk.settings(.models) }.buttonStyle(.plain).foregroundStyle(Color.muted).disabled(desk.engine.checking)
                }
                Button { if desk.busy { desk.job?.cancel() } else { send() } } label: {
                    Image(systemName:desk.busy ? "stop.fill":"arrow.up").font(.system(size:desk.busy ? 11:16,weight:.semibold))
                        .foregroundStyle(Color.paper).frame(width:31,height:31)
                        .background(canSend || desk.busy ? Color.ink:Color.idleSend,in:Circle())
                }.buttonStyle(SendStyle()).disabled((!desk.busy && !canSend) || desk.fly != nil)
                    .accessibilityLabel(desk.busy ? "Stop":"Send question").padding(.leading,5)
            }.font(.workspace(14.5)).tracking(0.15)
        }.padding(10).background {
            RoundedRectangle(cornerRadius:23).fill(Color.composer)
                .onTapGesture { focused = true }
                .shadow(color:.black.opacity(0.055),radius:9,y:3)
                .shadow(color:.black.opacity(0.04),radius:2,y:1)
        }.overlay(RoundedRectangle(cornerRadius:23).strokeBorder(focused ? Color.muted.opacity(0.33):Color.fieldLine).allowsHitTesting(false))
    }
    var canSend: Bool { !desk.question.trimmed.isEmpty && !book.selected.isEmpty }
    func send() { if !desk.busy && desk.fly == nil && canSend { desk.generate(focus:desk.question) } }
}

private struct SendStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(enabled && configuration.isPressed ? 0.72 : 1)
    }
}

// The three turning pages from the application icon, without the Dock tile.
struct WhichbitMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func point(_ x: CGFloat,_ y: CGFloat) -> CGPoint {
            CGPoint(x:rect.minX + rect.width*x/54,y:rect.minY + rect.height*y/54)
        }
        // A single binding with three page edges, drawn as a small line mark.
        path.move(to:point(3,47))
        path.addLine(to:point(3,16))
        path.addQuadCurve(to:point(8,9),control:point(3,11))
        path.addQuadCurve(to:point(23,3),control:point(15,5))
        path.addQuadCurve(to:point(27,6),control:point(27,2))
        path.addLine(to:point(27,20))
        path.move(to:point(3,47))
        path.addQuadCurve(to:point(43,13),control:point(17,22))
        path.addQuadCurve(to:point(47,17),control:point(48,11))
        path.addLine(to:point(43,33))
        path.move(to:point(3,47))
        path.addQuadCurve(to:point(48,32),control:point(24,32))
        path.addQuadCurve(to:point(51,36),control:point(52,32))
        path.addLine(to:point(47,47))
        path.addQuadCurve(to:point(41,51),control:point(46,51))
        path.addLine(to:point(8,51))
        path.addQuadCurve(to:point(3,47),control:point(3,51))
        return path
    }
}

extension References {
    static func format(_ body: String,count: Int,selected: Int? = nil) -> AttributedString {
        let text = body.replacing(/\[(\d+)\]/) { match in
            guard let n = Int(match.1), n > 0, n <= count else { return String(match.0) }
            return "[\u{2009}\(n)\u{2009}](folio://ref/\(n))"
        }
        var result = (try? AttributedString(markdown:text,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(body)
        for run in result.runs where run.link?.scheme == "folio" {
            let active = run.link?.lastPathComponent == selected.map(String.init)
            result[run.range].font = Font.system(size:12,weight:.semibold)
            result[run.range].foregroundColor = active ? Color.paper : Color.emphasis
            result[run.range].backgroundColor = active ? Color.ink : Color.track
        }
        return result
    }
}

struct Answer: View {
    let desk: Desk
    let turn: Turn
    @AppStorage("readingSize") private var readingSize = "Default"
    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            HStack(spacing:6) { Image(systemName:"cpu"); Text(turn.model) }.font(.captionUI).foregroundStyle(Color.muted)
            Text(References.format(turn.answer,count:turn.evidence.count,selected:desk.activeCitation(for:turn.id))).tint(Color.emphasis).font(.reading(readingSize)).lineSpacing(5).textSelection(.enabled)
                .environment(\.openURL,OpenURLAction { url in
                    guard url.scheme == "folio", let n = Int(url.lastPathComponent), n > 0, n <= turn.evidence.count else { return .discarded }
                    desk.show(.passages(turn.evidence,n,turn.id)); return .handled
                })
            if turn.cited.isEmpty { Text("No valid citations. Verify this answer against the retrieved passages.").font(.caption).foregroundStyle(.orange) }
            HStack {
                Button { desk.show(.passages(turn.evidence,turn.cited.first ?? 1,turn.id)) } label: {
                    Label("Passages (\(turn.evidence.count))",systemImage:"text.quote")
                        .padding(.horizontal,6).frame(height:28)
                }.buttonStyle(HoverStyle()).font(.small)
                Spacer()
                Button { desk.show(.note(turn)) } label: {
                    Label("Save to notes",systemImage:"bookmark").padding(.horizontal,6).frame(height:28)
                }.buttonStyle(HoverStyle()).font(.small).help("Save to notes")
                IconButton("doc.on.doc","Copy with sources") { desk.copy(References.markdown(turn.answer,turn.evidence)) }
                IconButton("arrow.clockwise","Ask again") { desk.generate(focus:turn.question) }.disabled(desk.busy)
            }.foregroundStyle(Color.muted)
        }
    }
}
