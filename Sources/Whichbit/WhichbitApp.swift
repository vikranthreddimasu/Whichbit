import SwiftUI

@main
struct WhichbitApp: App {
    @State private var desk = Desk(preferences:.standard)
    @AppStorage("appearance") private var appearance = "System"
    var body: some Scene {
        Window("Whichbit",id:"folio") {
            Root(desk:desk)
                .windowToolbarFullScreenVisibility(.onHover)
                .preferredColorScheme(appearance == "System" ? nil : appearance == "Light" ? .light : .dark)
                .task { await desk.engine.refresh() }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in
                    desk.flush()
                    if desk.engine.process?.isRunning == true { desk.engine.process?.terminate() }
                }
        }.windowStyle(.hiddenTitleBar).defaultSize(width:1260,height:806)
            .commands {
                CommandGroup(replacing:.newItem) {
                    Group {
                        Button("New Notebook…") { desk.fly = .create }.keyboardShortcut("n")
                        Button("Open Library") { desk.openLibrary() }.keyboardShortcut("o")
                        Button("Restore Notebook…") { desk.restore() }.keyboardShortcut("o",modifiers:[.command,.shift])
                        Divider()
                        Button("Add Sources…") { desk.page = .notebook; desk.fly = .add }.keyboardShortcut("i")
                        Button("Export Notebook…") { desk.backup() }.keyboardShortcut("e",modifiers:[.command,.shift])
                    }.disabled(desk.busy || desk.settingUp)
                    Button("Search All Notebooks") { desk.page = .notebook; desk.fly = .search }.keyboardShortcut("k").disabled(desk.settingUp)
                    Button("New Note") { desk.show(.note(nil)) }.keyboardShortcut("n",modifiers:[.command,.shift]).disabled(desk.settingUp)
                }
                CommandGroup(replacing:.appSettings) {
                    Button("Settings…") { desk.settings() }.keyboardShortcut(",").disabled(desk.settingUp)
                }
                CommandMenu("Notebook") {
                    Button("Keyboard Shortcuts") { desk.settings(.shortcuts) }.keyboardShortcut("/").disabled(desk.settingUp)
                    Button("Go Back") { desk.navigate(.back) }.keyboardShortcut("[").disabled(!desk.canNavigate(.back))
                    Button("Go Forward") { desk.navigate(.forward) }.keyboardShortcut("]").disabled(!desk.canNavigate(.forward))
                    Button("Back or Dismiss") { if desk.settingUp { desk.finishSetup() } else { desk.back() } }.keyboardShortcut(.escape,modifiers:[])
                        .disabled(!desk.settingUp && (!desk.canGoBack || desk.renamingTitle))
                    Divider()
                    Button("Toggle Sidebar") {
                        desk.fly = nil
                        if let width = NSApp.keyWindow?.contentView?.bounds.width, !WorkspaceLayout(width:width,desk:desk).fitsSidebar {
                            desk.revealSidebar()
                        } else { desk.showSidebar.toggle() }
                    }.keyboardShortcut("1").disabled(desk.settingUp || desk.page != .notebook)
                    Button("Toggle Sources") { desk.toggleDrawer(.sources) }.keyboardShortcut("3").disabled(desk.settingUp)
                    Button("Toggle Studio") { desk.toggleStudio() }.keyboardShortcut("2").disabled(desk.settingUp)
                    Button("New Chat") { desk.startChat() }.keyboardShortcut("t").disabled(desk.busy || desk.settingUp)
                    Divider()
                    Group {
                        Button("Previous Chat") { desk.moveChat(-1) }.keyboardShortcut("[",modifiers:[.command,.shift])
                            .disabled(desk.book.history?.isEmpty != false)
                        Button("Next Chat") { desk.moveChat(1) }.keyboardShortcut("]",modifiers:[.command,.shift])
                            .disabled(desk.book.history?.isEmpty != false)
                        Button(desk.book.chatPinned == true ? "Unpin Chat":"Pin Chat") {
                            desk.editChat(desk.book.chatID,pin:desk.book.chatPinned != true)
                        }.keyboardShortcut("p",modifiers:[.command,.option])
                        Button("Rename Chat…") {
                            desk.fly = .renameChat(ChatRowID(notebook:desk.book.id,chat:desk.book.chatID))
                        }.keyboardShortcut("r",modifiers:[.command,.option])
                    }.disabled(desk.busy || desk.settingUp || desk.fly != nil || desk.page != .notebook || desk.renamingTitle)
                    Divider()
                    Button("Stop") { desk.job?.cancel() }.keyboardShortcut(".").disabled(!desk.busy)
                }
            }
    }
}

