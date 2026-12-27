import Foundation
import Testing
@testable import Whichbit

@MainActor private func fixture() throws -> (Desk,URL) {
    let root = URL.temporaryDirectory.appending(path:UUID().uuidString)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let desk = Desk(library:Library(folder:root))
    desk.flush()
    return (desk,root)
}

@MainActor private func ask(_ desk: Desk) -> GenerationRequest {
    GenerationRequest(row:desk.currentRow,snapshot:desk.book,format:nil,prompt:"How much fog?",
                      limit:3,model:"test",context:8192,style:ChatStyle(),api:Ollama())
}

@Test @MainActor func failedTurnAndIndependentDraft() async throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let request = ask(desk)
    desk.composerText = request.prompt
    desk.start(request,clearComposer:true) { _ in throw Problem("Offline") }
    desk.streaming = "Unverified text"
    desk.composerText = "Next draft"
    await desk.job?.value
    desk.flush()
    let reopened = Desk(library:Library(folder:root))
    #expect(reopened.question == "Next draft")
    let item = try #require(reopened.interrupted.first)
    #expect(item.prompt == request.prompt && item.partial == "Unverified text")
    #expect(reopened.book.turns.isEmpty)
    #expect(!reopened.book.markdown.contains(item.partial))
    reopened.discard(item)
    reopened.flush()
    #expect(Desk(library:Library(folder:root)).interrupted.isEmpty)
    #expect(reopened.question == "Next draft")
}

@Test @MainActor func localEditorRecoveryAndIsolation() async throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let key = desk.book.id.uuidString + "new"
    desk.drafts[key] = "My unfinished note"
    desk.importText = "Pasted material"
    desk.rememberPaste()
    desk.composerText = "Typing"
    desk.journal.flush()
    let reopened = Desk(library:Library(folder:root))
    #expect(reopened.question == "Typing" && reopened.importText == "Pasted material")
    #expect(reopened.drafts[key] == "My unfinished note")
    let backup = try reopened.store.backup(reopened.book)
    #expect(!String(decoding:backup,as:UTF8.self).contains("My unfinished note"))
    reopened.switchTo(Notebook(title:"New"),new:true)
    #expect(reopened.question.isEmpty && reopened.importText.isEmpty)
    reopened.flush()
}

@Test @MainActor func scopedControlsAndTaskDestination() async throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let ids = Set(desk.book.selected.map(\.id))
    desk.show(.generate(.quiz))
    desk.studioSelection = [try #require(ids.first)]
    #expect(desk.studioSources.count == 1 && Set(desk.book.selected.map(\.id)) == ids)
    desk.closePanel()
    #expect(desk.studioSources == ids)
    let request = ask(desk)
    desk.start(request,clearComposer:true) { _ in "A [1]" }
    #expect(desk.canStopAnswer)
    desk.startChat()
    #expect(!desk.canStopAnswer && desk.busy)
    await desk.job?.value
    #expect(desk.completedTask?.row == request.row)
    desk.reveal(request.row)
    #expect(desk.book.turns.last?.answer == "A [1]" && desk.interrupted.isEmpty)
    desk.flush()
}

@Test @MainActor func importAppliesToOriginalAndKeepsOrder() async throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let first = root.appending(path:"first.txt")
    let second = root.appending(path:"second.txt")
    try String(repeating:"A long survey. ",count:5000).write(to:first,atomically:true,encoding:.utf8)
    try "Tiny".write(to:second,atomically:true,encoding:.utf8)
    let original = desk.book.id
    desk.files([first,second,root.appending(path:"missing.txt")],width:2)
    let session = try #require(desk.imports)
    #expect(!desk.navigationBlocked && !desk.busy && desk.importing)
    desk.switchTo(Notebook(title:"Another"),new:true)
    await session.task?.value
    #expect(desk.book.sources.isEmpty)
    let saved = try desk.store.load(original)
    #expect(saved.sources.suffix(2).map(\.title) == ["first","second"])
    #expect(session.rows.last?.failure != nil && session.added == 2)
    desk.flush()
}

@Test @MainActor func cancelledRowsDoNotPublish() async throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let file = root.appending(path:"sample.txt")
    try "Stop me".write(to:file,atomically:true,encoding:.utf8)
    desk.files([file,file])
    let session = try #require(desk.imports)
    session.cancel()
    await session.task?.value
    #expect(session.rows.allSatisfy { $0.stopped })
    #expect(!desk.book.sources.contains { $0.title == "sample" })
}

