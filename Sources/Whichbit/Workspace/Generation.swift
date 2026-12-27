import Foundation

extension Desk {
    func generate(_ format: Format? = nil, focus: String, limit: Int = 6, only sourceID: UUID? = nil, selection: Set<UUID>? = nil, replacing: UUID? = nil) {
        guard !busy else { return }
        guard sourceID != nil || !(selection?.isEmpty ?? book.selected.isEmpty) else {
            if book.sources.isEmpty { fly = .add } else { dismissDrawer(); drawer = .sources }
            return
        }
        guard engine.ready, !engine.isRemoving else {
            setupReturn = (currentRow,format,sourceID,selection)
            settings(.models)
            return
        }
        setupReturn = nil
        let prompt = focus.trimmed
        guard prompt.count <= 1800 else { error = "Shorten the request to 1,800 characters or add longer text as a source."; return }
        fly = nil
        if format == nil { large = false }
        let model = engine.model
        let context = engine.context
        let style = ChatStyle.saved()
        var snapshot = book
        if let selection {
            for i in snapshot.sources.indices { snapshot.sources[i].selected = selection.contains(snapshot.sources[i].id) }
            guard !snapshot.selected.isEmpty else { error = "Select an available source."; return }
        }
        if let sourceID {
            guard var source = book.sources.first(where:{ $0.id == sourceID }) else { error = "This source was removed."; return }
            source.selected = true
            snapshot.sources = [source]
            snapshot.turns = []
        }
        let request = GenerationRequest(row:currentRow,snapshot:snapshot,format:format,prompt:prompt,limit:limit,model:model,context:context,style:style,api:engine.api)
        let previous = journal.state.requests.first { $0.id == replacing }
        if let replacing { journal.state.requests.removeAll { $0.id == replacing } }
        start(request,clearComposer:format == nil && sourceID == nil && question.trimmed == prompt,singleSource:sourceID != nil,previousPartial:previous?.partial ?? "")
    }