extension Desk {
    func backup() { flush(); export(book.title,ext:"folio") { try JSONEncoder().encode(book) } }
}

enum WindowMetrics {
    static let header: CGFloat = 52
    static let controlsInset: CGFloat = 98
    static let leading: CGFloat = 12
}

struct WorkspaceLayout {
    let sidebar: CGFloat
    let inspector: CGFloat
    let studio: CGFloat
    let fitsSidebar: Bool
    let widthRange: ClosedRange<CGFloat>

    @MainActor init(width: CGFloat, desk: Desk) {
        sidebar = min(318,max(242,(width * 0.21).rounded()))
        studio = min(352,max(300,(width * 0.247).rounded()))
        let sizing: (min: CGFloat, ideal: CGFloat, max: CGFloat)
        switch desk.panel {
        case .generate: sizing = (340,0.275,380)
        case .output(let id):
            let kind = desk.book.outputs.first { $0.id == id }?.format
            if desk.outputPassage != nil { sizing = (350,0.30,418) }
            else if kind == .table || kind == .slides { sizing = (390,0.36,560) }
            else if kind == .cards || kind == .quiz { sizing = (350,0.295,420) }
            else { sizing = (360,0.32,490) }
        case .passages: sizing = (350,0.30,418)
        case .source: sizing = (358,0.31,472)
        default: sizing = (350,0.30,450)
        }
        let automatic = min(sizing.max,max(sizing.min,(width * sizing.ideal).rounded()))
        let reserved = desk.panel != nil ? automatic : desk.drawer != nil ? studio : 0
        fitsSidebar = width - sidebar - reserved >= 458
        let available = width - (fitsSidebar && desk.showSidebar ? sidebar : 0) - 448
        let lower: CGFloat = desk.panel == nil ? 284 : sizing.min - 16
        widthRange = lower...max(lower,min(680,available))
        inspector = min(widthRange.upperBound,max(lower,desk.inspectorWidth ?? (desk.panel == nil ? studio : automatic)))
    }
}

