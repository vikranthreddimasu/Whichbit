import Foundation
import Testing
import SwiftUI
@testable import Whichbit

@Test @MainActor func workspaceNavigation() throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let desk = Desk(library:Library(folder:folder))
    defer { desk.flush() }
    let source = try #require(desk.book.sources.first)
    desk.show(.source(source.id),query:"fog")
    desk.large = true
    desk.settings(.models)
    desk.openFly(.models)
    desk.back()
    #expect(desk.fly == nil && desk.page == .settings)
    desk.back()
    #expect(desk.page == .notebook && desk.readerQuery == "fog")
    desk.back()
    #expect(!desk.large && desk.panel?.id == source.id.uuidString)
    desk.back()
    #expect(desk.panel == nil)
    let output = try #require(desk.book.outputs.first)
    desk.show(.output(output.id))
    desk.outputPassage = 1
    desk.back()
    #expect(desk.outputPassage == nil && desk.panel != nil)
    desk.closePanel()
    desk.toggleStudio()
    desk.show(.generate(.cards))
    desk.closePanel()
    #expect(desk.showStudio)
    desk.openLibrary()
    desk.settings()
    desk.back()
    #expect(desk.page == .library)
    desk.back()
    #expect(desk.page == .notebook)
}

@Test @MainActor func isolatedDrafts() throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let library = Library(folder:folder)
    let desk = Desk(library:library)
    defer { desk.flush() }
    let first = desk.book
    desk.question = "A draft question"
    desk.importText = "A private text draft"
    desk.importTitle = "First"
    desk.switchTo(Notebook(title:"Second"))
    #expect(desk.importText.isEmpty && desk.question.isEmpty)
    desk.switchTo(first)
    #expect(desk.importText == "A private text draft")
    #expect(desk.question == "A draft question")
}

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
    let turn = Turn(question:"How does fog reach the forest floor?",answer:"Water condenses on redwood needles and falls in droplets. During one rainless week, the gauges collected **12 mm** beneath the canopy [2].",model:"gemma4:12b",evidence:refs)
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
            let host = NSHostingView(rootView:Root(desk:desk).environment(\.colorScheme,dark ? .dark:.light).frame(width:width,height:height))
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
        desk.showStudio = false
        desk.engine.online = true
        desk.engine.models = [LocalModel(name:"gemma4:12b",size:8021618699)]
        desk.engine.model = "gemma4:12b"
        if ProcessInfo.processInfo.environment["WHICHBIT_WEBSITE"] == "1" {
            desk.settingUp = true
            desk.engine.models = []
            try await capture("first-run",width:965,height:620)
            desk.explorer.goal = .compare
            try await capture("first-compare",width:1260,height:806)
            desk.engine.activity = .downloading("gpt-oss:20b")
            desk.engine.status = "Current file · 3 GB of 13.79 GB"
            desk.engine.progress = 0.22
            try await capture("first-download",width:965,height:620)
            desk.engine.activity = nil
            desk.engine.progress = nil
            desk.engine.status = ""
            desk.explorer.goal = .everyday
            desk.settingUp = false
            guard dark else { continue }
            desk.engine.models = [LocalModel(name:"gemma4:12b",size:8021618699)]
            desk.isFullScreen = true
            desk.inspectorWidth = 460
            desk.book.turns = [
                Turn(question:"Where did the team find ferns?",answer:"High in the old redwoods. Fallen needles collect in the forks of their branches, forming small pockets of soil where leatherleaf ferns grow [1].",model:"gemma4:12b",evidence:refs),
                turn,
                Turn(question:"Was the clearing wet too?",answer:"The gauge in the clearing stayed dry. Both gauges were out for the same week in July, so the team could compare them directly [2].",model:"gemma4:12b",evidence:refs)
            ]
            func desktop(_ name:String) async throws {
                try await capture(name,width:1920,height:1080)
            }
            desk.show(.passages(refs,2,turn.id))
            try await desktop("citations")
            desk.closePanel()
            desk.showStudio = true
            try await desktop("studio")
            desk.show(.output(sample.outputs[0].id))
            try await desktop("Flashcards")
            desk.closePanel()
            desk.engine.models = []
            desk.settings(.models)
            try await desktop("setup")
            continue
        }
        try await capture("home",width:1270,height:865)
        desk.isFullScreen = true
        try await capture("desktop",width:1920,height:1080)
        desk.fly = .welcomeBooks
        try await capture("welcome-switcher",width:1920,height:1080)
        desk.fly = nil
        desk.isFullScreen = false
        try await capture("compact",width:965,height:620)
        desk.showSources = false
        try await capture("focus",width:1120,height:760)
        desk.showSources = true
        desk.book.title = "Preliminary research on fog, drought and coastal forest resilience"
        desk.select(UUID())
        desk.showStudio = true
        try await capture("no-selection",width:985,height:620)
        desk.showStudio = false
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
        for (menu,name) in [(Fly.models,"models"),(.composerAdd,"add"),(.suggestions,"suggestions"),(.sidebarBooks,"switcher"),(.books,"books"),(.actions,"actions"),(.row(sample.sources[0].id),"source-menu")] {
            desk.fly = menu
            try await capture(name)
        }
        desk.question = "Compare the canopy and forest floor readings.\nWhich observations come from the same week?"
        desk.fly = .models
        try await capture("draft")
        desk.question = ""
        desk.fly = .scope
        try await capture("selection")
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
        browser.index = .init(date:Date().addingTimeInterval(-120),items:CatalogFixture.families)
        browser.open = true
        try await capture("directory",width:1260,height:806)
        browser.query = "languages"
        try await capture("browse-search",width:965,height:620)
        browser.clear()
        browser.enter(CatalogFixture.families[0])
        browser.versions = .init(date:Date(),items:CatalogFixture.versions)
        try await capture("variants",width:965,height:620)
        browser.showAll = true
        browser.warning = "qwen3:32b"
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
        desk.job = Task {}
        try await capture("waiting")
        desk.job = nil; desk.activity = ""; desk.pending = ""
        desk.show(.source(sample.sources[1].id),query:"millimeters")
        try await capture("reader",width:1270)
        desk.closePanel()
        desk.showStudio = true
        try await capture("studio")
        desk.show(.generate(.cards))
        try await capture("generate",width:965,height:620)
        desk.showStudio = false
        desk.show(.note(turn))
        try await capture("new-note")
        desk.show(.paste)
        try await capture("paste")
        desk.closePanel()
        desk.fly = .composerAdd
        desk.showLinkEntry()
        try await capture("link")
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
        desk.showStudio = true
        desk.studioNotes = true
        try await capture("saved")
        desk.studioNotes = false
        desk.showStudio = false
        desk.error = "The selected file has no readable text. Try a clearer scan or paste the transcript."
        try await capture("error")
        desk.error = nil
    }
}

