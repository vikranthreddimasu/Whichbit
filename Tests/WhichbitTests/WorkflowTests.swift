import Foundation
import Observation
import Synchronization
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
    desk.streaming.append("Unverified text")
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
    let repetitions = Int(ProcessInfo.processInfo.environment["WHICHBIT_SCAN_RUNS"] ?? "") ?? 1
    for _ in 0..<max(1,repetitions) {
        for reversed in [false,true] { try await measureImport(reversed:reversed) }
    }
}

@MainActor private func measureImport(reversed: Bool) async throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let dir = URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["WHICHBIT_SCAN_FIXTURE"]))
    let scan = dir.appending(path:"Scan.pdf")
    let tiny = dir.appending(path:"Orchid.txt")
    desk.book.sources = []
    let start = ContinuousClock.now
    desk.files(reversed ? [tiny,scan] : [scan,tiny],width:2)
    let session = try #require(desk.imports)
    while desk.importing && desk.book.sources.isEmpty { try await Task.sleep(for:.milliseconds(1)) }
    print("FIRST READY",reversed,start.duration(to:.now),desk.book.sources.first?.title ?? "-",desk.importing)
    #expect(desk.book.sources.first?.title == "Orchid" && !desk.busy && desk.importing)
    let request = ask(desk)
    desk.start(request,clearComposer:true) { _ in "Observed [1]" }
    await session.task?.value
    await desk.job?.value
    print("MIXED FINISHED",start.duration(to:.now))
    #expect(desk.book.sources.map(\.title) == (reversed ? ["Orchid","Scan"] : ["Scan","Orchid"]))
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

@Test @MainActor func studyStateIsLocalAndClamped() throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let output = desk.book.outputs[0]
    let progress = StudyProgress(index:1,answers:[0:"local answer",100:"stale"],flipped:true,speech:2,rate:0.55)
    desk.journal.state.study = [desk.book.id:[output.id:progress]]
    desk.flush()
    let journal = RecoveryJournal(folder:root)
    let value = try #require(journal.state.study?[desk.book.id]?[output.id]?.restored(for:output))
    #expect(value.speech == 2 && value.index == 1 && value.answers == [0:"local answer"])
    #expect(value.rate == 0.55 && value.flipped)
    #expect(!String(decoding:try desk.store.backup(desk.book),as:UTF8.self).contains("local answer"))
    journal.forgetNotebook(desk.book.id)
    #expect(journal.state.study?[desk.book.id] == nil)
    journal.flush()
}

@Test @MainActor func damagedJournalIsPreservedOnRepair() throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let original = Data("damaged".utf8)
    try original.write(to:root.appending(path:".recovery-v1.json"))
    let journal = RecoveryJournal(folder:root)
    #expect(journal.issue != nil)
    journal.state.composers[desk.currentRow] = "New words"
    journal.repair()
    let files = try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)
    let copy = try #require(files.first { $0.lastPathComponent.hasPrefix(".recovery-damaged-") })
    #expect(try Data(contentsOf:copy) == original)
    #expect(RecoveryJournal(folder:root).state.composers[desk.currentRow] == "New words")
}

@Test @MainActor func returnToSetupKeepsScopeWithoutSubmitting() throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let selection = Set([desk.book.sources[0].id])
    desk.show(.generate(.quiz))
    desk.generate(.quiz,focus:"Topic",selection:selection)
    #expect(desk.page == .settings)
    desk.returnFromSetup()
    #expect(desk.page == .notebook && desk.panel?.id == Format.quiz.rawValue)
    #expect(desk.studioSources == selection && desk.book.selected.count > 1)
    #expect(!desk.busy && desk.setupReturn == nil)
}

