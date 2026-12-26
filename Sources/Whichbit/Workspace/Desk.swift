import Foundation
import Observation

@MainActor @Observable final class Desk {
    var book: Notebook
    var others = [Notebook]()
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
        didSet { outputPassage = nil }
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
    private struct NotebookDraft {
        var text = ""
        var title = ""
        var address = ""
        var question = ""
    }
    private var importDrafts: [UUID:NotebookDraft] = [:]
    var importTitle = ""
    var importText = ""
    var address = ""
    var drafts: [String:String] = [:]
    var noteTitles: [String:String] = [:]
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
    var pending = ""
    var streaming = ""
    var activity = ""
    var job: Task<Void,Never>?
    var busy: Bool { job != nil }
    var isFullScreen = false
    var expandedNotebooks = Set<UUID>()
    var expandedLists = Set<UUID>()
    var showSidebar = true
    var drawer: Drawer?
    var sourceFilter = ""
    var savedFilter = ""
    var includedOnly = false
    var studioNotes = false
    var retry: (() -> Void)?
    private var noticeTask: Task<Void,Never>?
    private let library: Library
    private let saves = DispatchQueue(label:"Whichbit.saves",qos:.utility)
    private var revision = 0
    var savingError: String?

    init(library: Library = .shared, preferences: UserDefaults? = nil) {
        self.preferences = preferences
        engine = Engine(preferences: preferences)
        explorer = ModelExplorer(preferences:preferences)
        self.library = library
        do {
            let (books,skipped) = try library.open()
            let previous = preferences?.string(forKey:"notebook")
            let first = books.first { $0.id.uuidString == previous } ?? books.first
            book = first ?? .sample
            question = book.chatDraft ?? ""
            others = books.filter { $0.id != first?.id }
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
    func save() {
        book.modified = Date()
        revision += 1
        let sequence = revision
        book.chatDraft = question.isEmpty ? nil : question
        let value = book
        saves.async { [library, weak self] in
            do {
                try library.save(value)
                Task { @MainActor [weak self] in
                    if self?.revision == sequence { self?.savingError = nil }
                }
            } catch {
                let detail = error.localizedDescription
                Task { @MainActor [weak self] in self?.savingError = detail }
            }
        }
    }
    // A context menu in another group must never switch the active notebook or
    // dismiss a reader. Serialize with earlier saves before publishing the edit.
    func updateOther(_ id: UUID, change: (inout Notebook) -> Void) {
        guard !busy, let i = others.firstIndex(where:{ $0.id == id }) else { return }
        var copy = others[i]
        change(&copy)
        copy.modified = Date()
        do {
            try saves.sync { try library.save(copy) }
            others[i] = copy
            importDrafts[id]?.question = copy.chatDraft ?? ""
            fly = nil
        } catch { fly = nil; self.error = error.localizedDescription }
    }
    func flush() {
        if !busy && (book.chatDraft ?? "") != question { save() }
        saves.sync {}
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
        guard !busy else { return }
        fly = nil
        page = .notebook
        error = nil
        guard next.id != book.id else { return }
        panel = nil
        readingHistory = ReadingHistory()
        readerQuery = ""
        large = false
        drawer = nil
        sourceFilter = ""; savedFilter = ""; includedOnly = false
        jump = nil
        if (book.chatDraft ?? "") != question { save() }
        importDrafts[book.id] = NotebookDraft(text:importText,title:importTitle,address:address,question:question)
        let saved = importDrafts[next.id] ?? NotebookDraft()
        importText = saved.text
        importTitle = saved.title
        address = saved.address
        others.removeAll { $0.id == next.id }
        others.insert(book,at:0)
        book = next
        question = importDrafts[next.id]?.question ?? next.chatDraft ?? ""
        retry = nil
        studioNotes = false
        preferences?.set(book.id.uuidString,forKey:"notebook")
        if new { save() }
    }
    func deleteBook() {
        guard !busy else { return }
        flush()
        do {
            try FileManager.default.trashItem(at:library.url(book.id),resultingItemURL:nil)
            let old = book.id
            switchTo(others.first ?? Notebook(title:"Untitled notebook"),new:others.isEmpty)
            others.removeAll { $0.id == old }
            importDrafts[old] = nil
        } catch { self.error = error.localizedDescription }
    }
}