struct Root: View {
    @Bindable var desk: Desk
    @State private var dropping = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.pixelLength) private var pixelLength
    var motion: Animation? { reduced ? nil : .snappy(duration:0.22,extraBounce:0) }
    var body: some View {
        ZStack {
            Color.paper
            Group {
                if desk.settingUp {
                    ScrollViewReader { proxy in
                        ModelsPage(desk:desk,scroll:proxy,engine:desk.engine)
                    }
                } else {
                    switch desk.page {
                    case .notebook: workspace
                    case .settings: SettingsPage(desk:desk)
                    case .library: LibraryPage(desk:desk)
                    }
                }
            }.transition(.opacity)
                .allowsHitTesting(desk.fly == nil)
                .accessibilityHidden(desk.fly != nil)
                .onChange(of:desk.fly) { _, fly in if fly != nil { NSApp.keyWindow?.makeFirstResponder(nil) } }
        }
        .foregroundStyle(Color.ink).font(.ui)
        .frame(minWidth:965,minHeight:620)
        .background(TitlebarLayout(desk:desk))
        .animation(motion,value:desk.settingUp)
        .animation(motion,value:desk.page)
        .animation(motion,value:desk.drawer)
        .animation(motion,value:desk.showSidebar)
        .animation(motion,value:desk.panel?.id)
        .animation(motion,value:desk.large)
        .animation(motion,value:desk.outputPassage != nil)
        .overlayPreferenceValue(TriggerKey.self) { triggers in
            GeometryReader { proxy in
                if let fly = desk.fly {
                    let target = fly == .web ? desk.webAnchor ?? fly : fly
                    let anchor = triggers[target].map {
                        let rect = proxy[$0]
                        // Keep the whole draft visible, including multiline questions.
                        if [.models,.suggestions,.composerAdd].contains(target),
                           let top = triggers[.composerAdd].map({ proxy[$0].minY - 2 }) {
                            return CGRect(x:rect.minX,y:top,width:target == .composerAdd ? 30 : rect.width,height:proxy.size.height-top)
                        }
                        return rect
                    }
                    let center = fly.centered || anchor == nil
                    ZStack {
                        Color.black.opacity(center ? 0.16 : 0.0001).contentShape(Rectangle())
                            .onTapGesture { desk.fly = nil }.accessibilityHidden(true)
                        AttachedLayout(target:center ? nil:anchor) {
                            FlyContent(desk:desk,fly:fly)
                                .id(fly).foregroundStyle(Color.ink)
                                .elevated(radius:center ? 18:14)
                                .transition(.opacity.combined(with:.scale(scale:reduced ? 1:0.975)))
                        }
                    }.transition(.opacity)
                }
            }
            .animation(reduced ? nil:.easeOut(duration:0.13),value:desk.fly)
        }
        .overlay(alignment:hasError ? .top:.bottom) { if !inlineError && desk.fly == nil { feedback.padding(.top,hasError ? 60:0) } }
        .overlay { if dropping { dropTarget } }
        .ignoresSafeArea(.container,edges:desk.isFullScreen ? [] : .top)
        .dropDestination(for:URL.self) { urls,_ in
            guard !desk.settingUp,!desk.busy,desk.page == .notebook else { return false }
            let files = urls.filter(\.isFileURL)
            if files.count == 1 && files[0].pathExtension == "folio" { desk.message("Use File → Restore Notebook"); return true }
            if let web = urls.first, !web.isFileURL { desk.address = web.absoluteString; desk.showLinkEntry(); return true }
            desk.files(files); return !files.isEmpty
        } isTargeted: { dropping = $0 && !desk.settingUp && !desk.busy && desk.page == .notebook }
    }

    var hasError: Bool { desk.error != nil || desk.savingError != nil }
    var inlineError: Bool { hasError && desk.page == .notebook && !(desk.panel != nil && desk.large) }

    var workspace: some View {
        GeometryReader { proxy in
            let detail = desk.panel != nil
            let layout = WorkspaceLayout(width:proxy.size.width,desk:desk)
            let sidebar = desk.showSidebar && layout.fitsSidebar
            let width = layout.inspector
            let full = desk.large && detail
            HStack(spacing:0) {
                if sidebar {
                    NotebookSidebar(desk:desk).frame(width:layout.sidebar)
                        .transition(.move(edge:.leading).combined(with:.opacity))
                }
                HStack(spacing:0) {
                    if !full {
                        VStack(spacing:0) {
                            header(inset:!sidebar,canToggle:layout.fitsSidebar)
                            if inlineError { feedback.padding(.horizontal,16).padding(.vertical,8) }
                            Conversation(desk:desk,windowHeight:proxy.size.height).id(desk.book.chatID)
                        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.paper)
                    }
                    if detail || desk.drawer != nil {
                        if !full { InspectorDivider(width:width,range:layout.widthRange,preferred:$desk.inspectorWidth).zIndex(1) }
                        Group {
                            if detail { DetailPanel(desk:desk,inset:full && !sidebar) }
                            else if desk.drawer == .sources { SourcesPanel(desk:desk) }
                            else { Studio(desk:desk) }
                        }
                            .frame(width:full ? nil : width).frame(maxWidth:full ? .infinity:nil,maxHeight:.infinity)
                            .background(Color.soft)
                            .transition(.move(edge:.trailing).combined(with:.opacity))
                    }
                }
                .workspaceEdge(visible:sidebar,pixelLength:pixelLength)
            }.background(Color.panel).clipped()
        }
    }
    func header(inset: Bool,canToggle: Bool) -> some View {
        HStack(spacing:3) {
            if inset {
                IconButton("sidebar.left","Show sidebar  ⌘1") {
                    if canToggle { desk.showSidebar = true } else { desk.revealSidebar() }
                }
                IconButton("square.and.pencil","New chat  ⌘T") { desk.startChat() }.disabled(desk.busy)
            }
            Button { desk.openFly(.books) } label: {
                HStack(spacing:6) {
                    Text(desk.book.title).lineLimit(1).truncationMode(.middle).font(.heading)
                    Image(systemName:"chevron.down").font(.system(size:10,weight:.medium)).foregroundStyle(Color.muted)
                }.padding(.horizontal,7).frame(height:30)
            }.buttonStyle(HoverStyle()).trigger(.books).disabled(desk.busy).help("Switch notebooks")
            IconButton("ellipsis","Notebook actions") { desk.openFly(.actions) }.trigger(.actions)
            Spacer(minLength:0)
            ViewThatFits(in:.horizontal) {
                panelButtons(labels:true).fixedSize()
                panelButtons(labels:false).fixedSize()
            }
        }.padding(.leading,inset && !desk.isFullScreen ? WindowMetrics.controlsInset : 10).padding(.trailing,12)
            .frame(height:WindowMetrics.header).background(WindowDragGestureView())
    }

    func panelButtons(labels: Bool) -> some View {
        HStack(spacing:3) {
            ForEach([Drawer.sources,.studio],id:\.self) { target in
                Button { desk.toggleDrawer(target) } label: {
                    HStack(spacing:6) {
                        Image(systemName:target == .sources ? "doc.on.doc":"square.grid.2x2")
                        if labels { Text(target.rawValue) }
                    }.font(.control).foregroundStyle(desk.drawer == target ? Color.ink:Color.muted)
                        .padding(.horizontal,9).frame(height:30)
                }.selectedRow(desk.drawer == target).buttonStyle(HoverStyle())
                    .accessibilityAddTraits(desk.drawer == target ? .isSelected:[])
                    .help(target.rawValue + (target == .sources ? "  ⌘3":"  ⌘2")).accessibilityLabel(target.rawValue)
            }
        }
    }
    @ViewBuilder var feedback: some View {
        if let error = desk.savingError ?? desk.error {
            HStack(alignment:.top,spacing:12) {
                Image(systemName:"exclamationmark.circle").foregroundStyle(Color.danger).padding(.top,2)
                VStack(alignment:.leading,spacing:6) {
                    Text(desk.savingError != nil ? "Changes aren’t saved":"Couldn’t finish").font(.heading)
                    ScrollView { Text(error).muted().lineSpacing(3).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                        .frame(maxHeight:88).fixedSize(horizontal:false,vertical:true)
                    if desk.savingError != nil {
                        HStack { Action("Retry") { desk.save() }; Action("Export a copy") { desk.backup() } }
                    } else if let retry = desk.retry { Action("Try again") { desk.error = nil; retry() } }
                }
                if desk.savingError == nil { IconButton("xmark","Dismiss") { desk.error = nil; desk.retry = nil } }
            }.padding(15).frame(maxWidth:470).box(.soft,radius:13)
        } else if let notice = desk.notice {
            HStack(spacing:7) { Image(systemName:"checkmark.circle"); Text(notice).lineLimit(2) }
                .font(.small).padding(.horizontal,15).padding(.vertical,10).elevated(radius:18)
                .padding(.bottom,desk.page == .notebook && !desk.large ? 184:24).allowsHitTesting(false)
        }
    }
    var dropTarget: some View {
        ZStack {
            Color.paper.opacity(0.95)
            RoundedRectangle(cornerRadius:19).stroke(Color.muted,style:StrokeStyle(lineWidth:1.4,dash:[6,5])).padding(16)
            EmptyLabel(icon:"square.and.arrow.down",title:"Drop to add sources",detail:desk.book.title)
        }.allowsHitTesting(false)
    }
}
struct WindowDragGestureView: View {
    var body: some View { Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()) }
}
struct TitlebarLayout: NSViewRepresentable {
    let desk: Desk
    final class Layout: NSView {
        weak var desk: Desk?
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard let window, window.styleMask.contains(.titled) else { return }
            // Plain Escape can bypass commands when no SwiftUI control has focus.
            monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                guard event.keyCode == 53, let window = self?.window, event.window === window,
                      event.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty,
                      window.attachedSheet == nil, let desk = self?.desk, desk.canGoBack,
                      !desk.renamingTitle,
                      (window.firstResponder as? NSTextView)?.hasMarkedText() != true else { return event }
                if !event.isARepeat { desk.back() }
                return nil
            }
            window.isMovableByWindowBackground = false
            window.titlebarSeparatorStyle = .none
            window.titlebarAppearsTransparent = true
            let center = NotificationCenter.default
            for name in [NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification,
                         NSWindow.didExitFullScreenNotification] {
                center.addObserver(self, selector:#selector(modeChanged(_:)), name:name, object:window)
            }
            applyChrome(fullScreen:window.styleMask.contains(.fullScreen))
            // Publish the initial mode after SwiftUI has finished attaching the view.
            Task { @MainActor [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                self.desk?.isFullScreen = self.fullScreen
            }
        }

        private var fullScreen = false
        @objc private func modeChanged(_ notification: Notification) {
            let fullScreen = notification.name != NSWindow.didExitFullScreenNotification
            applyChrome(fullScreen:fullScreen)
            desk?.isFullScreen = fullScreen
        }

        private func applyChrome(fullScreen: Bool) {
            guard let window, window.styleMask.contains(.titled) else { return }
            self.fullScreen = fullScreen
            // The unified toolbar only centers the traffic lights. Leaving it attached
            // in a full-screen Space can put an opaque system bar above our header.
            if fullScreen {
                window.toolbar = nil
            } else if window.toolbar == nil {
                window.toolbarStyle = .unified
                window.toolbar = NSToolbar(identifier:"WhichbitWindow")
            }
        }
    }
    func makeNSView(context: Context) -> Layout { Layout() }
    func updateNSView(_ view: Layout,context: Context) { view.desk = desk }
}

