import SwiftUI

struct ModelConnection: View {
    let desk: Desk
    private var engine: Engine { desk.engine }
    var body: some View {
        HStack(spacing:7) {
            Circle().fill(engine.checking || !engine.online ? Color.faint : Color.good).frame(width:7,height:7)
            Text(engine.checking ? "Connecting…" : engine.online ? "Ollama online" : "Ollama offline").muted()
            IconButton("arrow.clockwise","Refresh models") { Task { await engine.refresh() } }
                .disabled(engine.managing || desk.busy)
        }.help("Local Ollama · 127.0.0.1:" + String(engine.api.port))
    }
}

struct ModelsPage: View {
    let desk: Desk
    let scroll: ScrollViewProxy
    @Bindable var engine: Engine
    @State private var tag = ""
    @State private var custom = false
    @State private var showAll = false
    @State private var expanded: String?
    @State private var confirming = false
    @State private var freeBytes: Int64?
    private let memory = Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824)
    private var locked: Bool { engine.managing || desk.busy }
    private var installed: Set<String> { Set(engine.models.map(\.name)) }
    private var visibleModels: [LocalModel] {
        guard !showAll, engine.models.count > 3 else { return engine.models }
        return engine.models.filter { $0.name == engine.model } + engine.models.filter { $0.name != engine.model }.prefix(2)
    }
    private var mac: MacCapacity {
        MacCapacity(memoryGB:memory,context:engine.context,freeBytes:freeBytes)
    }
    func checkDisk() {
        freeBytes = try? URL.homeDirectory.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }
    func start(_ name: String) {
        guard !locked else { return }
        desk.explorer.close()
        expanded = nil
        custom = false
        tag = ""
        engine.pull(name,selectWhenReady:desk.settingUp)
    }
    var body: some View {
        if desk.settingUp {
            welcome
        } else if desk.explorer.open {
            if !engine.online { Text("Ollama is offline. Refresh the connection to download a model.").muted() }
            if let activity = engine.activity { feedback(activity) }
            LibraryBrowser(browser:desk.explorer,desk:desk,mac:mac,download:start)
                .onAppear { checkDisk() }
        } else if !engine.online {
            if engine.checking {
                HStack { ProgressView().controlSize(.small); Text("Looking for local models…").muted() }
            } else {
                OptionGroup {
                    SettingRow(title:"Connect to Ollama",detail:engine.issue.isEmpty ? "Start Ollama on this Mac, then refresh the connection." : engine.issue) {
                        Action("Refresh","arrow.clockwise",.primary) { Task { await engine.refresh() } }.disabled(locked)
                    }
                    SettingRow(title:"Need the runtime?",detail:"The packaged app includes Ollama. You can also run it separately.") {
                        Link("Get Ollama ↗",destination:URL(string:"https://ollama.com/download/mac")!).foregroundStyle(Color.create)
                    }
                }
                browseButton
            }
        } else {
            VStack(alignment:.leading,spacing:22) {
                if let activity = engine.activity { feedback(activity) }
                if engine.activity == nil { guide }
                if !engine.models.isEmpty && !(engine.activity == nil && engine.models.count == 1 && recommendation?.installed != nil) {
                    VStack(alignment:.leading,spacing:10) {
                        HStack {
                            Text("On this Mac").font(.heading)
                            Spacer()
                            if engine.models.count > 3 {
                                Button(showAll ? "Show fewer" : "Show all (\(engine.models.count))") {
                                    expanded = nil; showAll.toggle()
                                }.buttonStyle(.plain).font(.control).foregroundStyle(Color.create)
                            }
                        }
                        OptionGroup {
                            ForEach(visibleModels) { model in installedRow(model) }
                        }
                    }
                }
                if desk.busy { Text("Model changes are available when the current task finishes.").muted() }
                catalog
            }
            .onAppear { checkDisk() }
            .onChange(of:desk.explorer.goal) { _,_ in expanded = nil; confirming = false }
            .onChange(of:custom) { _, opened in
                if opened { scroll.scrollTo("custom-model",anchor:.center) }
            }
            .onChange(of:engine.activity) { _, _ in checkDisk() }
            .onChange(of:engine.checking) { _, _ in expanded = nil; checkDisk() }
        }
    }

    func installedRow(_ model: LocalModel) -> some View {
        let selected = model.name == engine.model
        let isExpanded = expanded == model.name
        return VStack(alignment:.leading,spacing:0) {
            HStack(spacing:10) {
                Button {
                    engine.model = model.name
                    if case .complete = engine.activity { engine.activity = nil }
                } label: {
                    HStack(spacing:12) {
                        Image(systemName:selected ? "checkmark.circle.fill":"circle")
                            .foregroundStyle(selected ? Color.create : Color.faint).font(.system(size:16))
                        VStack(alignment:.leading,spacing:4) {
                            Text(model.label).font(.heading).lineLimit(1).truncationMode(.middle)
                            Text(model.name + "  ·  " + model.bytes).muted().lineLimit(1).truncationMode(.middle)
                        }
                        Spacer(minLength:4)
                        Text(selected ? "In use":"Use model").font(.control).foregroundStyle(selected ? Color.muted:Color.create)
                    }.padding(.horizontal,6).frame(height:54)
                }.buttonStyle(HoverStyle()).disabled(desk.busy || engine.isRemoving)
                    .accessibilityAddTraits(selected ? .isSelected:[])
                IconButton(isExpanded ? "chevron.up":"ellipsis","Manage " + model.label) {
                    confirming = false
                    expanded = isExpanded ? nil : model.name
                }.disabled(locked)
            }.padding(.vertical,5)
            if isExpanded { management(model) }
        }
    }

    @ViewBuilder func management(_ model: LocalModel) -> some View {
        Rule()
        if confirming {
            SettingRow(title:"Remove " + model.label + " from Ollama?",detail:"This removes the model for every app using this Ollama library. Your notebooks and saved answers stay on this Mac.") {
                HStack {
                    Action("Cancel") { confirming = false }
                    Action("Remove",nil,.destructive) { expanded = nil; engine.remove(model.name) }.disabled(locked)
                }
            }
        } else {
            SettingRow(title:model.name,detail:"Updates also apply to other apps using this model.") {
                HStack {
                    Action("Update","arrow.down") { start(model.name) }
                    Action("Remove…","trash") { confirming = true }
                }.disabled(locked)
            }
        }
    }

    var browseButton: some View {
        Button {
            expanded = nil
            desk.explorer.open = true
        } label: {
            HStack(spacing:12) {
                Image(systemName:"magnifyingglass").font(.system(size:15)).foregroundStyle(Color.muted)
                Text("Browse Ollama library").font(.heading)
                Spacer()
                Text("Search by task or model").muted()
                Image(systemName:"chevron.right").font(.captionUI).foregroundStyle(Color.faint)
            }.padding(.horizontal,16).frame(height:48).box(.paper,radius:12)
        }.buttonStyle(HoverStyle(corner:12)).help("Load the public library from ollama.com")
    }
    private var setupHint: String {
        switch engine.activity {
        case .downloading: "Keep Whichbit open. You can explore the notebook while your model downloads."
        case .complete: "Your model is ready. Try a question in the sample notebook."
        case .failed,.cancelled: "Retry the download or dismiss it to choose another model."
        default: "Choose a task and we’ll suggest a model that runs on your Mac."
        }
    }

    private var welcome: some View {
        VStack(spacing:0) {
            Color.clear.frame(height:WindowMetrics.header).background(WindowDragGestureView())
            Spacer(minLength:0)
            VStack(spacing:24) {
                WhichbitMark().stroke(Color.muted,style:StrokeStyle(lineWidth:2.6,lineCap:.round,lineJoin:.round))
                    .frame(width:44,height:44).accessibilityHidden(true)
                VStack(spacing:9) {
                    Text("Welcome to Whichbit").pageHeading()
                    Text(setupHint)
                        .font(.ui).foregroundStyle(Color.muted)
                }
                if let activity = engine.activity {
                    feedback(activity)
                } else if engine.checking {
                    HStack { ProgressView().controlSize(.small); Text("Checking this Mac…").muted() }
                } else if !engine.online {
                    SettingRow(title:"Couldn’t connect to Ollama",detail:engine.issue) {
                        Action("Try again","arrow.clockwise") { Task { await engine.refresh() } }
                    }
                } else {
                    guide
                }
                HStack {
                    if case .complete = engine.activity {
                        EmptyView()
                    } else {
                        Action(engine.activity == nil ? "Set up later" : "Open notebook",nil,.quiet) {
                            desk.finishSetup()
                        }
                    }
                    Spacer()
                    Action("Local model settings","chevron.right",.quiet) {
                        desk.finishSetup()
                        desk.settings(.models)
                    }
                }
            }.frame(width:620)
            Spacer(minLength:WindowMetrics.header)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
            .onAppear { checkDisk() }
            .onChange(of:engine.activity) { _,_ in checkDisk() }
    }

    private var recommendation: ModelPick? {
        desk.explorer.goal.pick(mac:mac,models:engine.models,current:engine.model)
    }

    var guide: some View {
        return VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("What will you use Whichbit for?").font(.heading)
                Spacer()
                Text("\(memory) GB memory").muted()
            }
            ChoiceBar(options:ModelGoal.allCases.map(\.rawValue),selected:Binding(
                get:{ desk.explorer.goal.rawValue },
                set:{ desk.explorer.goal = ModelGoal(rawValue:$0) ?? .everyday }
            ))
            if let pick = recommendation {
                VStack(alignment:.leading,spacing:8) {
                    HStack(spacing:12) {
                        VStack(alignment:.leading,spacing:3) {
                            Text(pick.installed?.label ?? pick.choice.title).font(.itemTitle).lineLimit(1).truncationMode(.middle)
                            Text(pick.choice.attribution).muted()
                        }
                        Spacer(minLength:0)
                        if let model = pick.installed {
                            if desk.settingUp {
                                Action("Use model","checkmark",.primary) {
                                    engine.model = model.name
                                    desk.finishSetup()
                                }.disabled(locked)
                            } else if model.name == engine.model {
                                Label("Already in use",systemImage:"checkmark.circle").font(.control).foregroundStyle(Color.good).fixedSize()
                            } else {
                                Action("Use model",nil,.primary) {
                                    engine.model = model.name
                                    engine.activity = nil
                                }.disabled(locked)
                            }
                        } else {
                            Action("Download · " + pick.choice.size,"arrow.down",.primary) {
                                start(pick.choice.id)
                            }.disabled(locked).help("Download " + pick.choice.title)
                        }
                    }
                    Text(pick.reason).font(.ui).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                    Text(pick.installed != nil ? "Already on this Mac. No download needed." :
                         (desk.settingUp || !engine.ready ? "Whichbit will select it after download. Your files stay on this Mac." : "Your current model stays active until you switch."))
                        .muted().lineSpacing(2).fixedSize(horizontal:false,vertical:true)
                    if !desk.settingUp, let model = pick.installed, engine.models.count == 1 {
                        let open = expanded == model.name
                        Button {
                            confirming = false
                            expanded = open ? nil : model.name
                        } label: {
                            HStack(spacing:7) {
                                Image(systemName:open ? "chevron.down":"chevron.right").font(.captionUI).frame(width:12)
                                Text("Manage model").font(.control)
                                Text(model.bytes).muted()
                            }.frame(height:27).padding(.horizontal,5)
                        }.buttonStyle(HoverStyle()).padding(.leading,-5).disabled(locked)
                            .accessibilityValue(open ? "Expanded":"Collapsed")
                        if open { management(model) }
                    }
                }.padding(18).background(Color.soft,in:.rect(cornerRadius:12))
            } else {
                let room = MacCapacity(memoryGB:memory,context:engine.context,freeBytes:nil)
                let needsDisk = desk.explorer.goal.pick(mac:room,models:engine.models,current:engine.model) != nil
                SettingRow(title:"No comfortable fit for this task",detail:needsDisk ?
                    "Free up some storage, then refresh to check again." :
                    "Reduce the context window in Chat settings to leave more memory for a model.") {
                    if needsDisk { Action("Check again","arrow.clockwise") { checkDisk() } }
                    else { Action("Chat settings") { if desk.settingUp { desk.finishSetup() }; desk.settings(.chat) } }
                }
            }
        }
    }

    var catalog: some View {
        VStack(alignment:.leading,spacing:12) {
            browseButton
            customModel.id("custom-model")
            Text("Whichbit estimates fit from a shortlist using your Mac’s memory and chat settings. Browsing and downloads contact Ollama. Your sources stay on this Mac.").muted().lineSpacing(3)
        }
    }

    var customModel: some View {
        VStack(alignment:.leading,spacing:9) {
            Button { custom.toggle() } label: {
                HStack(spacing:7) {
                    Image(systemName:custom ? "chevron.down":"chevron.right").font(.captionUI).frame(width:14)
                    Text("Add by name").font(.control)
                }.padding(.horizontal,6).frame(height:30)
            }.buttonStyle(HoverStyle())
            .accessibilityValue(custom ? "Expanded":"Collapsed")
            if custom {
                let name = ModelChoice.parse(tag)
                let exists = name.map(installed.contains) ?? false
                HStack(spacing:12) {
                    Entry(prompt:"Model name or ollama pull command",text:$tag,icon:"cube",autofocus:true) {
                        if let name, !exists { start(name) }
                    }
                    Action("Download","arrow.down",.primary) { if let name { start(name) } }
                        .disabled(locked || exists || name == nil)
                }
                if tag.trimmed.isEmpty {
                    Text("Enter a local chat model, for example gemma4:12b.").muted()
                } else if exists {
                    Text("Already installed. Choose it under On this Mac.").muted()
                } else if let name {
                    Text("Ollama will download " + name + ". Size unknown until the download starts.").muted()
                } else {
                    Text("Check the name. Cloud and embedding models aren’t supported.").font(.small).foregroundStyle(Color.danger)
                }
            }
        }
    }

    func feedback(_ state: ModelActivity) -> some View {
        let name = ModelChoice.title(for:state.tag)
        return OptionGroup {
            switch state {
            case .downloading:
                VStack(spacing:0) {
                    SettingRow(title:"Downloading " + name,detail:engine.status) {
                        HStack(spacing:14) {
                            if let progress = engine.progress {
                                Text(progress,format:.percent.precision(.fractionLength(0))).monospacedDigit().font(.control)
                            }
                            Action("Cancel") { engine.transfer?.cancel() }
                        }
                    }
                    ProgressView(value:engine.progress).progressViewStyle(.linear).tint(Color.create).padding(.bottom,12)
                        .accessibilityLabel("Current file")
                }
            case .complete:
                SettingRow(title:name + " is ready",detail:engine.model == state.tag ? "Selected for chat and Studio." : "You’re still using " + engine.displayName + ".") {
                    if engine.model != state.tag {
                        Action("Use model",nil,.primary) { engine.model = state.tag; engine.activity = nil }.disabled(desk.busy)
                    } else {
                        Action(desk.settingUp ? "Get started" : "Done","checkmark",.primary) {
                            engine.activity = nil
                            if desk.settingUp { desk.finishSetup() }
                            else { desk.settingsSearch = ""; desk.explorer.close(); desk.back() }
                        }
                    }
                    dismiss
                }
            case .cancelled:
                SettingRow(title:"Download cancelled",detail:name) {
                    Action("Retry","arrow.clockwise") { start(state.tag) }.disabled(locked)
                    dismiss
                }
            case .failed(_,let reason):
                SettingRow(title:"Couldn’t download " + name,detail:reason) {
                    if !ModelChoice.all.contains(where:{ $0.id == state.tag }) {
                        Action("Edit name") { tag = state.tag; custom = true; engine.activity = nil }
                    }
                    Action("Retry","arrow.clockwise") { start(state.tag) }.disabled(locked)
                    dismiss
                }
            case .removing:
                SettingRow(title:"Removing " + name + "…") { ProgressView().controlSize(.small) }
            case .removalFailed(_,let reason):
                SettingRow(title:"Couldn’t remove " + name,detail:reason) { dismiss }
            }
        }
    }
    var dismiss: some View {
        IconButton("xmark","Dismiss") { engine.activity = nil }
    }
}