@Test @MainActor func serialDuplicatesAndInterruptedBatch() async throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let file = root.appending(path:"notes.pdf")
    try PrintExport.render(desk.book.outputs[0]).write(to:file)
    desk.files([file,file,file],width:1)
    let session = try #require(desk.imports)
    desk.journal.flush()
    #expect(RecoveryJournal(folder:root).state.unfinished?[desk.book.id]?.count == 3)
    await session.task?.value
    #expect(session.added == 1 && session.rows.compactMap(\.duplicate).count == 2)
    #expect(await desk.pool.extractionCount == 1)
    desk.flush()
    #expect(RecoveryJournal(folder:root).state.unfinished?[desk.book.id] == nil)
}

@Test func readerSearchAndPageCoverage() async throws {
    let source = Source(title:"Field",pages:[Page(label:"1",text:"Other"),Page(label:"2",text:"Café\n\nElsewhere")])
    let rows = try await ReaderLine.prepare(source,query:"cafe")
    #expect(rows.map(\.text) == ["2","Café"])
    var row = ImportRow(url:URL(fileURLWithPath:"/sample.pdf"))
    row.receive(PageUpdate(number:1,excerpt:"",limited:true))
    row.receive(PageUpdate(number:2,excerpt:"First",limited:true))
    row.receive(PageUpdate(number:3,excerpt:"Other content here",limited:false))
    #expect(row.preview?.number == 2 && row.warnings.contains("1") && row.warnings.contains("2"))
}

@Test @MainActor func twentyFileBurstIsDurable() async throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let urls = try (0..<20).map { i in
        let file = root.appending(path:"sample-\(i).txt")
        try "Survey \(i)".write(to:file,atomically:true,encoding:.utf8)
        return file
    }
    let before = desk.store.writes
    desk.files(urls)
    await desk.imports?.task?.value
    let saved = try Library(folder:root).load(desk.book.id)
    #expect(saved.sources.suffix(20).map(\.title) == urls.map { $0.deletingPathExtension().lastPathComponent })
    print("BURST WRITES",desk.store.writes-before)
    #expect(desk.store.writes-before < 20)
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["WHICHBIT_BENCHMARK"] == "1"))
func largeNotebookWorkflows() async throws {
    let root = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let library = Library(folder:root)
    _ = try library.open()
    var book = Notebook.sample
    let evidence = book.outputs[0].evidence
    book.sources += (1...1000).map { Source(title:"Document \($0)",pages:[Page(label:"Text",text:"tag-\($0)-end")]) }
    let start = ContinuousClock.now
    let hits = try await SourceSearch.find("tag-999-end",in:book.sources)
    #expect(hits.count == 1)
    print("BENCH source search",book.sources.count,start.duration(to:.now))
    for count in [50,200,500] {
        book.turns = (0..<count).map { Turn(question:"Prompt \($0)",answer:String(repeating:"Fact [1]. ",count:150),model:"fixture",evidence:evidence) }
        let write = ContinuousClock.now
        try library.save(book)
        print("BENCH save",count,write.duration(to:.now),try Data(contentsOf:library.url(book.id)).count)
        #expect(try library.load(book.id).turns.count == count)
    }
}

@Test @MainActor func exportAndRestorePreserveCompletedWorkOnly() async throws {
    let (desk,root) = try fixture()
    defer { try? FileManager.default.removeItem(at:root) }
    let request = ask(desk)
    desk.start(request,clearComposer:true) { _ in "Fog drip [1]" }
    await desk.job?.value
    let persisted = try Library(folder:root).load(desk.book.id)
    let answer = try #require(persisted.turns.last)
    #expect(answer.id == request.id && answer.citationSummary.coverage?.contains("1 cited") == true)
    desk.book.chatDraft = "Unsubmitted"
    desk.book.history = [ConversationLog(turns:[],draft:"Private history draft")]
    let url = root.appending(path:"backup.folio")
    try desk.store.backup(desk.book).write(to:url)
    let original = desk.book.id
    desk.restoreCopy(url)
    await desk.restoring?.value
    #expect(desk.book.id != original && desk.book.turns.last?.id == answer.id)
    #expect(desk.book.chatDraft == nil && desk.book.history?.first?.draft == nil)
    desk.flush()
}

