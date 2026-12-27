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
    @State private var following = true
    @State private var browsing = false
    @State private var nearBottom = true
    var empty: Bool { book.turns.isEmpty && desk.visiblePending.isEmpty && desk.interrupted.isEmpty }
    var body: some View {
        VStack(spacing:0) {
            if empty { welcome }
            else { chatLog }
            composer.background(Color.clear.trigger(.composerAdd)).chatColumn().padding(.top,12).padding(.bottom,18)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .onChange(of:desk.fly == nil) { _,closed in if !closed { desk.jump = nil } }
        .onChange(of:desk.focusRequest,initial:true) { _,request in
            if request > 0 && desk.fly == nil && desk.panel == nil { focused = true }
        }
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
                            Text("What would you like to explore?")
                        }
                    }.font(.workspace(size)).tracking(0.22)
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
                }
                if book.sources.isEmpty {
                    HStack(spacing:6) {
                        Action("Files","paperclip",.quiet) { desk.chooseFiles() }
                        Action("Link","globe",.quiet) { desk.showLinkEntry() }
                        Action("Paste","doc.on.clipboard",.quiet) { desk.show(.paste) }
                    }.disabled(desk.importing)
                } else if book.selected.isEmpty {
                    Action("Select all sources","checkmark.circle") { desk.select(nil) }
                }
            }.padding(.horizontal,16).frame(width:area.size.width,height:area.size.height)
                .offset(y:-min(10,max(0,(area.size.height-380)*0.025)))
        }
    }

    private var scopeLabel: String {
        let n = book.selected.count
        if desk.importing && desk.imports?.notebook == book.id { return "Using \(n) ready" }
        if n != book.sources.count { return "\(n) of \(book.sources.count) sources" }
        return n == 1 ? "1 source" : "\(n) sources"
    }

    var chatLog: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:23) {
                    ForEach(book.turns) { turn in
                        bubble(turn.question).id(turn.id)
                        Answer(desk:desk,turn:turn)
                    }
                    ForEach(desk.interrupted) { item in InterruptedAnswer(desk:desk,item:item) }
                    if !desk.visiblePending.isEmpty {
                        bubble(desk.visiblePending)
                        if !desk.visibleStreaming.isEmpty {
                            StreamingAnswer(text:desk.visibleStreaming,size:readingSize)
                        }
                    }
                    Color.clear.frame(height:1).id("end")
                }.padding(.top,22).padding(.horizontal,ChatLayout.textInset).chatColumn().frame(maxWidth:.infinity)
            }
            .clipped()
            .simultaneousGesture(DragGesture(minimumDistance:4).onChanged { _ in
                if !desk.visibleStreaming.isEmpty { following = false }
            })
            .onScrollPhaseChange { _,phase in
                if phase == .idle && browsing { following = nearBottom }
                browsing = phase == .interacting || phase == .tracking || phase == .decelerating
            }
            .onScrollGeometryChange(for:Bool.self) { geometry in
                geometry.contentSize.height - geometry.visibleRect.maxY < 32
            } action: { _,nearEnd in
                nearBottom = nearEnd
                if browsing { following = nearEnd }
            }
            .overlay(alignment:.bottom) {
                if !following {
                    Action("Jump to latest","arrow.down") {
                        following = true
                        proxy.scrollTo("end",anchor:.bottom)
                    }.background(Color.paper,in:Capsule()).padding(.bottom,8)
                }
            }
            .onChange(of:desk.jump,initial:true) { _,id in
                if let id { following = false; proxy.scrollTo(id,anchor:.top) }
                else if following && !empty { proxy.scrollTo("end",anchor:.bottom) }
            }
            .onChange(of:desk.visibleStreaming) { _,_ in if following && !browsing { proxy.scrollTo("end",anchor:.bottom) } }
            .onChange(of:book.turns.last?.id) { _,_ in if following && !browsing { proxy.scrollTo("end",anchor:.bottom) } }
            .onChange(of:desk.visiblePending) { _,_ in if following && !browsing { proxy.scrollTo("end",anchor:.bottom) } }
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
            TextField("Ask about your sources",text:$desk.composerText,prompt:Text(""),axis:.vertical)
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
                    desk.composerText = last.question; return .handled
                }
                .onKeyPress(.return,phases:.down) { press in
                    if press.modifiers.contains(.shift) { return .ignored }
                    send(); return .handled
                }
            HStack(spacing:6) {
                Button { desk.openFly(.composerAdd) } label: {
                    Image(systemName:"plus").font(.system(size:16)).frame(width:30,height:30)
                }.buttonStyle(HoverStyle(corner:15)).disabled(desk.importing)
                    .help("Add sources  ⌘I").accessibilityLabel("Add sources")
                if !book.sources.isEmpty {
                    Button { desk.toggleDrawer(.sources) } label: {
                        Text(verbatim:scopeLabel).lineLimit(1).padding(.horizontal,6).frame(height:30)
                    }.selectedRow(desk.drawer == .sources).buttonStyle(HoverStyle()).foregroundStyle(Color.muted).help("Choose sources for all chats")
                }
                if showSuggestions && !book.selected.isEmpty && desk.question.isEmpty {
                    Button { desk.openFly(.suggestions) } label: {
                        HStack(spacing:5) {
                            Image(systemName:"lightbulb").frame(width:18)
                        }.foregroundStyle(Color.muted).padding(.horizontal,6).frame(height:30)
                    }.buttonStyle(HoverStyle()).trigger(.suggestions).help("Suggested questions").accessibilityLabel("Suggested questions").disabled(desk.busy)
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
                    Button(desk.engine.checking ? "Connecting…" : desk.engine.transfer != nil ? "View progress" : "Set up model") { desk.settings(.models) }.buttonStyle(HoverStyle()).foregroundStyle(Color.muted).disabled(desk.engine.checking)
                }
                let stopID = desk.canStopAnswer ? desk.requestID : nil
                Button {
                    if let stopID {
                        if desk.requestID == stopID && desk.canStopAnswer { desk.job?.cancel() }
                    } else { send() }
                } label: {
                    Image(systemName:desk.canStopAnswer ? "stop.fill":"arrow.up").font(.system(size:desk.canStopAnswer ? 11:16,weight:.semibold))
                        .foregroundStyle(Color.paper).frame(width:31,height:31)
                        .background((canSend && !desk.busy) || desk.canStopAnswer ? Color.ink:Color.idleSend,in:Circle())
                }.buttonStyle(SendStyle()).disabled((!desk.canStopAnswer && (desk.busy || !canSend)) || desk.fly != nil)
                    .accessibilityLabel(desk.canStopAnswer ? "Stop answer":"Send question").padding(.leading,5)
            }.font(.workspace(14.5)).tracking(0.15)
        }.padding(10).background {
            RoundedRectangle(cornerRadius:23).fill(Color.composer)
                .onTapGesture { focused = true }
                .shadow(color:.black.opacity(0.055),radius:9,y:3)
                .shadow(color:.black.opacity(0.04),radius:2,y:1)
        }.overlay(RoundedRectangle(cornerRadius:23).strokeBorder(focused ? Color.muted.opacity(0.68):Color.fieldLine).allowsHitTesting(false))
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
            return "[\u{202F}\(n)\u{202F}](folio://ref/\(n))"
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

