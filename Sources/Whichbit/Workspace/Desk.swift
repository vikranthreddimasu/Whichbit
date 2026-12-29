import Foundation
import Observation

@MainActor @Observable final class Desk {
    var book: Notebook
    var others = [NotebookSummary]()
    var catalog: [NotebookSummary] { [NotebookSummary(book)] + others }
    var catalogTask: Task<Void,Never>?
    private var removed = Set<UUID>()
    private(set) var opening: Task<Void,Never>?
    let engine: Engine
    let explorer: ModelExplorer
    private let preferences: UserDefaults?
    var settingUp = false
    func finishSetup() {
        preferences?.set(true,forKey:"modelSetupComplete")
        settingUp = false
    }
    var page: PageMode = .notebook {
        didSet { if oldValue == .settings && page != .settings { settingsSearch = ""; explorer.close() } }
    }
    var settingsSearch = ""
    var pref: Preference = .general {
        didSet { if pref != .models { explorer.close() } }
    }
    var origin: PageMode = .notebook
    var renamingTitle = false
    var canGoBack: Bool {
        fly != nil || error != nil || page != .notebook || panel != nil || drawer != nil
    }
    var outputPassage: Int?
    func activeCitation(for turn: UUID) -> Int? {
        guard case .passages(_,let n,let id) = panel, turn == id else { return nil }
        return n
    }
    func focusPassage(_ n: Int) {
        if case .passages(let refs,_,let turn) = panel, n > 0, n <= refs.count {
            panel = .passages(refs,n,turn)
        } else if case .output(let id) = panel, let output = book.outputs.first(where:{ $0.id == id }), n > 0, n <= output.evidence.count {
            outputPassage = n
        }
    }
    var readingHistory = ReadingHistory()
    var panel: Panel? {
        willSet {
            if panel?.id != newValue?.id {
                readingHistory.record(panel,chat:book.chatID,query:readerQuery,passage:outputPassage)
            }
        }
        didSet { outputPassage = nil; if panel?.id != oldValue?.id { studioSelection = nil } }
    }
    var fly: Fly?
    var webAnchor: Fly?
    func showLinkEntry() {
        webAnchor = fly == .sidebarAdd || fly == .composerAdd ? fly : nil
        fly = .web
    }
    var inspectorWidth: CGFloat?
    var large = false
    var readerQuery = ""
    struct NotebookDraft: Codable {
        var text = ""
        var title = ""
        var address = ""
        var question = ""
    }
    var importDrafts: [UUID:NotebookDraft] = [:]
    var importTitle = ""
    var importText = ""
    var address = ""
    let journal: RecoveryJournal
    var drafts: [String:String] {
        get { journal.state.editors }
        set { journal.state.editors = newValue }
    }
    var noteTitles: [String:String] {
        get { journal.state.titles }
        set { journal.state.titles = newValue }
    }
    var completedTask: (row:ChatRowID, output:UUID?, title:String)?
    var taskTitle = ""
    var startedAt = Date()
    @ObservationIgnored var lastProgress = Date()
    @ObservationIgnored var chatOffsets = [ChatRowID:CGFloat]()
    @ObservationIgnored var readerOffsets = [UUID:(query:String,y:CGFloat)]()
    @ObservationIgnored var filters = [UUID:(String,String,Bool)]()
    var setupReturn: (row:ChatRowID,format:Format?,source:UUID?,selection:Set<UUID>?)?
    var lastPartialSave = Date.distantPast
    var creationLimits = [String:Int]()
    var studioSelection: Set<UUID>?
    var studioSources: Set<UUID> {
        Set(book.sources.filter { studioSelection?.contains($0.id) ?? $0.selected }.map(\.id))
    }
    var canStopAnswer: Bool { busy && destination == currentRow && activeFormat == nil }
    func rememberPaste() {
        journal.state.pastes[book.id] = importTitle.isEmpty && importText.isEmpty && address.isEmpty
            ? nil : NotebookDraft(text:importText,title:importTitle,address:address)
    }
    var activeFormat: Format?
    func show(_ item: Panel, query: String = "") {
        fly = nil
        page = .notebook
        if panel == nil { large = false }
        if panel?.id != item.id { inspectorWidth = nil }
        switch item {
        case .source, .paste: drawer = .sources
        case .note, .output, .generate:
            drawer = .studio
            if case .output = item { studioNotes = true }
            if case .generate = item { studioNotes = false }
        case .passages: break
        }
        panel = item
        readerQuery = query
    }
    func closePanel() {
        fly = nil
        if panel != nil { panel = nil; large = false; inspectorWidth = nil }
        else { drawer = nil }
    }
    func settings(_ section: Preference = .general) {
        if page != .settings { origin = page }
        fly = nil
        settingsSearch = ""
        pref = section
        page = .settings
    }
    func back() {
        if fly == .web, let webAnchor { fly = webAnchor }
        else if fly == .search {
            fly = nil
            if page == .notebook && panel == nil { focusRequest += 1 }
        }
        else if fly != nil { fly = nil }
        else if error != nil { error = nil; retry = nil }
        else if page == .settings && !settingsSearch.isEmpty { settingsSearch = "" }
        else if page == .settings && pref == .models && explorer.open { explorer.back() }
        else if page == .settings { page = origin }
        else if page == .library { page = .notebook }
        else if outputPassage != nil { outputPassage = nil }
        else if large { large = false }
        else { closePanel() }
    }
    func dismissDrawer() {
        fly = nil
        panel = nil
        large = false
        drawer = nil
    }
    func toggleDrawer(_ target: Drawer) {
        page = .notebook
        inspectorWidth = nil
        let closing = drawer == target && panel == nil
        dismissDrawer()
        if !closing { drawer = target }
    }
    func revealSidebar() {
        if drawer != nil || panel != nil { dismissDrawer() }
        showSidebar = true
    }
    func openLibrary() {
        fly = nil
        page = .library
    }
    func openFly(_ item: Fly) {
        fly = fly == item ? nil : item
    }
    var error: String?
    var notice: String?
    var jump: UUID?
    var focusRequest = 0
    var question = ""
    var composerText: String {
        get { question }
        set {
            question = newValue
            journal.state.composers[currentRow] = newValue
        }
    }
    var pending = ""
    var streaming = StreamedAnswer()
    var activity = ""
    var imports: ImportSession?
    let pool = ExtractionPool()
    var importKeys = [ExtractionPool.Key:UUID]()
    var job: Task<Void,Never>?
    var busy: Bool { job != nil }
    var isFullScreen = false
    var expandedNotebooks = Set<UUID>()
    var expandedLists = Set<UUID>()
    var showSidebar = true
    var drawer: Drawer?
    var sourceAnchors = [UUID:UUID]()
    var sourceFilter = ""
    var savedFilter = ""
    var includedOnly = false
    var studioNotes = false
    var retry: (() -> Void)?
    private var noticeTask: Task<Void,Never>?
    let exports = DispatchQueue(label:"Whichbit.exports",qos:.userInitiated)
    var restoring: Task<Void,Never>?
    let store: NotebookStore
    var savingError: String?

