import Testing
import Foundation
@testable import Whichbit

@Test func snapshots() throws {
    let base = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let library = Library(folder:base)
    _ = try library.open()
    var sample = Notebook.sample
    try library.save(sample)
    sample.sources.removeAll()
    try library.save(sample)
    try Data("bad".utf8).write(to:base.appending(path:"bad.folio"))
    let (books,errors) = try library.open()
    #expect(errors == ["bad.folio"])
    #expect(books.first?.sources.isEmpty == true)
    #expect(books.first?.outputs.first?.evidence.count == 5)
    #expect(books.first?.markdown.contains("fog drip") == true)
}
@Test func retrieval() throws {
    var sample = Notebook.sample
    sample.sources[0].selected = false
    let all = sample.selected.flatMap(Retrieval.passages)
    let refs = Retrieval.rank(all,query:"How much fog drip did the rain gauges measure?",budget:1000,overview:false)
    #expect(refs.first?.title == "The fog belt")
    #expect(!refs.contains { $0.title == "Life in the canopy" })
    #expect(refs.map(\.text.count).reduce(0,+) <= 1000)
    let text = String(repeating:"🌲abc def.",count:1000) + "finish"
    let chunks = Retrieval.passages(Source(title:"Long",pages:[Page(label:"p",text:text)]))
    #expect(chunks.last?.text.hasSuffix("finish") == true)
    #expect(chunks.allSatisfy { $0.text.count <= 1350 })
    #expect(References.numbers("A [2] [2] [3] [0] [999999999999999999999]",count:2) == [2])
}
@Test func malformed() throws {
    let bad = #"{"title":"t","items":[{"heading":"h","detail":"d","citation":0}]}"#
    #expect(throws: Problem.self) { try Ollama.Draft.parse(bad,format:.brief,count:2) }
    var book = Notebook.sample
    book.outputs[0].items[0].citation = 99
    let data = try JSONEncoder().encode(book)
    #expect(throws: Problem.self) { try Notebook.decode(data) }
    #expect(!Ollama.valid("gpt:cloud"))
    #expect(!Ollama.valid("https://remote"))
    #expect(Ollama.valid("qwen3:4b"))
}
@Test func pageExtraction() throws {
    let html = "<html><head><title>Birds</title></head><body><nav>skip</nav><article><p>Orange &amp; blue</p><script>secret</script></article></body></html>"
    let (title,text) = try Importer.html(Data(html.utf8))
    #expect(title == "Birds")
    #expect(text == "Orange & blue")
}
@Test(.enabled(if: ProcessInfo.processInfo.environment["WHICHBIT_LIVE"] != nil))
func live() async throws {
    let api = Ollama(port:11486)
    let model = ProcessInfo.processInfo.environment["WHICHBIT_TEST_MODEL"] ?? "gemma4:12b"
    #expect(try await api.models().contains { $0.name == model })
    let q = "How many millimeters of water did the gauges under the canopy collect in the rainless week? Cite the passage."
    let refs = try await Retrieval.retrieve(.sample,query:q,overview:false,context:8192)
    let reply = try await api.generate(model:model,format:nil,focus:q,evidence:refs,history:[],context:8192,limit:4) { _ in }
    print("LIVE answer",reply.suffix(160)); #expect(!reply.contains("</think>"))
    #expect(reply.contains("12"))
    #expect(References.numbers(reply,count:refs.count).contains { refs[$0-1].text.contains("12 millimeters") })
    let comparison = [
        Evidence(source:UUID(),title:"Grove",location:"July",text:"The grove team recorded 12 mm of fog drip in July."),
        Evidence(source:UUID(),title:"Ridge",location:"July",text:"The ridge team measured 7 mm of fog drip in July.")
    ]
    let difference = try await api.generate(model:model,format:nil,focus:"Compare the two July measurements. Report both amounts with separate citations. Is there enough evidence to compare August?",evidence:comparison,history:[],context:8192,limit:3) { _ in }
    print("LIVE comparison",difference.prefix(500))
    #expect(difference.contains("12") && difference.contains("7"))
    #expect(References.numbers(difference,count:2) == [1,2])
    let style = ChatStyle(length:"Brief",layout:"Bullets",followUps:false)
    let styled = try await api.generate(model:model,format:nil,focus:q,evidence:refs,history:[],context:8192,limit:4,style:style) { _ in }
    print("LIVE custom style",styled.prefix(160))
    #expect(styled.contains("12") && !References.numbers(styled,count:refs.count).isEmpty)
    for format in [Format.quiz,.brief] {
        let raw = try await api.generate(model:model,format:format,focus:"Focus on the forest survey",evidence:refs,history:[],context:8192,limit:3) { _ in }
        let draft = try Ollama.Draft.parse(raw,format:format,count:refs.count,limit:3)
        print("LIVE",format,draft.title,draft.items.count)
        #expect(draft.items.count >= 2)
    }
}

