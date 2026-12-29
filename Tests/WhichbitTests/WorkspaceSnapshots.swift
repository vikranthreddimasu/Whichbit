import SwiftUI
import Testing
@testable import Whichbit

// Run opt-in visual checks with an isolated, in-memory view hierarchy.
// No real notebooks, model requests or system appearance changes are needed.
@Test(.enabled(if:ProcessInfo.processInfo.environment["WHICHBIT_SNAPSHOTS"] != nil))
@MainActor func workspaceSnapshots() async throws {
    let output = URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["WHICHBIT_SNAPSHOTS"]))
    try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
    let library = Library(folder:output.appending(path:"test-library"))
    let desk = Desk(library:library)
    defer { desk.flush() }
    let sample = Notebook.sample
    let refs = sample.outputs[0].evidence
    let windowed = ProcessInfo.processInfo.environment["WHICHBIT_WINDOWED"] == "1"
    let preferences = UserDefaults(suiteName:UUID().uuidString)!
    preferences.register(defaults:["readingSize":"Large"])
    let website = ProcessInfo.processInfo.environment["WHICHBIT_WEBSITE"] == "1"
    let model = website ? "inkling-2-mini:latest" : "gemma4:12b"
    let turn = Turn(question:"How does fog reach the forest floor?",answer:"Water condenses on redwood needles and falls in droplets. During one rainless week, the gauges collected **12 mm** beneath the canopy [2].",model:model,evidence:refs)
    let quiz = Output(title:"Life at Elk Ridge",format:.quiz,model:"gemma4:12b",items:[Item(heading:"What is fog drip?",detail:"Condensed fog falling from leaves",citation:2,distractors:["Groundwater rising through roots","Rainfall in a clearing","Snow melting into streams"])],evidence:refs)
    let app = NSApplication.shared
    let originalAppearance = app.appearance
    defer { app.appearance = originalAppearance }
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:1120,height:700),styleMask:[.borderless],backing:.buffered,defer:false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    for dark in [false,true] {
        // AppKit also consults the application appearance when rasterizing symbols.
        app.appearance = NSAppearance(named:dark ? .darkAqua:.aqua)
        window.appearance = app.appearance
        func capture(_ name: String,width: CGFloat = 1120,height: CGFloat = 700) async throws {
            let size = CGSize(width:width,height:height)
            let host = NSHostingView(rootView:Root(desk:desk).defaultAppStorage(windowed ? preferences : .standard).environment(\.colorScheme,dark ? .dark:.light).frame(width:width,height:height))
            window.setContentSize(size)
            window.contentView = host
            host.frame = NSRect(origin:.zero,size:size)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for:.milliseconds(95))
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in:host.bounds))
            host.cacheDisplay(in:host.bounds,to:bitmap)
            let png = try #require(bitmap.representation(using:.png,properties:[:]))
            let filename = (dark ? "dark-":"light-") + name + ".png"
            try png.write(to:output.appending(path:filename))
            window.contentView = nil
        }
        desk.book = sample
        desk.readingHistory = ReadingHistory()
        desk.page = .notebook
        desk.panel = nil
        desk.drawer = nil
        desk.engine.online = true
        desk.engine.models = [LocalModel(name:model,size:website ? 19_019_130_321 : 8_021_618_699)]
        desk.engine.model = model
        if windowed {
            desk.settingUp = false
            desk.isFullScreen = false
            desk.others = [NotebookSummary(Notebook(title:"Coastal restoration"))]
            desk.book.chatName = "What can the survey tell us about fog and soil moisture?"
            desk.book.turns = [turn, Turn(question:"How would we check whether the pattern holds across the forest?",answer:"""
            Start with **paired gauges** at the exposed ridge and the sheltered grove. Keep one in a clearing and one beneath the canopy at each site [2, 5].

            Record the time the forest floor dries each morning. The original field notes describe a difference of several hours, but only cover a few days [2].

            Repeat the survey in spring and autumn. Compare those measurements with the July readings before drawing conclusions about the whole year [1, 2, 4].
            """,model:model,evidence:refs)]
            try await capture("reading",width:1256,height:795)
            desk.drawer = .sources
            try await capture("panel",width:1256,height:795)
            try await capture("compact",width:965,height:620)
            continue
        }
        if website {
            // A fictional field study, rendered by the production workspace at desktop size.
            desk.settingUp = false
            desk.isFullScreen = true
            desk.inspectorWidth = 410
            desk.others = ["Coastal restoration", "Field methods", "Watershed survey", "Wildlife corridors"].map { Notebook(title:$0) }.map(NotebookSummary.init)
            desk.book.chatName = "Fog and soil moisture"
            func exchange(_ question:String,_ answer:String) -> Turn {
                Turn(question:question,answer:answer,model:model,evidence:refs)
            }
            desk.book.history = [
                ConversationLog(turns:[exchange("What happens in spring?", "Volunteers will count surviving sprouts and repeat the survey [5].")],name:"Spring survey plan",pinned:true),
                ConversationLog(turns:[exchange("How do I identify sprouts?", "Look for a connection to the stump [3].")],name:"Seedlings or sprouts?"),
                ConversationLog(turns:[exchange("Where did the team find ferns?", "Old branches hold soil where leatherleaf ferns grow [1].")],name:"Life in the canopy"),
                ConversationLog(turns:[exchange("Were plots random?", "The team chose accessible plots [4].")],name:"Sampling limitations")
            ]
            desk.book.turns = [
                exchange("What did the team notice on foggy mornings?", "At Elk Ridge, the understory stayed damp until noon on foggy days. On two clear mornings, the top layer of litter was already dry by nine [2]."),
                turn,
                exchange("Could the difference be rainfall?", "The gauge in the clearing stayed dry that same week. That makes fog drip a plausible explanation for the water under the trees [2]."),
                exchange("What should we measure next?", "Compare the sheltered grove with the **exposed ridge**. The team already plans to add a second set of gauges there [5].\n\nRepeat the measurements across seasons. A single week in July can’t tell us how much water the forest receives in a year [2].")
            ]
            func desktop(_ name:String) async throws {
                try await capture(name,width:1512,height:982)
            }
            try await desktop("chats")
            desk.drawer = .sources
            try await desktop("sources")
            desk.show(.passages(refs,2,turn.id))
            try await desktop("citations")
            desk.closePanel()
            desk.drawer = .studio
            try await desktop("studio")
            desk.show(.output(sample.outputs[1].id))
            try await desktop("briefing")
            desk.show(.output(sample.outputs[0].id))
            try await desktop("Flashcards")
            desk.closePanel()
            desk.explorer.goal = .compare
            desk.settings(.models)
            try await desktop("setup")
            continue
        }
        desk.settingUp = true
        desk.engine.models = []
        try await capture("first-run",width:965,height:620)
        desk.settingUp = false
        desk.engine.models = [LocalModel(name:"gemma4:12b",size:8021618699)]
        desk.others = [Notebook(title:"Coastal restoration"),Notebook(title:"Field methods"),Notebook(title:"Watershed study")].map(NotebookSummary.init)
        let pinned = ConversationLog(turns:[turn],name:"Fog and rainfall",pinned:true)
        desk.book.history = [pinned,ConversationLog(turns:[turn],name:"Canopy observations")]
        try await capture("home",width:1270,height:865)
        desk.fly = .chat(ChatRowID(notebook:desk.book.id,chat:pinned.id))
        try await capture("chat-menu")
        desk.fly = nil
        desk.drawer = .sources
        try await capture("sources",width:1340,height:805)
        try await capture("selection",width:965,height:620)
        let small = desk.book
        let others = desk.others
        desk.others += (1...32).map { Notebook(title:"Survey site " + String($0)) }.map(NotebookSummary.init)
        desk.book.history = [pinned] + (1...100).map { ConversationLog(turns:[turn],name:"Field observations in the eastern plot, week " + String($0)) }
        desk.book.sources += (1...1000).map { Source(title:"Weather station " + String($0),kind:"CSV",pages:[],selected:$0.isMultiple(of:3)) }
        desk.sourceFilter = "station 1"
        try await capture("large-library",width:1450,height:860)
        desk.sourceFilter = ""
        desk.book = small
        desk.others = others
        desk.drawer = nil
        desk.isFullScreen = true
        try await capture("desktop",width:1920,height:1080)
        desk.fly = .books
        try await capture("welcome-switcher",width:1920,height:1080)
        desk.fly = nil
        desk.isFullScreen = false
        try await capture("compact",width:965,height:620)
        desk.showSidebar = false
        try await capture("focus",width:1120,height:760)
        desk.showSidebar = true
        desk.book.title = "Preliminary research on fog, drought and coastal forest resilience"
        desk.select(UUID())
        desk.drawer = .studio
        try await capture("no-selection",width:985,height:620)
        desk.drawer = nil
        desk.book = sample
        desk.show(.source(sample.sources[0].id))
        try await capture("wide",width:1550,height:900)
        desk.inspectorWidth = 510
        try await capture("resized",width:1270,height:760)
        desk.large = true
        try await capture("expanded",width:965,height:620)
        desk.large = false
        desk.inspectorWidth = nil
        desk.closePanel()
        for (menu,name) in [(Fly.models,"models"),(.composerAdd,"add"),(.suggestions,"suggestions"),(.books,"books"),(.actions,"actions"),(.row(sample.sources[0].id),"source-menu")] {
            desk.drawer = name == "source-menu" ? .sources:nil
            desk.fly = menu
            try await capture(name)
        }
        desk.drawer = nil
        desk.question = "Compare the canopy and forest floor readings.\nWhich observations come from the same week?"
        desk.fly = .models
        try await capture("draft")
        desk.question = ""
        desk.fly = .create
        try await capture("create")
        desk.fly = .search
        try await capture("search")
        desk.openLibrary()
        try await capture("library")
        desk.settings(.general)
        try await capture("settings")
        desk.settings(.chat)
        try await capture("chat-settings",width:965,height:620)
        desk.settings(.shortcuts)
        try await capture("shortcuts")
        desk.pref = .data
        try await capture("data")
        desk.pref = .models
        try await capture("installed",width:1260,height:806)
        let browser = desk.explorer
        browser.goal = .compare
        try await capture("compare",width:965,height:620)
        browser.goal = .everyday
        browser.index = .init(date:Date().addingTimeInterval(-120),items:[
            ModelFamily(id:"gpt-oss",summary:"Open-weight reasoning models from OpenAI.",traits:["thinking","tools"],sizes:["20b","120b"])
        ] + CatalogFixture.families.dropFirst())
        browser.open = true
        try await capture("directory",width:1260,height:806)
        browser.query = "languages"
        try await capture("browse-search",width:965,height:620)
        browser.clear()
        browser.enter(browser.index!.items[0])
        browser.versions = .init(date:Date(),items:[
            RegistryVersion(id:"gpt-oss:20b",mb:13790,size:"14 GB",context:"128K",digest:"a"),
            RegistryVersion(id:"gpt-oss:120b",mb:65000,size:"65 GB",context:"128K",digest:"b")
        ])
        try await capture("variants",width:965,height:620)
        browser.showAll = true
        browser.warning = "gpt-oss:120b"
        try await capture("fit-warning",width:1270,height:900)
        browser.close()
        let existing = desk.engine.models
        desk.engine.models = []
        try await capture("setup",width:965,height:620)
        desk.engine.activity = .downloading("gemma4:12b")
        desk.engine.progress = 0.42
        desk.engine.status = "Current file · 1.05 GB of 2.5 GB"
        try await capture("downloading")
        desk.engine.progress = nil
        desk.engine.activity = .failed("gemma4:12b","Download interrupted. Retry to resume.")
        try await capture("retry")
        desk.engine.models = existing
        desk.engine.activity = .complete("gemma4:12b")
        try await capture("ready")
        desk.engine.activity = nil
        desk.engine.online = false
        desk.engine.issue = "Start Ollama on this Mac, then click Refresh."
        try await capture("offline")
        desk.engine.online = true
        desk.engine.issue = ""
        desk.page = .notebook
        desk.book = Notebook(title:"New notebook")
        try await capture("empty")
        desk.book = sample
        desk.book.turns = [turn]
        try await capture("conversation",width:1440,height:900)
        desk.pending = "Does this hold for all seasons?"
        desk.activity = "Reading sources…"
        desk.destination = desk.currentRow
        desk.requestID = UUID()
        desk.job = Task {}
        try await capture("waiting")
        desk.streaming.append(String(repeating:"**Observations**\n\nWater collects on needles [1].\n\n",count:12))
        desk.activity = "Writing answer · 4 of 5 sources"
        try await capture("streaming",width:965,height:620)
        desk.streaming = StreamedAnswer()
        desk.destination = nil
        desk.requestID = nil
        desk.job = nil; desk.activity = ""; desk.pending = ""
        desk.show(.source(sample.sources[1].id),query:"millimeters")
        try await capture("reader",width:1270)
        desk.closePanel()
        desk.drawer = .studio
        try await capture("studio")
        desk.show(.generate(.cards))
        try await capture("generate",width:965,height:620)
        desk.drawer = nil
        desk.show(.note(turn))
        try await capture("new-note")
        desk.show(.paste)
        try await capture("paste")
        desk.closePanel()
        desk.fly = .composerAdd
        desk.showLinkEntry()
        try await capture("link")
        desk.dismissDrawer()
        desk.show(.passages(refs,2,turn.id))
        try await capture("small-passages",width:965,height:620)
        try await capture("citations")
        desk.book.outputs.insert(quiz,at:0)
        desk.show(.output(quiz.id))
        try await capture("quiz",width:1250)
        desk.fly = .output
        try await capture("export")
        desk.fly = nil
        desk.outputPassage = 2
        try await capture("nested")
        for format in [Format.cards,.audio,.map,.brief,.table,.slides,.guide,.timeline,.custom,.faq,.note] {
            var item = sample.outputs[0]
            item.format = format
            if format == .note { item.body = turn.answer }
            if format == .timeline {
                item.title = "Restoration sequence"
                item.items = [Item(heading:"Autumn",detail:"Close informal paths near the creek and install two fixed photo stations.",citation:5),Item(heading:"Spring",detail:"Count surviving sprouts and repeat the forest floor survey.",citation:5)]
            }
            desk.book.outputs = [item]
            desk.show(.output(item.id))
            try await capture(format.rawValue.replacingOccurrences(of:" ",with:"-"),width:1250)
        }
        desk.panel = nil
        desk.drawer = .studio
        desk.studioNotes = true
        try await capture("saved")
        desk.studioNotes = false
        desk.drawer = nil
        desk.error = "The selected file has no readable text. Try a clearer scan or paste the transcript."
        try await capture("error")
        desk.error = nil
    }
}

