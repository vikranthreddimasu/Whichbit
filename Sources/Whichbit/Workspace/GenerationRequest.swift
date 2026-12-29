import Foundation

/// A request keeps its original evidence and destination while the user navigates.
struct GenerationRequest: Sendable {
    let id = UUID()
    let row: ChatRowID
    let snapshot: Notebook
    let format: Format?
    let prompt: String
    let limit: Int
    let model: String
    let context: Int
    let style: ChatStyle
    let api: Ollama
    var overview: Bool {
        let words = prompt.lowercased().split { !$0.isLetter }.map(String.init)
        let broad = !Set(words).isDisjoint(with:["summary","summarize","summarise","overview","summaries"])
            || prompt.localizedCaseInsensitiveContains("main points")
        return broad || (format != nil && prompt.trimmed.isEmpty)
    }

    @concurrent func prepare() async throws -> ContextPlan {
        var query = prompt
        if format == nil && style.followUps && prompt.terms.count < 5 {
            query += " " + (snapshot.turns.last?.question ?? "")
        }
        let ranked = try await Retrieval.retrieve(snapshot,query:query,overview:overview,context:context)
        return try ContextPlan(format:format,focus:prompt,evidence:ranked,history:snapshot.turns,context:context,limit:limit,style:style)
    }

    enum PreparedResult: Sendable {
        case chat(Turn)
        case studio(Output)
    }

    @concurrent func prepareResult(_ result: String, evidence: [Evidence]) async throws -> PreparedResult {
        try Task.checkCancellation()
        let count = snapshot.selected.count
        if let format {
            let draft = try Ollama.Draft.parse(result,format:format,count:evidence.count,limit:limit,evidence:evidence)
            return .studio(Output(id:id,title:draft.title,format:format,prompt:prompt,model:model,
                                  items:draft.items,evidence:evidence,selectedCount:count))
        }
        return .chat(Turn(id:id,question:prompt,answer:result,model:model,evidence:evidence,selectedCount:count))
    }

    /// Recheck the destination against current data after asynchronous preparation.
    func apply(_ result: PreparedResult, to book: inout Notebook, recovery: String?) throws -> Output? {
        guard book.id == row.notebook, book.chatID == row.chat || book.history?.contains(where:{ $0.id == row.chat }) == true else {
            throw Problem("The original conversation is no longer available.")
        }
        let current = Dictionary(uniqueKeysWithValues:book.sources.map { ($0.id,$0) })
        for original in snapshot.selected {
            guard let source = current[original.id], source.revision == original.revision || source.pages == original.pages else {
                throw Problem("The source changed while answering. Ask again with the current sources.")
            }
        }
        let turn: Turn
        switch result {
        case .studio(let output):
            book.outputs.insert(output,at:0)
            return output
        case .chat(let answer):
            turn = answer
        }
        if book.chatID == row.chat {
            book.chatDate = Date()
            book.turns.append(turn)
            if book.chatDraft == recovery { book.chatDraft = nil }
        } else if let i = book.history?.firstIndex(where:{ $0.id == row.chat }) {
            book.history?[i].turns.append(turn)
            book.history?[i].date = Date()
            if book.history?[i].draft == recovery { book.history?[i].draft = nil }
        }
        return nil
    }
}