/// Keep the unfinished Markdown tail literal. Completed paragraphs never
/// change their identity as more tokens arrive. Links stay inert until commit.
private struct StreamingAnswer: View {
    let text: String
    let size: String
    var body: some View {
        let blocks = text.components(separatedBy:"\n\n")
        VStack(alignment:.leading,spacing:16) {
            ForEach(blocks.indices,id:\.self) { i in
                if i == blocks.count-1 { Text(verbatim:blocks[i]) }
                else {
                    SettledParagraph(content:blocks[i]).equatable()
                }
            }
        }.font(.reading(size)).lineSpacing(5).textSelection(.enabled)
            .onAppear { Performance.event("Stream visible") }
    }
}

private struct SettledParagraph: View, Equatable {
    let content: String
    var body: some View {
        Text(References.format(content,count:0))
            .environment(\.openURL,OpenURLAction { _ in .discarded })
    }
}

struct Answer: View {
    let desk: Desk
    let turn: Turn
    @AppStorage("readingSize") private var readingSize = "Default"
    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            HStack(spacing:6) { Image(systemName:"cpu"); Text(ModelChoice.title(for:turn.model)) }.font(.captionUI).foregroundStyle(Color.muted)
            Text(References.format(turn.answer,count:turn.evidence.count,selected:desk.activeCitation(for:turn.id))).tint(Color.emphasis).font(.reading(readingSize)).lineSpacing(5).textSelection(.enabled)
                .environment(\.openURL,OpenURLAction { url in
                    guard url.scheme == "folio", let n = Int(url.lastPathComponent), n > 0, n <= turn.evidence.count else { return .discarded }
                    desk.show(.passages(turn.evidence,n,turn.id)); return .handled
                })
            if turn.cited.isEmpty { Text("No valid citations. Verify this answer against the retrieved passages.").font(.caption).foregroundStyle(.orange) }
            HStack {
                if !turn.evidence.isEmpty {
                Button { desk.show(.passages(turn.evidence,turn.cited.first ?? 1,turn.id)) } label: {
                    Label("Passages (\(turn.evidence.count))",systemImage:"text.quote")
                        .padding(.horizontal,6).frame(height:28)
                }.buttonStyle(HoverStyle()).font(.small)
                }
                Spacer()
                Button { desk.show(.note(turn)) } label: {
                    Label("Create note…",systemImage:"bookmark").padding(.horizontal,6).frame(height:28)
                }.buttonStyle(HoverStyle()).font(.small).help("Create note…")
                CopyButton(desk:desk,title:"Copy with sources") { References.markdown(turn.answer,turn.evidence) }
                IconButton("arrow.clockwise","Ask again") { desk.generate(focus:turn.question) }.disabled(desk.busy)
            }.foregroundStyle(Color.muted)
        }
    }
}
