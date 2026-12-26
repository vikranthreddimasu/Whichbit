import Foundation
import Testing
@testable import Whichbit

@Test @MainActor func projectRoundTrip() throws {
    let directory = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:directory) }
    let library = Library(folder:directory)
    _ = try library.open()
    var legacy = Notebook.sample
    let refs = legacy.outputs[0].evidence
    let turn = Turn(question:"Fog?",answer:"Needles [1]",model:"local",evidence:refs)
    let past = ConversationLog(turns:[turn])
    legacy.history = [past]
    legacy.turns = [Turn(question:"Rain?",answer:"Dry [2]",model:"local",evidence:refs)]
    let data = try JSONEncoder().encode(legacy)
    #expect(!String(decoding:data,as:UTF8.self).contains("activeChatID"))
    try data.write(to:library.url(legacy.id))
    let desk = Desk(library:library)
    let original = desk.book.chatID
    desk.question = "Rain draft"
    desk.startChat()
    let fresh = desk.book.chatID
    #expect(desk.question.isEmpty && desk.book.turns.isEmpty)
    desk.question = "Canopy draft"
    desk.openChat(past.id,in:legacy.id)
    #expect(desk.book.turns.first?.id == turn.id)
    desk.editChat(past.id,name:"Fog survey",pin:true)
    desk.question = "Fog draft"
    desk.openChat(original,in:legacy.id)
    #expect(desk.question == "Rain draft")
    #expect(desk.book.turns.first?.id == legacy.turns.first?.id)
    desk.toggle(legacy.sources[0])
    desk.openChat(fresh,in:legacy.id)
    #expect(desk.question == "Canopy draft")
    #expect(!desk.book.sources[0].selected)
    desk.flush()
    let reopened = Desk(library:library)
    defer { reopened.flush() }
    #expect(reopened.question == "Canopy draft")
    #expect(reopened.book.chats.count == 3)
    #expect(reopened.book.chats.first?.title == "Fog survey")
    reopened.openChat(past.id,in:legacy.id)
    #expect(reopened.question == "Fog draft")
    #expect(reopened.book.turns.first?.evidence == refs)
    #expect(reopened.book.outputs.map(\.id) == legacy.outputs.map(\.id))
    reopened.deleteChat(past.id)
    #expect(Set(reopened.book.chats.map(\.id)) == [original,fresh])
    #expect(reopened.book.sources.map(\.id) == legacy.sources.map(\.id))
    #expect(reopened.book.outputs[0].evidence == refs)
}

@Test func projectSearch() {
    var books = (0..<32).map { Notebook(title:"Project \($0)") }
    for i in books.indices {
        books[i].history = (0..<12).map { n in
            ConversationLog(turns:[Turn(question:"Read \(n)",answer:"Text \(i).\(n).",model:"local",evidence:[])])
        }
        books[i].sources = (0..<80).map { n in
            Source(title:"Research \(n)",pages:[Page(label:"Page 1",text:"Finding \(i).\(n).")])
        }
    }
    let chat = books[29].history![7]
    let hits = LibraryHit.search("text 29.7.",in:books)
    #expect(hits.count == 1)
    #expect(hits.first?.id.target == .chat(chat.id,chat.turns[0].id))
    #expect(LibraryHit.search("Finding 31.79.",in:books).first?.id.target == .source(books[31].sources[79].id,"Finding 31.79."))
    #expect(LibraryHit.search("Research",in:books).count == 2560)
    #expect(LibraryHit.search("Read ",in:books).count == 384)
    var copy = books[0]
    copy.id = UUID()
    #expect(Set(LibraryHit.search("Finding 0.1.",in:[books[0],copy]).map(\.id)).count == 2)
}

@Test @MainActor func projectDrawers() throws {
    let fixture = TestWorkspace()
    defer { fixture.close() }
    let desk = fixture.desk
    desk.toggleDrawer(.sources)
    desk.show(.source(desk.book.sources[0].id))
    desk.back()
    #expect(desk.drawer == .sources && desk.panel == nil)
    desk.toggleDrawer(.studio)
    desk.show(.output(desk.book.outputs[0].id))
    desk.focusPassage(1)
    desk.back()
    #expect(desk.outputPassage == nil && desk.panel != nil)
    desk.back()
    #expect(desk.drawer == .studio && desk.studioNotes)
    desk.toggleDrawer(.sources)
    #expect(!WorkspaceLayout(width:965,desk:desk).fitsSidebar)
    #expect(WorkspaceLayout(width:1280,desk:desk).fitsSidebar)
    desk.back()
    #expect(desk.drawer == nil && desk.panel == nil)
}

