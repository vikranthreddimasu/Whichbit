import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct Library: Sendable {
    let folder: URL
    // Preserve the original on-disk location and .folio backups across app renames.
    static let shared: Library = {
        #if DEBUG
        if Bundle.main.bundleIdentifier == "studio.folio.review" {
            return Library(folder:URL.temporaryDirectory.appending(path:"WhichbitReview-\(ProcessInfo.processInfo.processIdentifier)"))
        }
        #endif
        return Library(folder:URL.applicationSupportDirectory.appending(path:"Folio/Notebooks"))
    }()
    func url(_ id: UUID) -> URL { folder.appending(path:id.uuidString + ".folio") }
    func open() throws -> ([Notebook], [String]) {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var books = [Notebook]()
        var skipped = [String]()
        for file in try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) where file.pathExtension == "folio" {
            do {
                let book = try Notebook.decode(Data(contentsOf:file))
                guard file.lastPathComponent == url(book.id).lastPathComponent else { throw Problem("Unexpected filename") }
                books.append(book)
            } catch { skipped.append(file.lastPathComponent) }
        }
        return (books.sorted { $0.modified > $1.modified }, skipped)
    }
    func save(_ book: Notebook) throws {
        try JSONEncoder().encode(book).write(to:url(book.id),options:.atomic)
    }
}

@Observable @MainActor final class Engine {
    var api = Ollama()
    var models = [LocalModel]()
    var model = UserDefaults.standard.string(forKey:"model") ?? "" {
        didSet { UserDefaults.standard.set(model, forKey:"model") }
    }
    var context = UserDefaults.standard.integer(forKey:"context") == 0 ? 8192 : UserDefaults.standard.integer(forKey:"context") {
        didSet { UserDefaults.standard.set(context,forKey:"context") }
    }
    var ready: Bool { online && models.contains { $0.name == model } }
    var checking = false
    var online = false
    var progress: Double?
    var status = ""
    var issue = ""
    var activity: ModelActivity?
    var transfer: Task<Void,Never>?
    var isRemoving: Bool { if case .removing = activity { true } else { false } }
    var managing: Bool {
        if case .downloading = activity { return true }
        return checking || isRemoving || transfer != nil
    }
    var process: Process?

    func refresh() async {
        guard !managing else { return }
        activity = nil
        checking = true
        issue = ""
        defer { checking = false }
        do {
            if let available = try? await api.models() { set(available); return }
            let runtime = Bundle.main.resourceURL?.appending(path:"Ollama/ollama")
            if let runtime, FileManager.default.isExecutableFile(atPath:runtime.path) {
                api.port = 11485
                if let available = try? await api.models() { set(available); return }
                if process?.isRunning != true {
                    let proc = Process()
                    proc.executableURL = runtime
                    proc.arguments = ["serve"]
                    var env = ProcessInfo.processInfo.environment
                    env["OLLAMA_NO_CLOUD"] = "1"
                    env["OLLAMA_HOST"] = "127.0.0.1:11485"
                    env["OLLAMA_NUM_PARALLEL"] = "1"
                    env["OLLAMA_MODELS"] = URL.homeDirectory.appending(path:".ollama/models").path
                    proc.environment = env
                    proc.standardOutput = FileHandle.nullDevice
                    proc.standardError = FileHandle.nullDevice
                    try proc.run()
                    process = proc
                }
                for _ in 0..<30 {
                    try await Task.sleep(for:.milliseconds(200))
                    if let available = try? await api.models() { set(available); return }
                }
            }
            throw Problem("Start Ollama on this Mac, then click Refresh.")
        } catch { online = false; issue = error.localizedDescription }
    }
    private func set(_ available: [LocalModel]) {
        online = true
        models = available.sorted { $0.name < $1.name }
        if !ready {
            // Never silently switch to an arbitrary installed model on refresh.
            model = ""
        }
    }
    func pull(_ tag: String, selectWhenReady: Bool = false) {
        guard online, !managing, Ollama.valid(tag), !tag.lowercased().contains("embed") else { return }
        let previous = model
        activity = .downloading(tag)
        progress = nil
        status = "Connecting to the registry…"
        transfer = Task {
            defer { transfer = nil; progress = nil; status = "" }
            do {
                try await api.pull(tag) { [weak self] message, fraction in
                    await MainActor.run { self?.status = message; self?.progress = fraction }
                }
                try Task.checkCancellation()
                set(try await api.models())
                guard let match = models.first(where:{ $0.name.lowercased() == tag.lowercased() || $0.name.lowercased() == tag.lowercased() + ":latest" }) else {
                    throw Problem("Ollama did not list this as a local chat model. Check the tag or try a suggested model.")
                }
                if model.isEmpty || (selectWhenReady && model == previous) { model = match.name }
                activity = .complete(match.name)
            } catch {
                activity = Task.isCancelled ? .cancelled(tag) : .failed(tag,Self.downloadMessage(error))
            }
        }
    }

