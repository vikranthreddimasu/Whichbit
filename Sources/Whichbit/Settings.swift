import SwiftUI

extension Preference {
    func matches(_ text: String) -> Bool {
        let terms = switch self {
        case .general: "appearance theme light dark system reading font size larger text workspace library"
        case .models: "ollama download model install update remove disk storage memory tag custom gpt-oss openai google gemma llama offline search browse library discover catalog recommend recommended best fit choose comparison summaries writing quick answers"
        case .chat: "answer response length brief detailed bullets format history previous follow up follow-ups conversation suggestions prompts context window tokens memory"
        case .shortcuts: "keys hotkeys commands shortcuts"
        case .data: "storage finder export restore backup back up privacy network files"
        }
        let index = rawValue + " " + terms
        return text.split(whereSeparator: \.isWhitespace).allSatisfy { index.localizedCaseInsensitiveContains(String($0)) }
    }
}

struct SettingsPage: View {
    @Bindable var desk: Desk
    @AppStorage("appearance") private var appearance = "System"
    @AppStorage("readingSize") private var readingSize = "Default"
    @FocusState private var searching: Bool
    private var results: [Preference] {
        Preference.allCases.filter { $0.matches(desk.settingsSearch) }
    }
    var browsing: Bool { desk.pref == .models && desk.explorer.open }
    func select(_ section: Preference) {
        desk.explorer.close()
        searching = false
        desk.settingsSearch = ""
        desk.pref = section
    }
    var body: some View {
        HStack(spacing:0) {
            VStack(spacing:2) {
                Color.clear.frame(height:WindowMetrics.header).background(WindowDragGestureView())
                SideRow(symbol:"arrow.left",name:desk.origin == .library ? "Back to library":"Back to notebook") { desk.settingsSearch = ""; desk.explorer.close(); desk.back() }
                Text("Settings").font(.itemTitle)
                    .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10).padding(.top,20).padding(.bottom,9)
                HStack(spacing:7) {
                    Image(systemName:"magnifyingglass").foregroundStyle(Color.muted)
                    TextField("Find a setting",text:$desk.settingsSearch,prompt:Text("")).textFieldStyle(.plain)
                        .fieldHint("Find a setting",empty:desk.settingsSearch.isEmpty).focused($searching)
                        .onSubmit { if let first = results.first { select(first) } }
                    if !desk.settingsSearch.isEmpty {
                        Button { desk.settingsSearch = ""; searching = true } label: {
                            Image(systemName:"xmark.circle.fill").foregroundStyle(Color.muted).frame(width:24,height:24)
                        }.buttonStyle(HoverStyle(corner:5)).accessibilityLabel("Clear search")
                    } else {
                        Button { searching = true } label: { Text("⌘F").frame(width:24,height:24) }.keyboardShortcut("f").buttonStyle(HoverStyle(corner:5))
                            .font(.captionUI).foregroundStyle(Color.faint).accessibilityLabel("Find a setting")
                    }
                }.font(.small).padding(.horizontal,10).frame(height:32)
                    .box(.paper,radius:9,focused:searching).padding(.horizontal,5).padding(.bottom,12)
                ForEach(results,id:\.self) { section in
                    SideRow(symbol:section.icon,name:section.rawValue,selected:desk.pref == section) { select(section) }
                }
                if results.isEmpty {
                    Text("No matching settings").muted().frame(maxWidth:.infinity,alignment:.leading).padding(10)
                }
                Spacer()
                if desk.engine.transfer != nil && desk.pref != .models {
                    SideRow(symbol:"arrow.down.circle",name:desk.engine.isRemoving ? "Removing model" : "Downloading model",key:desk.engine.progress?.formatted(.percent.precision(.fractionLength(0))) ?? "") { select(.models) }
                }
                Text("Whichbit  " + (Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.8.1"))
                    .muted().frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10).padding(.bottom,18)
            }.padding(.horizontal,10).frame(width:240).background(Color.panel)
            Rule(vertical:true)
            VStack(spacing:0) {
                HStack { Spacer(); IconButton("xmark","Close settings") { desk.settingsSearch = ""; desk.explorer.close(); desk.back() } }
                    .padding(.horizontal,16).frame(height:WindowMetrics.header).background(WindowDragGestureView())
                if browsing {
                    HStack(spacing:8) {
                        IconButton("chevron.left",desk.explorer.selected == nil ? "Back to local models":"Back to results") { desk.explorer.back() }
                        Text(desk.explorer.selected?.title ?? "Ollama library").pageHeading().lineLimit(1)
                        Spacer()
                        if !desk.engine.online { ModelConnection(desk:desk) }
                        else { LibraryRefresh(browser:desk.explorer) }
                    }.frame(maxWidth:690).padding(.horizontal,30).padding(.top,16).padding(.bottom,10)
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment:.leading,spacing:24) {
                            if !browsing {
                                HStack {
                                    Text(desk.pref.rawValue).pageHeading()
                                    Spacer()
                                    if desk.pref == .models { ModelConnection(desk:desk) }
                                }.id("heading")
                            }
                            switch desk.pref {
                            case .general: general
                            case .models: ModelsPage(desk:desk,scroll:proxy,engine:desk.engine)
                            case .chat: ChatPreferences(engine:desk.engine)
                            case .shortcuts: shortcutList
                            case .data: privacy
                            }
                        }.frame(maxWidth:690,alignment:.leading).padding(.horizontal,30).padding(.top,browsing ? 4:16).padding(.bottom,40)
                            .frame(maxWidth:.infinity)
                    }.id(desk.pref)
                    .onChange(of:desk.explorer.open) { _,_ in proxy.scrollTo("heading",anchor:.top) }
                    .onChange(of:desk.explorer.selected?.id) { old,new in
                        if new == nil, let old, desk.explorer.open {
                            proxy.scrollTo(old,anchor:.center)
                        } else { proxy.scrollTo("heading",anchor:.top) }
                    }
                    .onChange(of:desk.engine.activity) { _, value in
                        if desk.pref == .models && value != nil { proxy.scrollTo("heading",anchor:.top) }
                    }
                }
            }
        }
    }

    @ViewBuilder var general: some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Text("Appearance").font(.heading)
                Spacer()
                if appearance != "System" || readingSize != "Default" {
                    Button("Reset appearance and size") { appearance = "System"; readingSize = "Default" }
                        .buttonStyle(HoverStyle(corner:5)).foregroundStyle(Color.create).font(.control)
                }
            }
            HStack(spacing:16) {
                ForEach(["System","Light","Dark"],id:\.self) { mode in
                    Button { appearance = mode } label: {
                        VStack(spacing:8) {
                            ThemePreview(mode:mode)
                                .overlay(RoundedRectangle(cornerRadius:11).strokeBorder(appearance == mode ? Color.create : Color.fieldLine,lineWidth:appearance == mode ? 2:1))
                            Text(mode).font(.control).foregroundStyle(appearance == mode ? Color.ink : Color.muted)
                        }.padding(.bottom,4)
                    }.buttonStyle(HoverStyle(corner:11)).accessibilityAddTraits(appearance == mode ? .isSelected:[])
                }
            }
        }
        OptionGroup {
            SettingRow(title:"Reading size",detail:"Chat, sources and saved work") {
                ChoiceBar(options:["Small","Default","Large"],selected:$readingSize).frame(width:228)
            }
            Text("Coastal fog collects on redwood needles and falls to the forest floor.")
                .font(.reading(readingSize)).lineSpacing(4).frame(maxWidth:.infinity,minHeight:46,alignment:.leading)
                .padding(.vertical,8).accessibilityLabel("Reading size preview")
        }
        VStack(alignment:.leading,spacing:12) {
            Text("Workspace").font(.heading)
            OptionGroup {
                SettingRow(title:"Local models",detail:desk.engine.ready ? desk.engine.displayName : "Choose a model to start chatting.") {
                    Action(desk.engine.ready ? "Manage models":"Set up model","cpu") { select(.models) }
                }
                SettingRow(title:"Chat",detail:"Answer style, suggestions and context size") {
                    Action("Customize","slider.horizontal.3") { select(.chat) }
                }
                SettingRow(title:"Library",detail:"\(desk.others.count+1) " + (desk.others.isEmpty ? "notebook":"notebooks") + " on this Mac") {
                    Action("Open library","books.vertical") { desk.openLibrary() }.disabled(desk.busy)
                }
            }
        }
    }

    var shortcutList: some View {
        OptionGroup {
            ForEach(shortcuts,id:\.0) { pair in
                SettingRow(title:pair.0) {
                    HStack(spacing:4) {
                        ForEach(pair.1.split(separator:" "),id:\.self) { key in
                            Text(String(key)).font(.small).padding(.horizontal,6).frame(minWidth:23,minHeight:23).box(.wash,radius:5)
                        }
                    }
                }
            }
        }
    }
    @ViewBuilder var privacy: some View {
        OptionGroup {
            SettingRow(title:"Notebook storage",detail:"Whichbit saves unencrypted files on this Mac. Each notebook includes source snapshots, chats, notes, and cited passages.") {
                Action("Show in Finder","folder") { NSWorkspace.shared.open(Library.shared.folder) }
            }
            SettingRow(title:"Back up this notebook",detail:desk.book.title) {
                Action("Export","square.and.arrow.up") { desk.backup() }
            }
            SettingRow(title:"Restore a backup",detail:"Open a .folio file as a separate notebook.") {
                Action("Choose file","arrow.down.doc") { desk.restore() }.disabled(desk.busy)
            }
        }
        VStack(alignment:.leading,spacing:9) {
            Text("Network access").font(.heading)
            Text("Whichbit sends chat requests to Ollama on this Mac. Downloading a model or importing a link connects to the model registry or website. Removing a source keeps passages already saved in chats and Studio.").foregroundStyle(Color.muted).lineSpacing(4)
        }
    }
    let shortcuts = [("New notebook","⌘ N"),("Open library","⌘ O"),("Search all notebooks","⌘ K"),("Add sources","⌘ I"),("New note","⇧ ⌘ N"),("New chat","⌘ T"),("Previous chat","⇧ ⌘ ["),("Next chat","⇧ ⌘ ]"),("Pin or unpin chat","⌥ ⌘ P"),("Rename chat","⌥ ⌘ R"),("Toggle sidebar","⌘ 1"),("Toggle Studio","⌘ 2"),("Toggle Sources","⌘ 3"),("Send message","Return"),("Insert a line break","⇧ Return"),("Stop generation","⌘ ."),("Export notebook","⇧ ⌘ E"),("Restore backup","⇧ ⌘ O"),("Settings","⌘ ,"),("Keyboard shortcuts","⌘ /"),("Find a setting","⌘ F"),("Go back","⌘ ["),("Go forward","⌘ ]"),("Back or dismiss","Esc")]
}

