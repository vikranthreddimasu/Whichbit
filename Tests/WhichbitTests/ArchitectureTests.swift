import Foundation
import Darwin
import Testing
@testable import Whichbit

private func fixture(_ count: Int) -> Notebook {
    var book = Notebook(title:"Temporary field notes")
    book.sources = (0..<count).map { n in
        let text = String(repeating:"Coastal redwoods collect fog during July at field station \(n). ",count:16_000)
        return Source(title:"Report \(n)",pages:[Page(label:"Text",text:text)])
    }
    return book
}

@Test func passageParity() async throws {
    var book = Notebook.sample
    book.sources.append(Source(title:"Survey",pages:[
        Page(label:"Table",text:String(repeating:"July,12毫米,వర్షం,लाभ\n",count:200)),
        Page(label:"Scan",text:"R3dw00ds 1|2 m.m. \n fog! 🌲")
    ]))
    let index = PassageIndex()
    for iteration in 0..<6 {
        switch iteration {
        case 1: book.sources[0].selected = false
        case 2: book.sources[1].title = "Revised survey"
        case 3: book.sources.removeFirst()
        case 4: book.id = UUID()
        case 5: book.sources = [book.sources.last!]
        default: break
        }
        for query in ["July fog","Revised survey","వర్షం","absent",""] {
            for overview in [true,false] {
                let reference = Retrieval.rank(book.selected.flatMap(Retrieval.passages),query:query,budget:4300,overview:overview)
                let hits = try await index.search(book,query:query,budget:4300,overview:overview)
                #expect(hits == reference)
                if iteration == 0 {
                    let tiny = try await PassageIndex(limit:1).search(book,query:query,budget:4300,overview:overview)
                    #expect(tiny == reference)
                }
            }
        }
        if iteration < 4 { #expect(await index.builds == 6) }
    }
    await index.clear()
    let cancelled = Task { try await index.search(book,query:"test",budget:4000,overview:false) }
    cancelled.cancel()
    _ = try? await cancelled.value
}

@Test func contextAndCitations() throws {
    let refs = (0..<18).map { i in Evidence(source:UUID(),title:"Station \(i)",location:"p1",text:String(repeating:i == 0 ? "Canopy " : "水分 🌲",count:180)) }
    let long = Turn(question:String(repeating:"測",count:400),answer:String(repeating:"?",count:800),model:"stub",evidence:[])
    let plan = try ContextPlan(format:nil,focus:"Summarize",evidence:refs,history:[long,long],context:4096,limit:3,style:ChatStyle())
    #expect(plan.estimatedTokens + ContextPlan.output(4096) <= 4096)
    #expect(plan.evidence.count < refs.count)
    for (i,ref) in plan.evidence.enumerated() {
        #expect(refs[i].text.hasPrefix(ref.text))
        #expect(plan.messages.last?["content"]?.contains("[\(i+1)] \(ref.title)\n\(ref.text)") == true)
    }
    #expect(throws:Problem.self) { try ContextPlan(format:nil,focus:String(repeating:"水",count:1800),evidence:refs,history:[],context:4096,limit:1,style:ChatStyle()) }
}

@Test func storeCoalescesAndRecovers() throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let library = Library(folder:folder)
    let store = NotebookStore(library)
    var book = Notebook.sample
    for n in 1...100 {
        book.sources[0].selected.toggle()
        book.chatDraft = "revision \(n)"
        store.enqueue(book,debounce:true)
    }
    #expect(try store.load(book.id).chatDraft == "revision 100")
    store.flush()
    #expect(store.failures[book.id] != nil)
    _ = try library.open()
    store.flush()
    #expect(store.failures.isEmpty && store.writes == 1)
    #expect(try library.load(book.id).chatDraft == "revision 100")
    try Data("corrupt".utf8).write(to:library.catalogURL(book.id))
    #expect(try library.summary(book.id).title == book.title)
    book.title = "Changed externally"
    try JSONEncoder().encode(book).write(to:library.url(book.id),options:.atomic)
    #expect(try library.summary(book.id).title == "Changed externally")
}

@Test @MainActor func lazyCatalogAndSearch() async throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let library = Library(folder:folder)
    _ = try library.open()
    var book = Notebook.sample
    book.title = "A history of fog"
    book.chatDraft = "Draft note"
    try library.save(book)
    try library.save(Notebook(title:"Other"))
    let desk = Desk(library:library)
    #expect(desk.others.isEmpty)
    await desk.catalogTask?.value
    #expect(desk.catalog.count == 2)
    let titles = LibraryHit.titles("istory",in:desk.catalog)
    #expect(titles.first?.id.book == book.id)
    let summary = try #require(desk.catalog.first { $0.id == book.id })
    desk.openNotebook(summary)
    await desk.opening?.value
    #expect(desk.question == "Draft note")
    #expect(desk.book.sources.first?.text == book.sources.first?.text)
    desk.flush()
}