@MainActor private final class DisplaySampler: NSObject {
    var gaps = [Double]()
    var previous: CFTimeInterval?
    @objc func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if let previous { gaps.append(1000 * (now - previous)) }
        previous = now
    }
}

/// Time the full offscreen layout and bitmap pass, independently of model latency.
/// This does not measure the window server or physical display presentation.
@Test(.enabled(if:ProcessInfo.processInfo.environment["WHICHBIT_REPLAY"] == "1"))
@MainActor func replayConversation() async throws {
    let workspace = TestWorkspace()
    defer { workspace.close() }
    let desk = workspace.desk
    let id = UUID()
    desk.book.turns = (0..<500).map { Turn(question:"Query \($0)",answer:"A finding [1].",model:"fixture",evidence:[]) }
    desk.pending = "Explain the findings."
    desk.destination = desk.currentRow
    desk.requestID = id
    desk.startedAt = Date()
    desk.job = Task {}
    desk.activity = "Writing answer"
    let bounds = NSRect(x:0,y:0,width:965,height:620)
    _ = NSApplication.shared
    let window = NSWindow(contentRect:bounds,styleMask:[.borderless],backing:.buffered,defer:false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let host = NSHostingView(rootView:Root(desk:desk).frame(width:965,height:620))
    window.contentView = host
    host.frame = bounds
    host.layoutSubtreeIfNeeded()
    let visible = ProcessInfo.processInfo.environment["WHICHBIT_DISPLAY"] == "1"
    let sampler = DisplaySampler()
    let link = host.displayLink(target:sampler,selector:#selector(DisplaySampler.tick(_:)))
    defer { link.invalidate() }
    if visible {
        window.center()
        window.orderFrontRegardless()
        link.add(to:.main,forMode:.common)
        try await Task.sleep(for:.milliseconds(500))
        sampler.gaps.removeAll()
    }
    let image = try #require(host.bitmapImageRepForCachingDisplay(in:bounds))
    let packets = ["**Field", " observations** 🌲\n\n", "Measurements were recorded [1]. ", "A [partial", " link](https://example.com).\n\n", "`sample` · 現地調査\n\n"]
    let start = ContinuousClock.now
    var times = [Duration]()
    for i in 0..<180 {
        try await Task.sleep(until:start.advanced(by:.milliseconds(167*i)),clock:.continuous)
        let tick = ContinuousClock.now
        desk.streaming.append(packets[i % packets.count])
        await Task.yield()
        host.layoutSubtreeIfNeeded()
        if !visible { host.cacheDisplay(in:bounds,to:image) }
        times.append(tick.duration(to:.now))
    }
    let final = desk.streaming.text + "Last sentence."
    desk.book.turns.append(Turn(id:id,question:desk.pending,answer:final,model:"fixture",evidence:[]))
    desk.streaming = StreamedAnswer()
    desk.pending = ""
    desk.requestID = nil
    desk.destination = nil
    desk.job = nil
    await Task.yield()
    host.layoutSubtreeIfNeeded()
    if visible {
        try await Task.sleep(for:.milliseconds(250))
        let gaps = sampler.gaps.sorted()
        try #require(!gaps.isEmpty)
        print("DISPLAY callbacks",gaps.count,"p95 ms",gaps[gaps.count*95/100],"max ms",gaps.last!,"over 100ms",gaps.filter { $0 > 100 }.count)
    } else { host.cacheDisplay(in:bounds,to:image) }
    #expect(desk.book.turns.last?.answer == final)
    print(visible ? "REPLAY visible layout p95" : "REPLAY offscreen p95",times.sorted()[170],"maximum",times.max()!,"over 100ms",times.filter { $0 > .milliseconds(100) }.count)
}

/// Run separately from bitmap snapshots so rasterization doesn't dominate.
@Test(.enabled(if:ProcessInfo.processInfo.environment["WHICHBIT_INTERACTIONS"] == "1" &&
                  ProcessInfo.processInfo.environment["WHICHBIT_DISPLAY"] == "1"))
@MainActor func visibleInteractionProfile() async throws {
    _ = NSApplication.shared
    let workspace = TestWorkspace()
    let desk = workspace.desk
    defer { workspace.close() }
    let live = ProcessInfo.processInfo.environment["WHICHBIT_PROFILE_MODEL"]
    if let live {
        desk.engine.api.port = 11486
        desk.engine.model = live
        await desk.engine.refresh()
        try #require(desk.engine.ready)
    }
    let bounds = NSRect(x:0,y:0,width:965,height:672)
    let window = NSWindow(contentRect:bounds,styleMask:[.borderless],backing:.buffered,defer:false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let host = NSHostingView(rootView:Root(desk:desk).frame(width:bounds.width,height:bounds.height))
    window.contentView = host
    host.frame = bounds
    let sampler = DisplaySampler()
    let link = host.displayLink(target:sampler,selector:#selector(DisplaySampler.tick(_:)))
    defer { link.invalidate() }
    window.center()
    window.orderFrontRegardless()
    link.add(to:.main,forMode:.common)
    try await Task.sleep(for:.milliseconds(500))
    func report(_ name: String) throws {
        let gaps = sampler.gaps.sorted()
        try #require(!gaps.isEmpty)
        print("PROFILE",name,gaps.count,"p95",gaps[(gaps.count-1)*95/100],"max",gaps.last!,
              "over50",gaps.filter { $0 >= 50 }.count,"over100",gaps.filter { $0 >= 100 }.count)
        sampler.gaps.removeAll(keepingCapacity:true)
    }
    sampler.gaps.removeAll()
    desk.toggleDrawer(.studio)
    try await Task.sleep(for:.milliseconds(400))
    let prompt = "Write 20 detailed numbered paragraphs about the field survey, fog and restoration. Cite the evidence for each paragraph."
    let request = GenerationRequest(row:desk.currentRow,snapshot:desk.book,format:nil,prompt:prompt,
                                    limit:6,model:live ?? "fixture",context:8192,style:ChatStyle(),api:desk.engine.api)
    if live != nil {
        desk.generate(focus:prompt)
    } else {
        desk.start(request,clearComposer:false) { _ in
            for i in 1...160 {
                try await Task.sleep(for:.milliseconds(80))
                await MainActor.run {
                    desk.streaming.append(i.isMultiple(of:8) ? "the canopy [1].\n\n" : "Fog gathered on the branches of ")
                }
            }
            return await MainActor.run { desk.streaming.text }
        }
    }
    await desk.job?.value
    try #require(desk.book.turns.last?.question == prompt)
    try await Task.sleep(for:.milliseconds(400))
    try report("stream")
    for _ in 0..<4 {
        desk.toggleDrawer(.sources)
        try await Task.sleep(for:.milliseconds(400))
        desk.toggleDrawer(.sources)
        try await Task.sleep(for:.milliseconds(400))
        try report("drawer")
        desk.settings()
        try await Task.sleep(for:.milliseconds(400))
        desk.back()
        try await Task.sleep(for:.milliseconds(400))
        try report("settings")
        desk.fly = .search
        try await Task.sleep(for:.milliseconds(400))
        desk.back()
        try await Task.sleep(for:.milliseconds(400))
        try report("search")
    }
    #expect(desk.page == .notebook && desk.fly == nil && desk.book.turns.count == 1)
}