private struct ThemePreview: View {
    let mode: String
    var body: some View {
        miniature.environment(\.colorScheme,mode == "Dark" ? .dark:.light)
            .overlay {
                if mode == "System" {
                    miniature.environment(\.colorScheme,.dark)
                        .mask { HStack(spacing:0) { Color.clear; Color.white } }
                }
            }.frame(height:90).clipShape(.rect(cornerRadius:11)).accessibilityHidden(true)
    }
    var miniature: some View {
        GeometryReader { geo in
            HStack(spacing:0) {
                VStack(alignment:.leading,spacing:6) {
                    HStack(spacing:3) {
                        ForEach(0..<3) { _ in Circle().fill(Color.faint.opacity(0.55)).frame(width:4,height:4) }
                    }.padding(.bottom,6)
                    ForEach(0..<3) { i in
                        Capsule().fill(Color.faint.opacity(0.28)).frame(width:geo.size.width * (i == 1 ? 0.13:0.18),height:4)
                    }
                    Spacer()
                }.padding(10).frame(width:geo.size.width * 0.3).background(Color.panel)
                VStack(spacing:0) {
                    WhichbitMark().stroke(Color.faint,style:StrokeStyle(lineWidth:1.25,lineCap:.round,lineJoin:.round))
                        .frame(width:17,height:17).frame(maxHeight:.infinity)
                    HStack { Spacer(); Circle().fill(Color.navigation).frame(width:8,height:8) }
                        .padding(5).background(Color.track,in:.rect(cornerRadius:8))
                }.padding(.horizontal,11).padding(.bottom,10)
            }.background(Color.paper)
        }
    }
}