@Test @MainActor func readingPanelSizesAndCitations() throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let desk = Desk(library:Library(folder:folder))
    defer { desk.flush() }
    let turn = UUID()
    let refs = try #require(desk.book.outputs.first?.evidence)
    desk.show(.passages(refs,2,turn))
    #expect(desk.activeCitation(for:turn) == 2)
    #expect(desk.activeCitation(for:UUID()) == nil)
    desk.focusPassage(3)
    desk.focusPassage(refs.count+1)
    #expect(desk.activeCitation(for:turn) == 3)
    #expect(!WorkspaceLayout(width:965,desk:desk).fitsSidebar)
    #expect(WorkspaceLayout(width:1280,desk:desk).fitsSidebar)
    #expect(WorkspaceLayout(width:1550,desk:desk).inspector <= 418)
    desk.inspectorWidth = 980
    for width in stride(from:965,through:1920,by:15) {
        let layout = WorkspaceLayout(width:CGFloat(width),desk:desk)
        let remaining = CGFloat(width) - (layout.fitsSidebar ? layout.sidebar:0) - layout.inspector
        #expect(remaining >= 448)
    }
    desk.show(.generate(.cards))
    #expect(desk.inspectorWidth == nil)
    desk.fly = .composerAdd
    desk.showLinkEntry()
    #expect(desk.fly == .web)
    desk.back()
    #expect(desk.fly == .composerAdd)
    desk.back()
    #expect(desk.fly == nil && desk.panel != nil)
}

