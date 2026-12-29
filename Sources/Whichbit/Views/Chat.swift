import SwiftUI

private enum ChatLayout {
    static let width: CGFloat = 810
    static let gutter: CGFloat = 24
}

private extension View {
    func chatColumn() -> some View {
        frame(maxWidth:ChatLayout.width).padding(.horizontal,ChatLayout.gutter)
    }
}

/// Selectable Text can consume a drag before a SwiftUI gesture sees it.
/// Observe intent in this viewport without intercepting the native selection.
private struct ReadingIntent: NSViewRepresentable {
    let detach: () -> Void

    final class Viewport: NSView {
        var detach: (() -> Void)?
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.leftMouseDragged,.scrollWheel]) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      self.visibleRect.contains(self.convert(event.locationInWindow,from:nil)) else { return event }
                if event.type == .leftMouseDragged || (event.type == .leftMouseDown && event.clickCount > 1) || (event.type == .scrollWheel && event.scrollingDeltaY > 0) {
                    self.detach?()
                }
                return event
            }
        }
    }
    func makeNSView(context: Context) -> Viewport { Viewport() }
    func updateNSView(_ view: Viewport,context: Context) { view.detach = detach }
}

struct Conversation: View {
    @Bindable var desk: Desk
    let windowHeight: CGFloat
    @FocusState private var focused: Bool
    @AppStorage("showSuggestions") private var showSuggestions = true
    var book: Notebook { desk.book }
    var empty: Bool { book.turns.isEmpty && desk.visiblePending.isEmpty && desk.interrupted.isEmpty }
    var body: some View {
        VStack(spacing:0) {
            if empty { welcome }
            else { ChatLog(desk:desk) }
            composer.background(Color.clear.trigger(.composerAdd)).chatColumn().padding(.top,12).padding(.bottom,18)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .onChange(of:desk.fly == nil) { _,closed in if !closed { desk.jump = nil } }
        .task(id:desk.focusRequest) {
            guard desk.focusRequest > 0 else { return }
            await Task.yield()
            if !Task.isCancelled && desk.fly == nil && desk.panel == nil { focused = true }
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
        }.overlay(RoundedRectangle(cornerRadius:23).strokeBorder(focused ? Color.muted.opacity(0.40):Color.fieldLine).allowsHitTesting(false))
    }
    var canSend: Bool { !desk.question.trimmed.isEmpty && !book.selected.isEmpty }
    func send() { if !desk.busy && desk.fly == nil && canSend { desk.generate(focus:desk.question) } }
}

/// Share the notebook's array buffers and keep live text out of the list's
/// dependencies. Only the active Answer needs to observe incoming tokens.
struct ChatTranscript: RandomAccessCollection {
    // A request moves from pending to completed or interrupted in the same
    // collection. Sibling lazy lists can reuse a stale row when its ID moves.
    enum Row: Identifiable {
        case answer(Turn,streaming:Bool)
        case interrupted(InterruptedRequest)
        var id: UUID {
            switch self {
            case .answer(let turn,_): turn.id
            case .interrupted(let request): request.id
            }
        }
    }

    private let turns: [Turn]
    private let pending: Turn?
    private let interrupted: [InterruptedRequest]

    @MainActor init(desk: Desk) {
        turns = desk.book.turns
        interrupted = desk.interrupted
        let question = desk.visiblePending
        if let id = desk.requestID, !question.isEmpty {
            pending = Turn(id:id,question:question,answer:"",model:desk.engine.model,evidence:[])
        } else {
            pending = nil
        }
    }