@Test @MainActor func transcriptIgnoresPacketsAndPreservesRequestIdentity() {
    let workspace = TestWorkspace()
    defer { workspace.close() }
    let desk = workspace.desk
    let previous = Turn(question:"Earlier",answer:"A",model:"fixture",evidence:[])
    let request = InterruptedRequest(id:UUID(),row:desk.currentRow,prompt:"Question",format:nil,
                                     sources:[],limit:3,model:"fixture",singleSource:false)
    desk.book.turns = [previous]
    desk.journal.state.requests.append(request)
    desk.pending = request.prompt
    desk.requestID = request.id
    let ids = [previous.id,request.id]
    let invalidated = Mutex(false)
    let rows = withObservationTracking {
        ChatTranscript(desk:desk).map(\.id)
    } onChange: {
        invalidated.withLock { $0 = true }
    }
    #expect(rows == ids)
    desk.streaming.append("First")
    desk.streaming.append(" packet")
    #expect(!invalidated.withLock { $0 })

    desk.requestID = nil
    let stopped = ChatTranscript(desk:desk)
    #expect(stopped.map(\.id) == ids)
    guard case .interrupted = stopped.last else { Issue.record("Missing recovery row"); return }

    desk.requestID = request.id
    desk.book.turns.append(Turn(id:request.id,question:request.prompt,answer:"Done",model:"fixture",evidence:[]))
    let completed = ChatTranscript(desk:desk)
    #expect(completed.map(\.id) == ids)
    guard case .answer(let turn,false) = completed.last else { Issue.record("Missing final answer"); return }
    #expect(turn.answer == "Done")
}

@Test func streamedParagraphBoundaries() {
    var stream = StreamedAnswer()
    var expected = ""
    for fragment in ["", "Fog [1]", "\n", "\n", "**树", "🌲**", "\n\n\n", "\nNext", "\r\n", "\n", "e", "\u{301}", " end\n\n"] {
        let old = stream
        stream.append(fragment)
        #expect(old.text == expected)
        expected += fragment
        #expect(stream.text == expected)
        #expect(stream.paragraphs == expected.components(separatedBy:"\n\n"))
    }
}

@Test func backgroundTitleResultsKeepOrder() async throws {
    var active = Notebook.sample
    active.chatDraft = "An unsent draft"
    var other = Notebook.sample
    other.id = UUID()
    let others = [NotebookSummary(other)]
    for query in ["", "Redwood", "fog", "An unsent draft", "missing-query"] {
        let expected = LibraryHit.titles(query,in:[NotebookSummary(active)] + others)
        let actual = try await LibraryHit.titleResults(query,active:active,others:others)
        #expect(actual.map(\.id) == expected.map(\.id))
        #expect(actual.map(\.title) == expected.map(\.title))
    }
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["WHICHBIT_BENCHMARK"] == "1"))
func paragraphPreparationBenchmark() {
    let fragments = (0..<600).map { $0.isMultiple(of:6) ? "canopy [1].\n\n" : "Fog over the forest 🌲 " }
    var text = ""
    var baseline = 0
    let full = ContinuousClock().measure {
        for fragment in fragments {
            text += fragment
            baseline += text.components(separatedBy:"\n\n").count
        }
    }
    var snapshot = StreamedAnswer()
    var published = snapshot
    var incremental = 0
    let elapsed = ContinuousClock().measure {
        for fragment in fragments {
            withExtendedLifetime(published) { snapshot.append(fragment) }
            published = snapshot
            incremental += published.paragraphs.count
        }
    }
    #expect(baseline == incremental)
    #expect(published.text == text)
    #expect(published.paragraphs == text.components(separatedBy:"\n\n"))
    print("PARAGRAPHS 600 updates full",full,"incremental",elapsed)
}