@Test func pdfRoundTrip() async throws {
    var sample = Notebook.sample.outputs[1]
    sample.format = .slides
    let pages = try Importer.pdf(PrintExport.render(sample))
    #expect(pages.count == sample.items.count)
    #expect(pages[0].text.contains("12 mm"))
    #expect(pages[0].text.contains("The fog belt"))
    let note = Output(title:"Long note",format:.note,body:String(repeating:"Twigs and moss. ",count:3000)+"End of notebook")
    let exported = try Importer.pdf(PrintExport.render(note))
    #expect(exported.count > 1)
    let extracted = exported.map(\.text).joined(separator:" ").split(whereSeparator: \.isWhitespace).joined(separator:" ")
    #expect(extracted.components(separatedBy:"Twigs").count == 3001)
    #expect(extracted.contains("End of notebook"))
    let book = Notebook(title:"PDF",sources:[Source(title:"PDF",pages:exported)])
    let hits = try await PassageIndex().search(book,query:"End of notebook",budget:4000,overview:false)
    let best = try #require(hits.first)
    #expect(best.text.split(whereSeparator: \.isWhitespace).joined(separator:" ").contains("End of notebook"))
    #expect(hits == Retrieval.rank(book.selected.flatMap(Retrieval.passages),query:"End of notebook",budget:4000,overview:false))
}

@Test func fileImport() async throws {
    let url = URL.temporaryDirectory.appending(path:UUID().uuidString + ".md")
    defer { try? FileManager.default.removeItem(at:url) }
    try Data("# Grove\r\n\r\nFirst visit".utf8).write(to:url)
    let source = try await Importer.file(url)
    #expect(source.text == "# Grove\n\nFirst visit")
    #expect(throws:Problem.self) { try Importer.make("Empty","Note",[Page(label:"1",text:"   ")]) }
}

@Test @MainActor func notebookWorkflow() throws {
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let library = Library(folder:folder)
    let desk = Desk(library:library)
    let source = try Importer.make("Demo","Text",[Page(label:"Test",text:"An extra detail.")])
    try desk.add(source)
    #expect(throws:Problem.self) { try desk.add(source) }
    desk.select(source.id)
    #expect(desk.book.selected.map(\.id) == [source.id])
    desk.book.turns = [Turn(question:"Example question",answer:"An extra detail [1]",model:"Test",evidence:Retrieval.passages(source))]
    desk.archiveChat()
    desk.flush()
    let restored = Desk(library:library)
    #expect(restored.book.turns.isEmpty)
    #expect(restored.book.markdown.contains("Example question"))
    let past = try #require(restored.book.history?.first)
    restored.resume(past)
    restored.flush()
    #expect(restored.book.turns.first?.cited == [1])
}

@Test func quizOverlapAndCSV() throws {
    let invalid = #"{"title":"Q","items":[{"heading":"Test","detail":"Exposed crowns","distractors":["Exposed crowns that collect water","Leaves","Bark"],"citation":1}]}"#
    let filtered = try Ollama.Draft.parse(invalid,format:.quiz,count:1)
    #expect(filtered.items.first?.distractors == ["Leaves","Bark"])
    var table = Notebook.sample.outputs[1]
    table.items[0].detail = "=1+1"
    #expect(table.csv.contains("'=1+1"))
}

@Test func scopeAndDiversity() {
    let sources = Notebook.sample.sources
    let passages = sources.flatMap(Retrieval.passages)
    let all = Retrieval.rank(passages,query:"",budget:11000,overview:true)
    #expect(Set(all.map(\.source)).count == sources.count)
    #expect(Retrieval.rank([],query:"Missing",budget:500,overview:false).isEmpty)
}