    static func downloadMessage(_ error: Error) -> String {
        let detail = error.localizedDescription
        let text = detail.lowercased()
        if text.contains("file does not exist") || text.contains("not found") {
            return "Ollama couldn’t find that model. Check the spelling and version."
        }
        if text.contains("no space left") {
            return "There isn’t enough space in the Ollama model folder. Free up disk space and retry."
        }
        if text.contains("timeout") || text.contains("timed out") || text.contains("no such host") {
            return "The registry didn’t respond. Check your internet connection and retry."
        }
        if let urlError = error as? URLError, urlError.code == .cannotConnectToHost {
            return "Can’t connect to Ollama. Click Refresh to reconnect."
        }
        return detail
    }

    func remove(_ tag: String) {
        guard online, !managing, models.contains(where:{ $0.name == tag }) else { return }
        activity = .removing(tag)
        transfer = Task {
            defer { transfer = nil }
            do {
                try await api.remove(tag)
                set(models.filter { $0.name != tag })
                activity = nil
            } catch { activity = .removalFailed(tag,error.localizedDescription) }
        }
    }
}

enum Panel: Identifiable {
    case source(UUID), output(UUID), generate(Format), note(Turn?), passages([Evidence],Int,UUID? = nil), paste
    var id: String {
        switch self {
        case .source(let id), .output(let id): id.uuidString
        case .generate(let format): format.rawValue
        case .note(let turn): turn?.id.uuidString ?? "note"
        case .passages(_,_,let turn): "passages-" + (turn?.uuidString ?? "sample")
        case .paste: "paste"
        }
    }
}

enum PageMode { case notebook, library, settings }
enum Fly: Hashable {
    case web, books, sidebarBooks, welcomeBooks, suggestions, actions, models, scope, studioScope, composerAdd, sidebarAdd, add, search, create, rename, source, output, row(UUID)
    var centered: Bool { self == .search || self == .create || self == .rename || self == .add }
}
enum Preference: String, CaseIterable {
    case general = "General", models = "Local models", chat = "Chat", shortcuts = "Keyboard shortcuts", data = "Data and privacy"
    var icon: String {
        switch self {
        case .general: "gearshape"
        case .models: "cpu"
        case .chat: "text.bubble"
        case .shortcuts: "keyboard"
        case .data: "lock"
        }
    }
}