// Borderless renders cannot catch an AppKit toolbar covering the workspace.
// Simulate notifications on an actual titled window without switching Spaces.
@Test(.enabled(if:ProcessInfo.processInfo.environment["WHICHBIT_SNAPSHOTS"] != nil))
@MainActor func fullScreenToolbar() async throws {
    _ = NSApplication.shared
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    let desk = Desk(library:Library(folder:folder))
    defer { desk.flush(); try? FileManager.default.removeItem(at:folder) }
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:1120,height:700),
                          styleMask:[.titled,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let layout = TitlebarLayout.Layout()
    layout.desk = desk
    window.contentView = layout
    await Task.yield()
    #expect(window.toolbar != nil)
    for _ in 0..<2 {
        NotificationCenter.default.post(name:NSWindow.willEnterFullScreenNotification,object:window)
        #expect(window.toolbar == nil)
        #expect(desk.isFullScreen)
        NotificationCenter.default.post(name:NSWindow.didEnterFullScreenNotification,object:window)
        #expect(window.toolbar == nil)
        NotificationCenter.default.post(name:NSWindow.didExitFullScreenNotification,object:window)
        #expect(window.toolbar != nil)
        #expect(!desk.isFullScreen)
    }
    window.contentView = nil
    NotificationCenter.default.post(name:NSWindow.willEnterFullScreenNotification,object:window)
    #expect(!desk.isFullScreen)
}

@Test @MainActor func chatDock() throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    let desk = Desk(library:Library(folder:folder))
    defer { desk.flush(); try? FileManager.default.removeItem(at:folder) }
    #expect(WorkspaceLayout(width:1920,desk:desk).sidebar == 318)
    desk.question = "Draft"
    desk.startChat()
    #expect(desk.question == "Draft")
    #expect(desk.suggestions.contains("How do redwoods get water from fog?"))
    desk.toggle(try #require(desk.book.sources.first))
    #expect(!desk.suggestions.contains("How do redwoods get water from fog?"))
    desk.book.turns = [Turn(question:"Where?",answer:"Here.",model:"test",evidence:[])]
    desk.startChat()
    #expect(desk.book.turns.isEmpty && desk.book.history?.first?.title == "Where?")
    #expect(desk.focusRequest == 2)
}

@Test @MainActor func readingHistory() throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    let desk = Desk(library:Library(folder:folder))
    defer { desk.flush(); try? FileManager.default.removeItem(at:folder) }
    let first = desk.book.sources[0].id
    let second = desk.book.sources[1].id
    let saved = desk.book.outputs[0].id
    desk.question = "Keep my draft"
    #expect(!desk.canNavigate(.back))
    desk.show(.source(first),query:"canopy")
    desk.show(.output(saved))
    desk.focusPassage(1)
    desk.navigate(.back)
    #expect(desk.panel?.id == first.uuidString && desk.readerQuery == "canopy")
    desk.navigate(.back)
    #expect(desk.panel == nil && !desk.canNavigate(.back))
    desk.navigate(.forward)
    desk.navigate(.forward)
    #expect(desk.panel?.id == saved.uuidString && desk.outputPassage == 1)
    desk.navigate(.back)
    desk.show(.source(second))
    #expect(!desk.canNavigate(.forward))
    desk.book.sources.removeAll { $0.id == first }
    desk.navigate(.back)
    #expect(desk.panel == nil && desk.question == "Keep my draft")
    desk.show(.paste)
    #expect(!desk.canNavigate(.back) && !desk.canNavigate(.forward))
    desk.closePanel()
    desk.switchTo(Notebook(title:"Another notebook"))
    #expect(!desk.canNavigate(.back) && !desk.canNavigate(.forward))
}