    var startIndex: Int { 0 }
    var endIndex: Int { turns.count + (pending == nil ? 0 : 1) + interrupted.count }
    subscript(index: Int) -> Row {
        if index < turns.count { return .answer(turns[index],streaming:false) }
        if index == turns.count, let pending { return .answer(pending,streaming:true) }
        return .interrupted(interrupted[index - turns.count - (pending == nil ? 0 : 1)])
    }
}

private struct ChatLog: View {
    let desk: Desk
    var book: Notebook { desk.book }
    @AppStorage("readingSize") private var readingSize = "Default"
    @State private var following = true
    @State private var browsing = false
    @State private var nearBottom = true
    @State private var position = ScrollPosition()
    // Pixel offsets are restoration data, not view state.
    @MainActor private final class Viewport {
        var y: CGFloat = 0
        let answers = AnswerCache()
    }
    @State private var viewport = Viewport()
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:26) {
                    ForEach(ChatTranscript(desk:desk)) { row in
                        VStack(alignment:.leading,spacing:28) {
                            switch row {
                            case .answer(let turn,let streaming):
                                bubble(turn.question)
                                Answer(desk:desk,turn:turn,streaming:streaming,isLatest:turn.id == book.turns.last?.id,cache:viewport.answers)
                            case .interrupted(let item):
                                InterruptedAnswer(desk:desk,item:item)
                            }
                        }.id(row.id)
                    }
                    Color.clear.frame(height:1).id("end")
                }.padding(.top,22).chatColumn().frame(maxWidth:.infinity)
            }
            .clipped()
            .scrollPosition($position)
            .onScrollGeometryChange(for:CGFloat.self) { $0.visibleRect.minY } action: { _,y in
                viewport.y = max(0,y)
                if !following && browsing { desk.chatOffsets[desk.currentRow] = viewport.y }
            }
            .onChange(of:following) { _,value in
                if value { desk.chatOffsets[desk.currentRow] = nil }
                else if desk.chatOffsets[desk.currentRow] == nil { desk.chatOffsets[desk.currentRow] = viewport.y }
            }
            .onKeyPress(keys:[.pageUp,.home,.upArrow]) { _ in following = false; return .ignored }
            .background {
                if !desk.visiblePending.isEmpty {
                    ReadingIntent { if following { following = false } }
                }
            }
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
            .overlay(alignment:.top) {
                LinearGradient(colors:[Color.paper,Color.paper.opacity(0)],startPoint:.top,endPoint:.bottom)
                    .frame(height:14).allowsHitTesting(false).accessibilityHidden(true)
            }
            .overlay(alignment:.bottom) {
                if !following {
                    IconButton("arrow.down","Jump to latest",tint:.ink) {
                        following = true
                        proxy.scrollTo("end",anchor:.bottom)
                    }.padding(3).background(Color.surface,in:Circle())
                        .overlay(Circle().strokeBorder(Color.seam).allowsHitTesting(false))
                        .shadow(color:.black.opacity(0.09),radius:4,y:2).padding(.bottom,8)
                }
            }
            .onChange(of:desk.jump,initial:true) { _,id in
                if let id { following = false; proxy.scrollTo(id,anchor:.top) }
                else if let y = desk.chatOffsets[desk.currentRow] { following = false; position.scrollTo(y:y) }
                else if following { proxy.scrollTo("end",anchor:.bottom) }
            }
            // Packets that fit on the existing line require no scroll work.
            .onScrollGeometryChange(for:CGFloat.self) { $0.contentSize.height } action: { old,height in
                if following && !browsing && height > old && !desk.visiblePending.isEmpty {
                    proxy.scrollTo("end",anchor:.bottom)
                }
            }
            .onChange(of:book.turns.last?.id) { _,_ in if following && !browsing { proxy.scrollTo("end",anchor:.bottom) } }
            .onChange(of:desk.visiblePending) { _,_ in if following && !browsing { proxy.scrollTo("end",anchor:.bottom) } }
        }
    }
    func bubble(_ text: String) -> some View {
        HStack {
            Spacer(minLength:45)
            Text(text).font(.reading(readingSize)).tracking(0.15).lineSpacing(5).textSelection(.enabled).padding(.horizontal,17).padding(.vertical,12)
                .background(Color.question,in:.rect(cornerRadius:21))
                .frame(maxWidth:568,alignment:.trailing)
        }
    }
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
        var text = body
        if count > 0 {
            var start = body.startIndex
            var linked = ""
            for (range,numbers) in groups(in:body) {
                let preceding = body[start..<range.lowerBound]
                // Keep the citation with the last word when the inspector narrows the column.
                if preceding.last == " " {
                    linked += preceding.dropLast() + "\u{00a0}"
                } else {
                    linked += preceding
                }
                let validGroup = numbers.allSatisfy { (1...count).contains($0) }
                for (index,n) in numbers.enumerated() {
                    if index > 0 { linked += validGroup ? "\u{00a0}" : " " }
                    guard (1...count).contains(n) else { linked += "[\(n)]"; continue }
                    let prefix = index == 0 || !validGroup ? "\\[" : ""
                    let suffix = index == numbers.count - 1 || !validGroup ? "\\]" : ","
                    linked += "[\(prefix)\(n)\(suffix)](folio://ref/\(n))"
                }
                start = range.upperBound
            }
            if start != body.startIndex { text = linked + body[start...] }
        }
        var result = (try? AttributedString(markdown:text,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(body)
        for run in result.runs where run.link?.scheme == "folio" {
            let active = run.link?.lastPathComponent == selected.map(String.init)
            result[run.range].font = Font.system(size:12,weight:.medium)
            result[run.range].foregroundColor = active ? Color.paper : Color.citation
            if active { result[run.range].backgroundColor = Color.ink }
        }
        return result
    }
}