@MainActor @Observable final class Desk {
    var book: Notebook
    var others = [Notebook]()
    var engine = Engine()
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
        fly != nil || error != nil || page != .notebook || panel != nil || showStudio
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
                readingHistory.record(panel,query:readerQuery,passage:outputPassage)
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
        panel = item
        readerQuery = query
    }
    func closePanel() {
        fly = nil
        if panel != nil { panel = nil; large = false }
        else { showStudio = false }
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
    func toggleStudio() {
        page = .notebook
        fly = nil
        if panel != nil { panel = nil; large = false; showStudio = true }
        else { showStudio.toggle() }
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
    var showSources = true
    var showStudio = false
    var studioNotes = false
    var retry: (() -> Void)?
    private var noticeTask: Task<Void,Never>?
    private let library: Library
    private let saves = DispatchQueue(label:"Whichbit.saves",qos:.utility)
    private var revision = 0
    var savingError: String?

    init(library: Library = .shared, preferences: UserDefaults? = nil) {
        self.preferences = preferences
        explorer = ModelExplorer(preferences:preferences)
        self.library = library
        do {
            let (books,skipped) = try library.open()
            let previous = UserDefaults.standard.string(forKey:"notebook")
            let first = books.first { $0.id.uuidString == previous } ?? books.first
            book = first ?? .sample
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
    func flush() { saves.sync {} }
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
        showStudio = false
        jump = nil
        importDrafts[book.id] = NotebookDraft(text:importText,title:importTitle,address:address,question:question)
        let saved = importDrafts[next.id] ?? NotebookDraft()
        importText = saved.text
        importTitle = saved.title
        address = saved.address
        others.removeAll { $0.id == next.id }
        others.insert(book,at:0)
        book = next
        question = saved.question
        retry = nil
        studioNotes = false
        UserDefaults.standard.set(book.id.uuidString,forKey:"notebook")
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
    func restore() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension:"folio") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            var copy = try Notebook.decode(Data(contentsOf:url))
            copy.id = UUID()
            switchTo(copy,new:true)
        } catch { self.error = error.localizedDescription }
    }

    func run(_ title: String, action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        activity = title
        error = nil
        retry = nil
        job = Task { [self] in
            defer { activeFormat = nil; activity = ""; job = nil; pending = ""; streaming = "" }
            do { try await action() }
            catch {
                if !pending.isEmpty { question = pending }
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    retry = { [weak self] in self?.run(title,action:action) }
                }
            }
        }
    }
    func add(_ source: Source) throws {
        guard !book.sources.contains(where: { $0.pages == source.pages }) else { throw Problem("This text is already in the notebook.") }
        book.sources.append(source)
        book.example = false
        save()
    }
    func files(_ urls: [URL]) {
        guard !busy, !urls.isEmpty else { return }
        fly = nil
        run("Reading files…") { [unowned self] in
            var failures = [String]()
            for (i,url) in urls.enumerated() {
                try Task.checkCancellation()
                activity = "Reading \(i+1) of \(urls.count) · \(url.lastPathComponent)"
                do {
                    let source = try await Importer.file(url)
                    try Task.checkCancellation()
                    try add(source)
                } catch { failures.append(url.lastPathComponent + " — " + error.localizedDescription) }
            }
            try Task.checkCancellation()
            if !failures.isEmpty { self.error = failures.joined(separator:"\n") }
            else { message(urls.count == 1 ? "Source added" : "\(urls.count) sources added") }
        }
    }
    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Importer.extensions.compactMap { UTType(filenameExtension:$0) }
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { files(panel.urls) }
    }
    func generate(_ format: Format? = nil, focus: String, limit: Int = 6) {
        guard !busy else { return }
        guard !book.selected.isEmpty else { fly = book.sources.isEmpty ? .add : .scope; return }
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
            let snapshot = book
            if format == nil { pending = prompt; question = "" }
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
                if page == .notebook && (panel == nil || panel?.id == format.rawValue) && fly == nil { show(.output(output.id)) }
                else { message("Saved to Studio") }
            } else {
                book.turns.append(Turn(question:prompt,answer:result,model:model,evidence:refs))
            }
            save()
        }
    }
    func export(_ name: String, ext: String, data: () throws -> Data) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name.replacingOccurrences(of:"/",with:"-") + "." + ext
        panel.allowedContentTypes = [UTType(filenameExtension:ext) ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try data().write(to:url,options:.atomic); message("Exported " + url.lastPathComponent) }
        catch { self.error = error.localizedDescription }
    }
    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType:.string)
        message("Copied to clipboard")
    }
}