    init(library: Library = .shared, preferences: UserDefaults? = nil) {
        self.preferences = preferences
        engine = Engine(preferences:preferences)
        explorer = ModelExplorer(preferences:preferences)
        store = NotebookStore(library)
        journal = RecoveryJournal(folder:library.folder)
        do {
            let (first,ids,skipped) = try library.inventory(previous:preferences?.string(forKey:"notebook"))
            book = first ?? .sample
            question = journal.state.composers[currentRow] ?? book.chatDraft ?? ""
            if let paste = journal.state.pastes[book.id] {
                importText = paste.text
                importTitle = paste.title
                address = paste.address
            }
            if !ids.isEmpty || FileManager.default.fileExists(atPath:library.folder.appending(path:".catalog-v1").path) {
                catalogTask = Task { [weak self] in
                    let result = await Task.detached(priority:.utility) {
                        library.pruneCatalog(keeping:Set(ids))
                        return ids.map { id in (id,try? library.summary(id)) }
                    }.value
                    guard let self else { return }
                    var known = Set(self.others.map(\.id)).union(self.removed)
                    known.insert(self.book.id)
                    for (id,summary) in result where !known.contains(id) {
                        if let summary { self.others.append(summary) }
                        else { self.error = "Could not read " + library.url(id).lastPathComponent + ". File left in place." }
                    }
                }
            }
            if !skipped.isEmpty { error = "Could not read \(skipped.joined(separator:", ")). Files were left in place." }
            // A pending setup survives quitting after the sample notebook was created.
            // Existing libraries without this preference are upgrades.
            if let preferences, skipped.isEmpty {
                if preferences.object(forKey:"modelSetupComplete") == nil {
                    preferences.set(first != nil,forKey:"modelSetupComplete")
                }
                settingUp = !preferences.bool(forKey:"modelSetupComplete")
            }
            if first == nil { save() }
        } catch {
            book = Notebook(title:"Untitled notebook")
            savingError = error.localizedDescription
        }
    }
    var currentRow: ChatRowID { ChatRowID(notebook:book.id,chat:book.chatID) }
    var destination: ChatRowID?
    var inactiveEdit: Task<Void,Never>?
    var navigationBlocked: Bool { inactiveEdit != nil || (busy && destination == nil) }
    var showingJob: Bool { destination == nil || destination == currentRow }
    var recoveryPrompt: String?
    var persistedDraft: String? {
        if !question.isEmpty { return question }
        return showingJob ? recoveryPrompt : nil
    }
    var promptTokens: Int?
    var firstTokenMilliseconds: Int?
    var requestID: UUID?
    var visiblePending: String { showingJob && (requestID == nil || book.turns.last?.id != requestID) ? pending : "" }
    var visibleStreaming: StreamedAnswer { showingJob ? streaming : StreamedAnswer() }
    func queue(_ value: Notebook, debounce: Bool = false) {
        store.enqueue(value,debounce:debounce) { [weak self] in
            guard let self else { return }
            self.savingError = self.store.failures.values.first
        }
    }
    func save(debounce: Bool = false) {
        book.modified = Date()
        book.chatDraft = persistedDraft
        queue(book,debounce:debounce)
    }