private struct ChatPreferences: View {
    @Bindable var engine: Engine
    @AppStorage("answerLength") private var length = "Balanced"
    @AppStorage("answerLayout") private var layout = "Auto"
    @AppStorage("useFollowUps") private var followUps = true
    @AppStorage("showSuggestions") private var suggestions = true
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("Answer style").font(.heading)
                Spacer()
                Button("Reset chat defaults") {
                    length = "Balanced"; layout = "Auto"; followUps = true; suggestions = true; engine.context = 8192
                }.buttonStyle(HoverStyle(corner:5)).foregroundStyle(Color.create).font(.control)
                    .disabled(length == "Balanced" && layout == "Auto" && followUps && suggestions && engine.context == 8192)
            }
            OptionGroup {
                SettingRow(title:"Length") {
                    ChoiceBar(options:["Brief","Balanced","Detailed"],selected:$length).frame(width:260)
                }
                SettingRow(title:"Format") {
                    ChoiceBar(options:["Auto","Prose","Bullets"],selected:$layout).frame(width:260)
                }
            }
            Text("Applies to new replies in all notebooks. Studio keeps its own formats.").muted().lineSpacing(3)
        }
        VStack(alignment:.leading,spacing:12) {
            Text("Behavior").font(.heading)
            OptionGroup {
                SettingRow(title:"Show suggestions",detail:"Offer sample questions when the input is empty.") {
                    Toggle("Show suggestions",isOn:$suggestions).labelsHidden().toggleStyle(.switch).tint(Color.create)
                }
                SettingRow(title:"Use recent messages",detail:"Use up to two earlier exchanges from this chat for follow-up questions.") {
                    Toggle("Use recent messages",isOn:$followUps).labelsHidden().toggleStyle(.switch).tint(Color.create)
                }
                SettingRow(title:"Context window",detail:"Larger windows fit more passages in chat and Studio but use more memory. Start with 8K tokens.") {
                    ChoiceBar(options:["4K","8K","16K","32K"],selected:Binding(get:{ String(engine.context/1024)+"K" },set:{ engine.context = (Int($0.dropLast()) ?? 8)*1024 })).frame(width:218)
                }
            }
        }

    }
}

struct OptionGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing:0) {
            Group(subviews:content()) { views in
                ForEach(views) { child in
                    if child.id != views.first?.id { Rule() }
                    child
                }
            }
        }.padding(.horizontal,16).background(Color.soft,in:.rect(cornerRadius:12))
    }
}
struct SettingRow<Content: View>: View {
    let title: String
    var detail = ""
    @ViewBuilder var accessory: () -> Content
    var body: some View {
        HStack(spacing:20) {
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.system(size:13.5,weight:.medium)).textSelection(.enabled)
                if !detail.isEmpty { Text(detail).muted().lineSpacing(3).fixedSize(horizontal:false,vertical:true).textSelection(.enabled) }
            }
            Spacer(minLength:4)
            accessory()
        }.padding(.vertical,14)
    }
}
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