    func start(_ request: GenerationRequest, clearComposer: Bool, singleSource: Bool = false, previousPartial: String = "", response: (@Sendable (ContextPlan) async throws -> String)? = nil) {
        guard !busy, request.row == currentRow else { return }
        taskTitle = request.snapshot.title + " · " + (request.format == nil ? request.prompt.limited(60) : request.snapshot.currentChat.title.limited(60))
        startedAt = Date()
        lastProgress = startedAt
        lastPartialSave = .distantPast
        let interval = Performance.begin("Generation")
        journal.state.requests.append(InterruptedRequest(id:request.id,row:request.row,prompt:request.prompt,
            format:request.format,sources:Set(request.snapshot.selected.map(\.id)),limit:request.limit,
            model:request.model,singleSource:singleSource,partial:previousPartial))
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
            if clearComposer { question = ""; journal.state.composers[currentRow] = nil }
            if question.isEmpty { recoveryPrompt = request.prompt; save() }
        }
        journal.checkpoint()
        let started = ProcessInfo.processInfo.systemUptime
        job = Task { [self] in
            defer {
                Performance.end("Generation",interval)
                if requestID == request.id {
                    destination = nil
                    requestID = nil
                    recoveryPrompt = nil
                    activeFormat = nil
                    activity = ""
                    job = nil
                    pending = ""
                    streaming = StreamedAnswer()
                }
            }
            do {
                let plan = try await request.prepare()
                Performance.event("Context ready")
                try Task.checkCancellation()
                let coverage = String(Set(plan.evidence.map(\.source)).count) + " of " + String(request.snapshot.selected.count) + " sources"
                lastProgress = Date()
                activity = "Waiting for model · " + coverage
                let result: String
                if let response { result = try await response(plan) }
                else {
                    result = try await request.api.generate(model:request.model,format:request.format,plan:plan,context:request.context,usage:{ [weak self] tokens in
                        await MainActor.run { if self?.requestID == request.id { self?.promptTokens = tokens } }
                    }) { [weak self] snapshot in
                        await MainActor.run {
                            guard let self, self.requestID == request.id, !snapshot.text.isEmpty else { return }
                            self.lastProgress = Date()
                            if self.firstTokenMilliseconds == nil {
                                Performance.event("First content")
                                self.activity = request.format == nil ? "Writing answer · " + coverage : "Creating " + (request.format?.rawValue ?? "") + " · " + coverage
                                self.firstTokenMilliseconds = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
                            }
                            if request.format == nil {
                                self.streaming = snapshot
                                if Date().timeIntervalSince(self.lastPartialSave) >= 1 {
                                    self.recordPartial(request.id,reason:"Interrupted")
                                    self.lastPartialSave = Date()
                                }
                            }
                        }
                    }
                }
                try Task.checkCancellation()
                guard requestID == request.id else { return }
                Performance.event("Last packet")
                activity = request.format == nil ? "Finishing answer…" : "Checking result…"
                let prepared = try await request.prepareResult(result,evidence:plan.evidence)
                try Task.checkCancellation()
                guard requestID == request.id else { return }
                let id = request.row.notebook
                while id != book.id {
                    guard let summary = others.first(where:{ $0.id == id }) else { return }
                    let recovery = recoveryPrompt
                    let target = try await Task.detached(priority:.userInitiated) { [store] in
                        var target = try store.load(id)
                        _ = try request.apply(prepared,to:&target,recovery:recovery)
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
                    completedTask = (request.row,request.format == nil ? nil : target.outputs.first?.id,"Result in " + target.title)
                    await finishRequest(request)
                    return
                }
                if id == book.id {
                    let output = try request.apply(prepared,to:&book,recovery:recoveryPrompt)
                    recoveryPrompt = nil
                    save()
                    if let output, showingJob {
                        if page == .notebook && drawer == .studio && panel?.id == output.format.rawValue && fly == nil { savedFilter = ""; show(.output(output.id)) }
                        else { completedTask = (request.row,output.id,"Saved to Studio · " + coverage) }
                    } else if !showingJob || page != .notebook || large { completedTask = (request.row,output?.id,"Saved in " + book.title) }
                    else if request.overview { message("Used " + coverage) }
                    await finishRequest(request)
                }
            } catch {
                recordPartial(request.id,reason:Task.isCancelled ? "Stopped" : "Couldn’t finish")
                if !showingJob || page != .notebook || large { completedTask = (request.row,nil,"Interrupted in " + request.snapshot.title) }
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
                            guard let item = self.interrupted.first(where:{ $0.id == request.id }) else { return }
                            self.retryRequest(item)
                        }
                    }
                }
            }
        }
    }

    func recordPartial(_ id: UUID, reason: String) {
        guard let i = journal.state.requests.firstIndex(where:{ $0.id == id }) else { return }
        var entry = journal.state.requests[i]
        entry.reason = reason
        if !streaming.text.isEmpty { entry.partial = streaming.text }
        journal.state.requests[i] = entry
        journal.checkpoint()
    }

    private func finishRequest(_ request: GenerationRequest) async {
        Performance.event("Result published")
        let saved = await store.drain(request.row.notebook)
        savingError = store.failures.values.first
        guard saved else { recordPartial(request.id,reason:"Save interrupted"); return }
        journal.state.requests.removeAll { $0.id == request.id }
        journal.checkpoint()
    }
}

extension Desk {
    func returnFromSetup() {
        guard let intent = setupReturn, intent.row.notebook == book.id else { return }
        setupReturn = nil
        guard book.chatID == intent.row.chat || book.history?.contains(where:{ $0.id == intent.row.chat }) == true else {
            error = "The original chat was removed."
            return
        }
        reveal(intent.row)
        if let format = intent.format {
            show(.generate(format))
            studioSelection = intent.selection
        } else if let id = intent.source {
            guard book.sources.contains(where:{ $0.id == id }) else { error = "The source was removed."; return }
            show(.source(id))
        } else { focusRequest += 1 }
    }
}