@MainActor private func request(_ desk: Desk, format: Format? = nil) -> GenerationRequest {
    GenerationRequest(row:desk.currentRow,snapshot:desk.book,format:format,prompt:"July fog",limit:3,model:"test",context:8192,style:ChatStyle(),api:Ollama())
}

@Test @MainActor func generationDestination() async throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let desk = Desk(library:Library(folder:folder))
    let original = request(desk)
    desk.start(original,clearComposer:true) { _ in "12 mm [1]" }
    desk.startChat()
    #expect(desk.currentRow != original.row)
    desk.question = "Another draft"
    #expect(desk.visiblePending.isEmpty)
    await desk.job?.value
    #expect(desk.book.turns.isEmpty && desk.question == "Another draft")
    #expect(desk.book.history?.first?.turns.last?.answer == "12 mm [1]")
    desk.openChat(original.row.chat,in:original.row.notebook)
    let next = request(desk)
    desk.start(next,clearComposer:true) { _ in "Second answer [1]" }
    desk.switchTo(Notebook(title:"Different project"),new:true)
    desk.question = "Stay here"
    await desk.job?.value
    desk.flush()
    #expect(desk.question == "Stay here" && desk.book.turns.isEmpty)
    let saved = try desk.store.library.load(original.row.notebook)
    #expect(saved.turns.last?.answer == "Second answer [1]")
    #expect(saved.chatDraft == nil && saved.history?.first?.draft == "Another draft")
    var deleted = saved
    deleted.activeChatID = UUID()
    let stale = try await next.prepareResult("Stale",evidence:[])
    #expect(throws:Problem.self) { try next.apply(stale,to:&deleted,recovery:nil) }
}

@Test @MainActor func cancelledPromptAndStudio() async throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let desk = Desk(library:Library(folder:folder))
    let original = request(desk)
    desk.start(original,clearComposer:true) { _ in "Ignored" }
    desk.flush()
    #expect(try desk.store.library.load(desk.book.id).chatDraft == original.prompt)
    desk.job?.cancel()
    await desk.job?.value
    #expect(desk.question == original.prompt && desk.book.turns.isEmpty)
    desk.start(request(desk,format:.brief),clearComposer:false) { _ in
        #"{"title":"Finding","items":[{"heading":"Fog","detail":"12 mm","citation":1}]}"#
    }
    desk.switchTo(Notebook(title:"Other"),new:true)
    await desk.job?.value
    desk.flush()
    #expect(desk.book.outputs.isEmpty)
    #expect(try desk.store.library.load(original.row.notebook).outputs.first?.title == "Finding")
}

@Test func orderedImport() async throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:folder) }
    let urls = ["one.md","two.txt"].map { folder.appending(path:$0) }
    for url in urls { try Data(url.lastPathComponent.utf8).write(to:url) }
    let result = await Importer.batch(urls)
    #expect(try result.map { try $0.get().title } == ["one","two"])
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["WHICHBIT_BENCHMARK"] == "1"))
func architectureBenchmark() async throws {
    func peak() -> Int {
        var usage = rusage()
        _ = getrusage(RUSAGE_SELF,&usage)
        return Int(usage.ru_maxrss)
    }
    let book = fixture(8)
    print("BENCH peak RSS bytes before index",peak())
    let index = PassageIndex()
    let clock = ContinuousClock()
    let start = clock.now
    let hits = try await index.search(book,query:"July fog",budget:10984,overview:false)
    print("BENCH cold",start.duration(to:clock.now),"peak RSS",peak())
    let passages = book.selected.flatMap(Retrieval.passages)
    let baseline = clock.now
    let expected = Retrieval.rank(passages,query:"July fog",budget:10984,overview:false)
    print("BENCH reference",baseline.duration(to:clock.now))
    #expect(hits == expected)
    var samples = [Duration]()
    for n in 0..<30 {
        let query = ["July fog","station","redwoods","absent","coastal"][n%5] + " \(n)"
        let begin = clock.now
        _ = try await index.search(book,query:query,budget:10984,overview:n%3 == 0)
        samples.append(begin.duration(to:clock.now))
    }
    print("BENCH warm p95",samples.sorted()[28],"builds",await index.builds)
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let library = Library(folder:folder)
    _ = try library.open()
    for n in 0..<32 {
        var copy = fixture(1)
        copy.title = "Notes \(n)"
        try library.save(copy)
    }
    let full = clock.now
    let total = try library.open().0.count
    print("BENCH eager open",total,full.duration(to:clock.now))
    let open = clock.now
    let (_,ids,_) = try library.inventory(previous:nil)
    print("BENCH inventory and active",open.duration(to:clock.now))
    let summaries = try ids.map(library.summary)
    let title = clock.now
    _ = LibraryHit.titles("Notes",in:summaries)
    print("BENCH titles",title.duration(to:clock.now))
    let search = clock.now
    for id in ids { _ = try LibraryHit.search("zebra",in:[library.load(id)]) }
    print("BENCH remaining 31 body misses",search.duration(to:clock.now))
    let inputs = ["a.txt","b.md"].map { folder.appending(path:$0) }
    for url in inputs { try Data(book.sources[0].pages[0].text.utf8).write(to:url) }
    let one = clock.now
    for url in inputs { _ = try await Importer.file(url) }
    print("BENCH serial import",one.duration(to:clock.now))
    let pair = clock.now
    let loaded = await Importer.batch(inputs)
    print("BENCH two files",pair.duration(to:clock.now),"peak RSS",peak())
    #expect(loaded.count == 2)
    for repeated in [true,false] {
        var copy = book
        for n in 0..<50 {
            let evidence = repeated ? hits : Array(passages[(n*8)..<(n*8+8)])
            copy.turns.append(Turn(question:"Question \(n)",answer:"Result [1]",model:"fixture",evidence:evidence))
            copy.outputs.append(Output(title:"Note \(n)",format:.brief,items:[Item(heading:"Item",detail:"Detail",citation:1)],evidence:evidence))
        }
        print("BENCH bytes repeated",repeated,try JSONEncoder().encode(copy).count,"base",try JSONEncoder().encode(book).count)
    }
}

