import Foundation

extension Desk {
    func run(_ title: String, action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        activity = title
        error = nil
        retry = nil
        job = Task { [self] in
            defer { activeFormat = nil; activity = ""; job = nil; pending = ""; streaming = "" }
            do { try await action() }
            catch {
                if !pending.isEmpty && question.isEmpty { question = pending }
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    retry = { [weak self] in self?.run(title,action:action) }
                }
            }
        }
    }

    func generate(_ format: Format? = nil, focus: String, limit: Int = 6, only sourceID: UUID? = nil) {
        guard !busy else { return }
        guard sourceID != nil || !book.selected.isEmpty else {
            if book.sources.isEmpty { fly = .add } else { dismissDrawer(); drawer = .sources }
            return
        }
        guard engine.ready, !engine.isRemoving else { settings(.models); return }
        let prompt = focus.trimmed
        guard prompt.count <= 1800 else { error = "Shorten the request to 1,800 characters or add longer text as a source."; return }
        fly = nil
        if format == nil { large = false }
        run("Finding relevant passages…") { [unowned self] in
            activeFormat = format
            let model = engine.model
            let context = engine.context
            let style = ChatStyle.saved()
            var snapshot = book
            if let sourceID {
                guard var source = book.sources.first(where:{ $0.id == sourceID }) else { throw Problem("This source was removed.") }
                source.selected = true
                snapshot.sources = [source]
                snapshot.turns = []
            }
            if format == nil {
                pending = prompt
                if sourceID == nil && question.trimmed == prompt { question = "" }
            }
            let query = prompt + (format == nil && style.followUps && prompt.terms.count < 5 ? " " + (snapshot.turns.last?.question ?? "") : "")
            let refs = try await Retrieval.retrieve(snapshot,query:query,overview:format != nil || prompt.lowercased().contains("summar"),context:context)
            activity = format.map { "Creating " + $0.rawValue.lowercased() + "…" } ?? "Reading \(refs.count) passages…"
            let result = try await engine.api.generate(model:model,format:format,focus:prompt,evidence:refs,history:snapshot.turns,context:context,limit:limit,style:style) { [weak self] text in
                await MainActor.run {
                    if format == nil { self?.streaming = text }
                    else if !text.isEmpty { self?.activity = "Writing \(format?.rawValue.lowercased() ?? "")…" }
                }
            }
            try Task.checkCancellation()
            if let format {
                let draft = try Ollama.Draft.parse(result,format:format,count:refs.count,limit:limit)
                let output = Output(title:draft.title,format:format,prompt:prompt,model:model,items:draft.items,evidence:refs)
                book.outputs.insert(output,at:0)
                studioNotes = true
                savedFilter = ""
                if page == .notebook && drawer == .studio && (panel == nil || panel?.id == format.rawValue) && fly == nil { show(.output(output.id)) }
                else { message("Saved to Studio") }
            } else {
                book.chatDate = Date()
                book.turns.append(Turn(question:prompt,answer:result,model:model,evidence:refs))
            }
            save()
        }
    }
}