@Test @MainActor func navigateChatsAndDrafts() throws {
    let fixture = TestWorkspace()
    defer { fixture.close() }
    let desk = fixture.desk
    let first = desk.book.chatID
    desk.question = "First draft"
    desk.startChat()
    let second = desk.book.chatID
    desk.question = "Second draft"
    desk.show(.source(desk.book.sources[0].id),query:"fog")
    desk.navigate(.back)
    #expect(desk.book.chatID == second && desk.panel == nil)
    desk.navigate(.back)
    #expect(desk.book.chatID == first && desk.question == "First draft")
    desk.navigate(.forward)
    #expect(desk.book.chatID == second && desk.question == "Second draft")
    desk.navigate(.forward)
    #expect(desk.readerQuery == "fog" && desk.drawer == .sources)
}

@Test @MainActor func filteredSourceSelection() throws {
    let fixture = TestWorkspace()
    defer { fixture.close() }
    let desk = fixture.desk
    let subset = Set(desk.book.sources.prefix(2).map(\.id))
    let all = desk.book.sources.count
    desk.selectMatches(subset,included:false)
    #expect(desk.book.selected.count == all - 2)
    #expect(desk.book.selected.allSatisfy { !subset.contains($0.id) })
    desk.selectMatches(subset,included:true)
    #expect(desk.book.selected.count == all)
}

@Test @MainActor func inactiveChatMenuKeepsWorkspace() async throws {
    let fixture = TestWorkspace()
    defer { fixture.close() }
    let desk = fixture.desk
    let original = desk.book.id
    let past = ConversationLog(turns:[],name:"Fieldwork",draft:"Keep these notes")
    var other = Notebook(title:"Archive")
    other.history = [past]
    desk.switchTo(other,new:true)
    desk.question = "Old draft"
    desk.switchTo(try #require(desk.others.first))
    desk.question = "Unsent"
    let reader = desk.book.sources[0].id
    desk.show(.source(reader))
    let target = ChatRowID(notebook:other.id,chat:past.id)
    desk.editChat(target,name:"Survey",pin:true)
    await desk.inactiveEdit?.value
    #expect(desk.chat(at:target)?.title == "Survey")
    #expect(desk.chat(at:target)?.pinned == true)
    desk.deleteChat(ChatRowID(notebook:other.id,chat:other.chatID))
    await desk.inactiveEdit?.value
    #expect(desk.book.id == original && desk.question == "Unsent")
    #expect(desk.panel?.id == reader.uuidString)
    desk.flush()
    let saved = try Notebook.decode(Data(contentsOf:fixture.library.url(other.id)))
    #expect(saved.chatDraft == "Keep these notes" && saved.chatID == past.id)
    desk.switchTo(try #require(desk.others.first))
    #expect(desk.question == "Keep these notes")
}

@Test @MainActor func cycleChatsInSidebarOrder() throws {
    let fixture = TestWorkspace()
    defer { fixture.close() }
    let desk = fixture.desk
    desk.editChat(desk.book.chatID,name:"One")
    let pinned = ConversationLog(turns:[],name:"Two",pinned:true)
    desk.book.history = [pinned]
    desk.question = "My draft"
    for _ in 0..<3 {
        desk.moveChat(-1)
        #expect(desk.book.chatID == pinned.id && desk.question.isEmpty)
        desk.moveChat(1)
        #expect(desk.book.chatName == "One" && desk.question == "My draft")
    }
}

@Test @MainActor func workspacePreferencesAreIsolated() async throws {
    let suite = UUID().uuidString
    let first = try #require(UserDefaults(suiteName: suite))
    let second = try #require(UserDefaults(suiteName: suite + ".other"))
    defer {
        first.removePersistentDomain(forName: suite)
        second.removePersistentDomain(forName: suite + ".other")
    }
    let fixture = TestWorkspace(preferences: first)
    defer { fixture.close() }
    let desk = fixture.desk
    let sampleID = desk.book.id
    let project = Notebook(title: "Fieldwork")
    desk.switchTo(project, new: true)
    desk.engine.model = "gemma4:12b"
    desk.engine.context = 4096
    desk.flush()

    let other = Desk(library: fixture.library, preferences: second)
    #expect(other.engine.model.isEmpty)
    #expect(other.engine.context == 8192)
    await other.catalogTask?.value
    other.switchTo(try #require(other.others.first { $0.id == sampleID }))
    other.engine.model = "gpt-oss:20b"
    other.flush()

    let reopened = Desk(library: fixture.library, preferences: first)
    #expect(reopened.book.id == project.id)
    #expect(reopened.engine.model == "gemma4:12b")
    #expect(reopened.engine.context == 4096)
    #expect(second.string(forKey: "notebook") == sampleID.uuidString)
}