@Test func supportedTimelineAndTable() throws {
    let ref = Evidence(source:UUID(),title:"Survey",location:"p1",text:"Field work began in 2025.")
    let text = #"{"title":"History","items":[{"heading":"2025","detail":"Survey","citation":1},{"heading":"2030","detail":"Forecast","citation":1},{"heading":"2026","detail":"Invalid","citation":4}]}"#
    let timeline = try Ollama.Draft.parse(text,format:.timeline,count:1,evidence:[ref])
    #expect(timeline.items.map(\.heading) == ["2025"])
    let duplicate = #"{"title":"Table","items":[{"heading":"Name","detail":"Name","citation":1}]}"#
    #expect(throws:Problem.self) { try Ollama.Draft.parse(duplicate,format:.table,count:1) }
}

@Test func portableEvidenceAfterRemoval() throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let library = Library(folder:folder)
    let store = NotebookStore(library)
    _ = try library.open()
    var book = Notebook.sample
    let original = book.outputs[0]
    book.sources.removeAll()
    book.turns = [Turn(question:"What happened?",answer:"Fog [1]",model:"fixture",evidence:original.evidence)]
    let path = library.url(book.id)
    try store.backup(book).write(to:path)
    let restored = try store.restore(path)
    #expect(restored.id != book.id && restored.version == 1)
    #expect(restored.outputs[0].evidence == original.evidence)
    #expect(restored.turns[0].cited == [1])
    #expect(restored.markdown == book.markdown)
    #expect(restored.outputs[0].csv == original.csv)
    #expect(try PrintExport.render(restored.outputs[0]).count > 100)
}

@Test @MainActor func interruptionOutsideOriginalNotebook() async throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let desk = Desk(library:Library(folder:folder))
    let original = request(desk)
    desk.start(original,clearComposer:true) { _ in "Cancelled" }
    desk.switchTo(Notebook(title:"Another"),new:true)
    desk.question = "Independent draft"
    desk.job?.cancel()
    await desk.job?.value
    #expect(desk.question == "Independent draft")
    desk.switchTo(try #require(desk.others.first))
    #expect(desk.question == original.prompt && desk.book.turns.isEmpty)
    desk.flush()
}

@Test func labeledEvidence() async throws {
    let sources = ["June canopy measured 12 mm.","June canopy measured 7 mm.","June rainfall was not recorded."].enumerated().map {
        Source(title:"Station \($0.offset)",pages:[Page(label:"p1",text:$0.element)])
    }
    var book = Notebook(title:"Contradictory observations")
    book.sources = sources
    let hits = try await PassageIndex().search(book,query:"June canopy measured",budget:4096,overview:false)
    #expect(Set(hits.prefix(2).map(\.source)) == Set(sources.prefix(2).map(\.id)))
    #expect(hits.allSatisfy { !$0.text.contains("August") })
    let citations = References.numbers("12 mm [1] and 7 mm [2], unknown August [9]",count:hits.count)
    #expect(citations == [1,2])
    #expect(hits[0].text.contains("12 mm") && hits[1].text.contains("7 mm"))
}
