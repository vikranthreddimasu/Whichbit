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
                if showingJob && !pending.isEmpty && question.isEmpty { question = pending }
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
        let model = engine.model
        let context = engine.context
        let style = ChatStyle.saved()
        var snapshot = book
        if let sourceID {
            guard var source = book.sources.first(where:{ $0.id == sourceID }) else { error = "This source was removed."; return }
            source.selected = true
            snapshot.sources = [source]
            snapshot.turns = []
        }
        let request = GenerationRequest(row:currentRow,snapshot:snapshot,format:format,prompt:prompt,limit:limit,model:model,context:context,style:style,api:engine.api)
        start(request,clearComposer:sourceID == nil && question.trimmed == prompt)
    }

    func start(_ request: GenerationRequest, clearComposer: Bool, response: (@Sendable (ContextPlan) async throws -> String)? = nil) {
        guard !busy, request.row == currentRow else { return }
        destination = request.row
        requestID = request.id
        activeFormat = request.format
        promptTokens = nil
        firstTokenMilliseconds = nil
        error = nil
        retry = nil
        activity = "Finding relevant passages…"
        if request.format == nil {
            pending = request.prompt
            if clearComposer { question = "" }
            if question.isEmpty { recoveryPrompt = request.prompt; save() }
        }
        let started = ProcessInfo.processInfo.systemUptime
        job = Task { [self] in
            defer {
                if requestID == request.id {
                    destination = nil
                    requestID = nil
                    recoveryPrompt = nil
                    activeFormat = nil
                    activity = ""
                    job = nil
                    pending = ""
                    streaming = ""
                }
            }
            do {
                let plan = try await request.prepare()
                try Task.checkCancellation()
                let coverage = String(Set(plan.evidence.map(\.source)).count) + " of " + String(request.snapshot.selected.count) + " sources"
                activity = request.overview ? "Using " + coverage + "…" : "Reading " + String(plan.evidence.count) + " passages…"
                let result: String
                if let response { result = try await response(plan) }
                else {
                    result = try await request.api.generate(model:request.model,format:request.format,plan:plan,context:request.context,usage:{ [weak self] tokens in
                        await MainActor.run { if self?.requestID == request.id { self?.promptTokens = tokens } }
                    }) { [weak self] text in
                        await MainActor.run {
                            guard let self, self.requestID == request.id, !text.isEmpty else { return }
                            if self.firstTokenMilliseconds == nil {
                                self.firstTokenMilliseconds = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
                            }
                            if request.format == nil { self.streaming = text }
                        }
                    }
                }
                try Task.checkCancellation()
                guard requestID == request.id else { return }
                let id = request.row.notebook
                while id != book.id {
                    guard let summary = others.first(where:{ $0.id == id }) else { return }
                    let recovery = recoveryPrompt
                    let target = try await Task.detached(priority:.userInitiated) { [store] in
                        var target = try store.load(id)
                        _ = try request.apply(result,evidence:plan.evidence,to:&target,recovery:recovery)
                        target.modified = Date()
                        return target
                    }.value
                    try Task.checkCancellation()
                    guard requestID == request.id else { return }
                    guard let i = others.firstIndex(where:{ $0.id == id }),
                          others[i].modified == summary.modified else { continue }
                    others[i] = NotebookSummary(target)
                    importDrafts[id]?.question = target.chatDraft ?? ""
                    queue(target)
                    message("Saved in " + target.title)
                    return
                }
                if id == book.id {
                    let output = try request.apply(result,evidence:plan.evidence,to:&book,recovery:recoveryPrompt)
                    recoveryPrompt = nil
                    save()
                    if let output, showingJob {
                        studioNotes = true
                        savedFilter = ""
                        if page == .notebook && drawer == .studio && (panel == nil || panel?.id == output.format.rawValue) && fly == nil { show(.output(output.id)) }
                        else { message("Saved to Studio · " + coverage) }
                    } else if !showingJob { message("Saved in " + book.title) }
                    else if request.overview { message("Used " + coverage) }
                }
            } catch {
                if let recoveryPrompt {
                    if showingJob && question.isEmpty { question = recoveryPrompt }
                    else if request.row.notebook != book.id,
                            others.first(where:{ $0.id == request.row.notebook })?.chatID == request.row.chat,
                            importDrafts[request.row.notebook]?.question.isEmpty == true {
                        importDrafts[request.row.notebook]?.question = recoveryPrompt
                    }
                }
                if !Task.isCancelled {
                    self.error = request.snapshot.title + " — " + error.localizedDescription
                    if showingJob {
                        retry = { [weak self] in
                            guard let self, self.currentRow == request.row else { return }
                            self.start(request,clearComposer:self.question.trimmed == request.prompt)
                        }
                    }
                }
            }
        }
    }
}