    func updateOther(_ id: UUID, change: @escaping @Sendable (inout Notebook) -> Void) {
        guard !busy, inactiveEdit == nil, others.contains(where:{ $0.id == id }) else { return }
        fly = nil
        inactiveEdit = Task { [self] in
            defer { inactiveEdit = nil }
            do {
                let copy = try await Task.detached(priority:.userInitiated) { [store] in
                    var value = try store.load(id)
                    change(&value)
                    value.modified = Date()
                    return value
                }.value
                guard let i = others.firstIndex(where:{ $0.id == id }) else { return }
                others[i] = NotebookSummary(copy)
                importDrafts[id]?.question = copy.chatDraft ?? ""
                queue(copy)
            } catch { self.error = error.localizedDescription }
        }
    }
    func flush() {
        if book.chatDraft != persistedDraft { save() }
        if let requestID { recordPartial(requestID,reason:"Interrupted") }
        journal.flush()
        store.flush()
        savingError = store.failures.values.first
    }
    func switchTo(_ summary: NotebookSummary) {
        guard !navigationBlocked else { return }
        do { switchTo(summary.id == book.id ? book : try store.load(summary.id)) }
        catch { self.error = error.localizedDescription }
    }
    /// UI entry point. Ignore superseded loads and reload if a generation
    /// committed to the target while its file was being read.
    func openNotebook(_ summary: NotebookSummary, then: @escaping @MainActor () -> Void = {}) {
        opening?.cancel()
        guard !navigationBlocked else { return }
        guard summary.id != book.id else { switchTo(book); then(); return }
        opening = Task { [weak self, store] in
            do {
                let value = try await Task.detached(priority:.userInitiated) { try store.load(summary.id) }.value
                guard let self, !Task.isCancelled, !self.navigationBlocked,
                      let latest = self.others.first(where:{ $0.id == summary.id }) else { return }
                if latest.modified != summary.modified { self.openNotebook(latest,then:then); return }
                self.switchTo(value)
                then()
            } catch { if !Task.isCancelled { self?.error = error.localizedDescription } }
        }
    }
    func message(_ text: String) {
        noticeTask?.cancel()
        notice = text
        noticeTask = Task {
            try? await Task.sleep(for:.seconds(3))
            if !Task.isCancelled { notice = nil }
        }
    }
    func switchTo(_ next: Notebook, new: Bool = false) {
        guard !navigationBlocked else { return }
        opening?.cancel()
        opening = nil
        fly = nil
        page = .notebook
        error = nil
        guard next.id != book.id else { return }
        setupReturn = nil
        panel = nil
        readingHistory = ReadingHistory()
        readerQuery = ""
        large = false
        drawer = nil
        filters[book.id] = (sourceFilter,savedFilter,includedOnly)
        (sourceFilter,savedFilter,includedOnly) = filters[next.id] ?? ("","",false)
        jump = nil
        if book.chatDraft != persistedDraft { save() }
        importDrafts[book.id] = NotebookDraft(text:importText,title:importTitle,address:address,question:question)
        let saved = importDrafts[next.id] ?? journal.state.pastes[next.id] ?? NotebookDraft()
        importText = saved.text
        importTitle = saved.title
        address = saved.address
        others.removeAll { $0.id == next.id }
        others.insert(NotebookSummary(book),at:0)
        book = next
        fingerprints.removeAll()
        question = journal.state.composers[currentRow] ?? importDrafts[next.id]?.question ?? next.chatDraft ?? ""
        retry = nil
        studioNotes = false
        preferences?.set(book.id.uuidString,forKey:"notebook")
        if new { save() }
    }
    func deleteBook() {
        guard !busy, !navigationBlocked, !importing || imports?.notebook != book.id else { return }
        flush()
        do {
            let next = try others.first.map { try store.load($0.id) }
            try store.trash(book.id)
            Task { await PassageIndex.shared.clear() }
            removed.insert(book.id)
            let old = book.id
            switchTo(next ?? Notebook(title:"Untitled notebook"),new:next == nil)
            others.removeAll { $0.id == old }
            importDrafts[old] = nil
            if imports?.notebook == old { imports = nil }
            journal.forgetNotebook(old)
            importKeys = importKeys.filter { $0.key.notebook != old }
            if completedTask?.row.notebook == old { completedTask = nil }
        } catch { self.error = error.localizedDescription }
    }
    var fingerprints = [UUID:Int]()
}