private extension View {
    func workspaceEdge(visible: Bool,pixelLength: CGFloat) -> some View {
        let radius: CGFloat = visible ? 14 : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius:radius,bottomLeadingRadius:radius)
        return clipShape(shape).overlay {
            // Extend the other three edges beyond the window so only the curved seam is drawn.
            if visible {
                shape.strokeBorder(Color.seam,lineWidth:pixelLength)
                    .padding(.vertical,-pixelLength).padding(.trailing,-pixelLength).allowsHitTesting(false)
            }
        }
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

private struct InspectorDivider: View {
    let width: CGFloat
    let range: ClosedRange<CGFloat>
    @Binding var preferred: CGFloat?
    @State private var origin: CGFloat?
    @State private var hovered = false
    var body: some View {
        Rule(vertical:true).overlay {
            Rectangle().fill(.clear).frame(width:9)
                .contentShape(Rectangle())
                .overlay { Rectangle().fill(Color.muted.opacity(hovered || origin != nil ? 0.48:0)).frame(width:2) }
                .onHover { inside in
                    hovered = inside
                    if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                }
                .onDisappear { if hovered { NSCursor.pop() } }
                .onTapGesture(count:2) { preferred = nil }
                .gesture(DragGesture(minimumDistance:2,coordinateSpace:.global)
                    .onChanged { value in
                        let start = origin ?? width
                        origin = start
                        preferred = min(range.upperBound,max(range.lowerBound,start-value.translation.width))
                    }
                    .onEnded { _ in origin = nil })
                .help("Drag to resize. Double-click to reset.")
                .accessibilityLabel("Reading panel width").accessibilityValue("\(Int(width)) points")
                .accessibilityAdjustableAction { direction in
                    preferred = min(range.upperBound,max(range.lowerBound,width+(direction == .increment ? 20:-20)))
                }
        }.frame(width:1)
    }
}
