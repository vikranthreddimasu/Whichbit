import Foundation
import Testing
import SwiftUI
@testable import Whichbit

@Test @MainActor func workspaceNavigation() throws {
    let fixture = TestWorkspace()
    defer { fixture.close() }
    let desk = fixture.desk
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
    desk.toggleDrawer(.studio)
    desk.show(.generate(.cards))
    desk.closePanel()
    #expect(desk.drawer == .studio)
    desk.openLibrary()
    desk.settings()
    desk.back()
    #expect(desk.page == .library)
    desk.back()
    #expect(desk.page == .notebook)
}

@Test @MainActor func isolatedDrafts() throws {
    let fixture = TestWorkspace()
    defer { fixture.close() }
    let desk = fixture.desk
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

@Test @MainActor func readingPanelSizesAndCitations() throws {
    let fixture = TestWorkspace()
    defer { fixture.close() }
    let desk = fixture.desk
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
    let fixture = TestWorkspace()
    defer { fixture.close() }
    let desk = fixture.desk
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
    let fixture = TestWorkspace()
    defer { fixture.close() }
    let desk = fixture.desk
    #expect(WorkspaceLayout(width:1256,desk:desk).sidebar == 314)
    #expect(WorkspaceLayout(width:1920,desk:desk).sidebar == 318)
    desk.question = "Draft"
    desk.startChat()
    #expect(desk.question.isEmpty && desk.book.history?.first?.draft == "Draft")
    #expect(desk.suggestions.contains("How do redwoods get water from fog?"))
    desk.toggle(try #require(desk.book.sources.first))
    #expect(!desk.suggestions.contains("How do redwoods get water from fog?"))
    desk.book.turns = [Turn(question:"Where?",answer:"Here.",model:"test",evidence:[])]
    desk.startChat()
    #expect(desk.book.turns.isEmpty && desk.book.history?.first?.title == "Where?")
    #expect(desk.focusRequest == 2)
}

@Test @MainActor func readingHistory() throws {
    let fixture = TestWorkspace()
    defer { fixture.close() }
    let desk = fixture.desk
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