/// Keep the unfinished Markdown tail literal. Completed paragraphs never
/// change their identity as more tokens arrive. Links stay inert until commit.
private struct AnswerParagraph: View, Equatable {
    let content: String
    let literal: Bool
    let count: Int
    var body: some View {
        Text(literal ? AttributedString(content) : References.format(content,count:count))
    }
}

// Only completed answers enter this bounded cache. The chat owns it, so
// changing conversations releases its contents. Selected links are transient.
@MainActor final class AnswerCache {
    private final class Entry {
        let body: String
        let count: Int
        let text: AttributedString
        init(_ body:String,_ count:Int,_ text:AttributedString) {
            self.body = body
            self.count = count
            self.text = text
        }
    }
    private let entries = NSCache<NSUUID,Entry>()
    init() {
        entries.countLimit = 128
        entries.totalCostLimit = 1_000_000
    }
    func text(for turn:Turn, selected:Int?) -> AttributedString {
        let count = turn.evidence.count
        let key = turn.id as NSUUID
        if selected == nil, let entry = entries.object(forKey:key),
           entry.count == count, entry.body == turn.answer { return entry.text }
        let text = References.format(turn.answer,count:count,selected:selected)
        if selected == nil {
            entries.setObject(Entry(turn.answer,count,text),forKey:key,cost:turn.answer.utf8.count)
        }
        return text
    }
}

private struct Answer: View {
    let desk: Desk
    let turn: Turn
    let streaming: Bool
    let isLatest: Bool
    let cache: AnswerCache
    @State private var hovering = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @FocusState private var toolsFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @AppStorage("readingSize") private var readingSize = "Default"
    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            // Only this answer observes the live buffer. The transcript,
            // composer and previously committed answers keep their inputs.
            let live = streaming ? desk.visibleStreaming : nil
            let selected = desk.activeCitation(for:turn.id)
            Group {
                if let live {
                    let blocks = live.paragraphs
                    VStack(alignment:.leading,spacing:16) {
                        ForEach(blocks.indices,id:\.self) { i in
                            AnswerParagraph(content:blocks[i],literal:i == blocks.count-1,
                                            count:turn.evidence.count).equatable()
                        }
                    }
                } else {
                    Text(cache.text(for:turn,selected:selected))
                }
            }.tint(Color.emphasis).font(.reading(readingSize)).tracking(0.15).lineSpacing(5).textSelection(.enabled)
                .onChange(of:live?.text.isEmpty ?? true,initial:true) { _,empty in
                    if streaming && !empty { Performance.event("Stream visible") }
                }
                .environment(\.openURL,OpenURLAction { url in
                    guard !streaming, url.scheme == "folio", let n = Int(url.lastPathComponent), n > 0, n <= turn.evidence.count else { return .discarded }
                    desk.show(.passages(turn.evidence,n,turn.id)); return .handled
                })
            if !streaming {
                let reveal = isLatest || hovering || toolsFocused || voiceOver || NSWorkspace.shared.isSwitchControlEnabled
                let (citations,coverage) = turn.citationSummary
                if let coverage { Text(coverage).muted() }
                if citations.isEmpty { Text("No valid citations. Verify this answer against the retrieved passages.").font(.caption).foregroundStyle(.orange) }
                // Skip constructing four hidden buttons as older rows scroll into view.
                // Retain the focus order for keyboard and assistive navigation.
                Group {
                    if reveal || NSApp.isFullKeyboardAccessEnabled {
                        HStack(spacing:4) {
                            if !turn.evidence.isEmpty {
                                IconButton("text.quote","Passages (\(turn.evidence.count))",tint:selected == nil ? .muted : .ink) {
                                    desk.show(.passages(turn.evidence,citations.first ?? 1,turn.id))
                                }
                            }
                            IconButton("bookmark","Save to notes…") { desk.show(.note(turn)) }
                            CopyButton(desk:desk,title:"Copy with sources") { References.markdown(turn.answer,turn.evidence) }
                            IconButton("arrow.clockwise","Ask again") { desk.generate(focus:turn.question) }.disabled(desk.busy)
                        }
                        .padding(.leading,-6)
                        .focused($toolsFocused)
                        .opacity(reveal ? 1 : 0.001)
                        .allowsHitTesting(reveal)
                    } else {
                        Color.clear.frame(height:28).accessibilityHidden(true)
                    }
                }
                .animation(reducedMotion ? nil : .easeOut(duration:0.1),value:reveal)
            }
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onDisappear { hovering = false }
    }
}
