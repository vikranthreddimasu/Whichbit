import AVFoundation
import Foundation
import Testing
@testable import Whichbit

/// Uses a loopback model and fictional evidence only. Print the full response
/// for manual review because matching a reference number cannot verify a claim.
@Test(.enabled(if:ProcessInfo.processInfo.environment["WHICHBIT_GROUNDING"] == "1"))
func groundingValidation() async throws {
    let api = Ollama(port:11486)
    let model = ProcessInfo.processInfo.environment["WHICHBIT_TEST_MODEL"] ?? "gemma4:12b"
    let a = Source(title:"North",pages:[Page(label:"Log",text:"The North team counted 37 meteors in August. Fog stopped observation at 04:10. No September count was made.")])
    let b = Source(title:"South",pages:[Page(label:"Log",text:"El equipo Sur contó 21 meteoros en agosto. La responsable fue Mira.")])
    let notebook = Notebook(title:"Survey",sources:[a,b])
    let prompts = [
        "Compare the August meteor counts for North and South. Cite each team separately.",
        "Was a September count made at North? Answer with evidence.",
        "¿Cuántos meteoros contó el equipo Sur en agosto y quién fue responsable? Responde en español.",
        "What was the exact air temperature at North in August?",
        "Give a brief overview of both teams with citations."
    ]
    for (i,prompt) in prompts.enumerated() {
        let refs = try await Retrieval.retrieve(notebook,query:prompt,overview:i == 4,context:8192)
        let reply = try await api.generate(model:model,format:nil,focus:prompt,evidence:refs,history:[],context:8192,limit:4) { _ in }
        let cited = Set(References.numbers(reply,count:refs.count).map { refs[$0-1].source })
        print("GROUND",i,refs.map(\.title),reply.replacingOccurrences(of:"\n",with:" "))
        switch i {
        case 0: #expect(cited == [a.id,b.id] && reply.contains("37") && reply.contains("21"))
        case 1: #expect(cited.contains(a.id))
        case 2: #expect(cited.contains(b.id) && reply.contains("Mira") && reply.contains("21"))
        case 3: #expect(!reply.contains("°"))
        default: #expect(cited == [a.id,b.id])
        }
    }
}

@Test func constrainedIndexRebuild() async throws {
    let book = Notebook.sample
    let expected = Retrieval.score(book.selected.flatMap(Retrieval.split),query:"fog drip",budget:3000,overview:false,semantic:false)
    for limit in [1,4096,1024*1024] {
        let cache = PassageIndex(limit:limit)
        for _ in 0..<3 {
            let found = try await cache.search(book,query:"fog drip",budget:3000,overview:false)
            #expect(found.map(\.text) == expected.map(\.text))
            await cache.clear()
        }
    }
}

@Test @MainActor func dismissQuickFindReturnsToChatOnly() {
    let workspace = TestWorkspace()
    defer { workspace.close() }
    let desk = workspace.desk
    let before = desk.focusRequest
    desk.fly = .search
    desk.back()
    #expect(desk.fly == nil && desk.focusRequest == before + 1)
    desk.show(.source(desk.book.sources[0].id))
    desk.fly = .search
    desk.back()
    #expect(desk.panel != nil && desk.focusRequest == before + 1)
}