@Test @MainActor func repeatedPDFSkipsExtractionAndInvalidatesOnRemoval() async throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let url = root.appending(path:"notes.pdf")
    try PrintExport.render(desk.book.outputs[0]).write(to:url)
    desk.files([url])
    await desk.imports?.task?.value
    let id = try #require(desk.book.sources.last?.id)
    desk.files([url])
    await desk.imports?.task?.value
    #expect(desk.imports?.rows.first?.duplicate == id)
    #expect(await desk.pool.extractionCount == 1)
    desk.book.sources.removeAll { $0.id == id }
    desk.files([url])
    await desk.imports?.task?.value
    #expect(await desk.pool.extractionCount == 2)
    #expect(desk.book.sources.last?.id != id)
    desk.flush()
}

@Test func bodySearchAvoidsDuplicateTitleHits() async throws {
    let body = Source(title:"Measurements",pages:[Page(label:"Page 1",text:"Morning fog sampled")])
    let title = Source(title:"Fog",pages:body.pages)
    let hits = try await SourceSearch.find("fog",in:[body,title])
    #expect(hits.count == 1 && hits[body.id] == "Morning fog sampled")
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["WHICHBIT_LIVE_STUDIO"] == "1"))
@MainActor func liveStudioWorkflows() async throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    desk.engine.api.port = 11486
    desk.engine.model = ProcessInfo.processInfo.environment["WHICHBIT_TEST_MODEL"] ?? "gemma4:12b"
    await desk.engine.refresh()
    try #require(desk.engine.ready)
    for format in Format.allCases where format != .note {
        let start = ContinuousClock.now
        let before = desk.book.outputs.count
        desk.show(.generate(format))
        desk.generate(format,focus:"Focus on the forest survey and restoration plan",limit:3,selection:desk.studioSources)
        await desk.job?.value
        print("STUDIO",format,start.duration(to:.now),desk.firstTokenMilliseconds ?? -1,desk.error ?? "ok")
        #expect(desk.book.outputs.count == before + 1)
        guard let result = desk.book.outputs.first, result.format == format else { continue }
        #expect(!result.items.isEmpty && !result.evidence.isEmpty)
        #expect(!result.csv.isEmpty && !result.markdown.isEmpty)
        #expect(try PrintExport.render(result).count > 100)
    }
    desk.flush()
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["WHICHBIT_SCAN_FIXTURE"] != nil))
@MainActor func measureTimeToFirstSource() async throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let dir = URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["WHICHBIT_SCAN_FIXTURE"]))
    let scan = dir.appending(path:"Scan.pdf")
    let tiny = dir.appending(path:"Orchid.txt")
    desk.book.sources = []
    let start = ContinuousClock.now
    desk.files([scan,tiny],width:2)
    let session = try #require(desk.imports)
    while desk.importing && desk.book.sources.isEmpty { try await Task.sleep(for:.milliseconds(1)) }
    print("FIRST READY",start.duration(to:.now),desk.book.sources.first?.title ?? "-",desk.importing)
    #expect(desk.book.sources.first?.title == "Orchid" && !desk.busy && desk.importing)
    let request = ask(desk)
    desk.start(request,clearComposer:true) { _ in "Observed [1]" }
    await session.task?.value
    await desk.job?.value
    print("MIXED FINISHED",start.duration(to:.now))
    #expect(desk.book.sources.map(\.title) == ["Scan","Orchid"])
    #expect(desk.book.turns.last?.evidence.map(\.title) == ["Orchid"])
    let retry = ContinuousClock.now
    desk.files([scan])
    await desk.imports?.task?.value
    print("DUPLICATE",retry.duration(to:.now))
    #expect(await desk.pool.extractionCount == 1)
    desk.flush()
}

@Test func discardedSaveDoesNotRetryAfterQuit() async throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let library = Library(folder:folder)
    let store = NotebookStore(library)
    let book = Notebook.sample
    store.enqueue(book,debounce:true)
    store.flush()
    #expect(store.failures[book.id] != nil)
    store.discardPendingOnExit()
    _ = try library.open()
    try await Task.sleep(for:.milliseconds(250))
    #expect(store.writes == 0 && !FileManager.default.fileExists(atPath:library.url(book.id).path))
}

@Test @MainActor func overviewIntent() throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    func isOverview(_ text: String,format: Format? = nil) -> Bool {
        GenerationRequest(row:desk.currentRow,snapshot:desk.book,format:format,prompt:text,
                          limit:3,model:"test",context:8192,style:ChatStyle(),api:Ollama()).overview
    }
    #expect(isOverview("Give me an overview"))
    #expect(isOverview("What are the main points?"))
    #expect(!isOverview("What did the gauges measure?",format:.brief))
    #expect(!isOverview("What was summarily dismissed?"))
}
