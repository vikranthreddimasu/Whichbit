import SwiftUI

enum LibraryFilter: String, CaseIterable {
    case all = "All", fits = "Good fit", writing = "Writing", reasoning = "Reasoning", coding = "Coding", languages = "Languages"
}

@MainActor @Observable final class ModelExplorer {
    var open = false
    private let preferences: UserDefaults?
    var goal: ModelGoal {
        didSet { preferences?.set(goal.rawValue,forKey:"modelGoal") }
    }

    init(preferences: UserDefaults? = nil) {
        self.preferences = preferences
        goal = preferences?.string(forKey:"modelGoal").flatMap(ModelGoal.init(rawValue:)) ?? .everyday
    }

    var query = "" { didSet { limit = 12 } }
    var filter = LibraryFilter.all { didSet { limit = 12 } }
    var limit = 12
    var selected: ModelFamily?
    var index: OllamaDirectory.Listing<ModelFamily>?
    var versions: OllamaDirectory.Listing<RegistryVersion>?
    var loading = false
    var error: String?
    var refresh = 0
    var requestID: String { (selected?.id ?? "") + "-" + String(refresh) }
    var showAll = false
    var versionQuery = "" { didSet { versionLimit = 12 } }
    var versionLimit = 12
    var warning: String?

    func enter(_ family: ModelFamily) {
        error = nil
        warning = nil
        versions = nil
        refresh = 0
        selected = family
        versionQuery = query.lowercased().hasPrefix(family.id + ":") ? String(query.dropFirst(family.id.count + 1)) : ""
        showAll = !versionQuery.isEmpty
    }
    func back() {
        refresh = 0
        error = nil
        warning = nil
        if selected != nil { selected = nil; versions = nil }
        else { open = false }
    }
    func clear() { query = ""; filter = .all }
    func close() {
        selected = nil
        versions = nil
        back()
    }

    func results(_ mac: MacCapacity) -> [ModelFamily] {
        let search = query.trimmed
        let matches = (index?.items ?? []).filter { family in
            switch filter {
            case .all: break
            case .fits: guard family.restriction == nil && mac.fit(family.startingMB) == .good else { return false }
            default: guard family.restriction == nil && family.matches(filter.rawValue) else { return false }
            }
            return family.matches(search)
        }
        guard !search.isEmpty else { return matches }
        let name = search.lowercased().components(separatedBy:":")[0]
        return matches.filter { $0.id == name } + matches.filter { $0.id != name && $0.id.hasPrefix(name) } + matches.filter { !$0.id.hasPrefix(name) }
    }

    func load(force: Bool) async {
        guard open else { return }
        let family = selected?.id
        if !force, family == nil ? (index != nil && index?.stale == false) : versions != nil { loading = false; return }
        loading = true
        error = nil
        defer { if !Task.isCancelled { loading = false } }
        do {
            if let family {
                let listing = try await OllamaDirectory.load(family,refresh:force) { try OllamaDirectory.versions($0,family:family) }
                try Task.checkCancellation()
                if selected?.id == family { versions = listing }
            } else {
                let listing = try await OllamaDirectory.load(nil,refresh:force,parse:OllamaDirectory.families)
                try Task.checkCancellation()
                index = listing
            }
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error is Problem ? error.localizedDescription : "Couldn’t reach Ollama’s library. Check your connection and retry."
        }
    }
}

extension Array where Element == RegistryVersion {
    // Prefer a standard local version with room to spare. Hide aliases with
    // the same digest only in the short list, never in the full tag search.
    func highlights(for mac: MacCapacity, preferred: String? = nil) -> [RegistryVersion] {
        // Keep every tag searchable, without featuring these families or sizes.
        guard let family = first?.id, ModelChoice.canFeature(family) else { return [] }
        let local = filter(\.canPull)
        let standard = local.filter(\.standard)
        let pool = (standard.isEmpty ? local : standard).sorted { a,b in
            if a.tag == "latest" || b.tag == "latest" { return b.tag == "latest" && a.tag != "latest" }
            return (a.mb ?? 0) < (b.mb ?? 0)
        }
        var seen = Set<String>()
        let choices = pool.filter { seen.insert($0.digest).inserted }.sorted { ($0.mb ?? 0) < ($1.mb ?? 0) }
        if let preferred, let match = local.first(where:{ $0.id == preferred && mac.fit($0) == .good }) {
            return [match] + choices.filter { $0.digest != match.digest }.prefix(3)
        }
        let target = Swift.min(5000,mac.memoryGB * 150)
        let selected = choices.filter { mac.fit($0) == .good }.min { abs(($0.mb ?? 0)-target) < abs(($1.mb ?? 0)-target) }
        guard let selected else { return Array(choices.prefix(4)) }
        return [selected] + choices.filter { $0.id != selected.id }.prefix(3)
    }
}

struct LibraryRefresh: View {
    let browser: ModelExplorer
    var body: some View {
        let date = browser.selected == nil ? browser.index?.date : browser.versions?.date
        let stale = browser.selected == nil ? browser.index?.stale : browser.versions?.stale
        HStack(spacing:6) {
            if let date {
                Text(stale == true ? "Saved copy" : "Updated").muted()
                Text(date,format:.relative(presentation:.named)).muted()
            }
            IconButton("arrow.clockwise","Refresh library") { browser.refresh += 1 }.disabled(browser.loading)
        }
    }
}

struct LibraryBrowser: View {
    @Bindable var browser: ModelExplorer
    let desk: Desk
    let mac: MacCapacity
    let download: (String) -> Void
    private var engine: Engine { desk.engine }
    private var locked: Bool { desk.busy || engine.managing || !engine.online }

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(mac.caption).muted().monospacedDigit()
                Spacer()
                if browser.selected == nil && engine.online && engine.activity == nil {
                    Button("Help me choose") { browser.back() }
                        .font(.control).buttonStyle(HoverStyle(corner:5)).foregroundStyle(Color.create)
                }
            }.id("heading")
            if desk.busy { Text("Model changes are available when the current task finishes.").muted() }
            if let error = browser.error {
                HStack {
                    Text(error).muted().fixedSize(horizontal:false,vertical:true)
                    Spacer()
                    Action("Retry","arrow.clockwise") { browser.refresh += 1 }
                }
            }
            if browser.loading {
                HStack(spacing:10) {
                    ProgressView().controlSize(.small)
                    Text(browser.selected == nil ? "Loading Ollama’s library…":"Checking available sizes…").muted()
                }.padding(.vertical,8)
            }
            if let family = browser.selected {
                detail(family)
            } else {
                directory
            }
        }
        .task(id:browser.requestID) { await browser.load(force:browser.refresh != 0) }
    }

    @ViewBuilder var directory: some View {
        let items = browser.results(mac)
        Entry(prompt:"Search tasks or models, like “summarize PDFs”",text:$browser.query,icon:"magnifyingglass")
        HStack(spacing:4) {
            ForEach(LibraryFilter.allCases,id:\.self) { option in
                let active = browser.filter == option
                Button { browser.filter = option } label: {
                    Text(option.rawValue).font(.control).lineLimit(1)
                        .foregroundStyle(active ? Color.ink : Color.muted)
                        .padding(.horizontal,10).frame(height:28)
                        .background(active ? Color.track : .clear,in:Capsule())
                }.buttonStyle(HoverStyle(corner:14)).accessibilityAddTraits(active ? .isSelected:[])
            }
        }
        if browser.index != nil {
            if items.isEmpty {
                VStack(spacing:10) {
                    Text("No matching models").font(.heading)
                    Text("Try a task like writing, or clear your filters.").muted()
                    Action("Clear filters") { browser.clear() }
                }.frame(maxWidth:.infinity).padding(.vertical,38)
            } else {
                HStack {
                    Text("\(items.count) " + (items.count == 1 ? "model family":"model families")).font(.heading)
                    Spacer()
                    Text("Estimated fit for the smallest size").muted()
                }.padding(.top,4)
                LazyVStack(spacing:0) {
                    ForEach(items.prefix(browser.limit)) { family in
                        Rule()
                        Button { browser.enter(family) } label: {
                            HStack(spacing:14) {
                                VStack(alignment:.leading,spacing:5) {
                                    Text(family.title).font(.heading).lineLimit(1)
                                    Text(family.summary).muted().lineLimit(2).lineSpacing(2)
                                        .frame(maxWidth:.infinity,alignment:.leading)
                                }
                                if let reason = family.restriction { Text(reason).muted().fixedSize() }
                                else { fitLabel(mac.fit(family.startingMB)) }
                                Image(systemName:"chevron.right").font(.captionUI).foregroundStyle(Color.faint)
                            }.padding(.vertical,13).padding(.horizontal,8)
                        }.buttonStyle(HoverStyle()).id(family.id)
                    }
                    if items.count > browser.limit {
                        Action("Show more","chevron.down") { browser.limit += 12 }.padding(.top,14)
                    }
                }
                Text("Estimates use the smallest listed parameter count. Open a model to check its download sizes. Search runs on this Mac.").muted().lineSpacing(3)
            }
        }
    }

    @ViewBuilder func detail(_ family: ModelFamily) -> some View {
        Text(family.summary).font(.ui).foregroundStyle(Color.muted).lineSpacing(4).fixedSize(horizontal:false,vertical:true)
        if let reason = family.restriction, reason != "Cloud only" {
            Text(reason + " · Whichbit needs a local model that can answer questions in text.").font(.control)
        }
        if let all = browser.versions?.items {
            let preferred = browser.goal.pick(mac:mac,models:engine.models,current:engine.model)?.choice.id
            let short = all.highlights(for:mac,preferred:preferred)
            let blocked = family.restriction != nil && family.restriction != "Cloud only"
            let local = all.filter(\.canPull)
            let rows = browser.showAll || short.isEmpty ? all.filter { browser.versionQuery.trimmed.isEmpty || $0.id.localizedCaseInsensitiveContains(browser.versionQuery.trimmed) } : short
            if local.isEmpty && !blocked {
                Text("No local download is listed. Whichbit keeps your notebooks on this Mac and doesn’t use cloud models.").font(.control).lineSpacing(3)
            }
            HStack {
                Text(browser.showAll || short.isEmpty ? "All versions":"Suggested sizes").font(.heading)
                Spacer()
                if !short.isEmpty && short.count < all.count {
                    Button(browser.showAll ? "Suggested sizes":"All versions (\(all.count))") {
                        browser.showAll.toggle(); browser.warning = nil; browser.versionQuery = ""
                    }.buttonStyle(HoverStyle(corner:5)).foregroundStyle(Color.create).font(.control)
                }
            }.padding(.top,4)
            if browser.showAll || short.isEmpty && all.count > 5 {
                Entry(prompt:"Filter versions by size or tag",text:$browser.versionQuery,icon:"magnifyingglass")
            }
            if rows.isEmpty { Text("No versions match this filter.").muted() }
            else {
                OptionGroup {
                    ForEach(rows.prefix(browser.versionLimit)) { item in
                        versionRow(item,blocked:blocked,featured:!browser.showAll && item.id == short.first?.id)
                    }
                }
                if rows.count > browser.versionLimit {
                    Action("More versions","chevron.down") { browser.versionLimit += 12 }
                }
            }
            if !blocked && !local.isEmpty {
                Text("Larger versions generally take longer to answer. Fit is an estimate based on size, memory and context. Whichbit sends text only.").muted().lineSpacing(3)
            }
        }
    }
    func fitLabel(_ fit: MacCapacity.Fit) -> some View {
        Text(fit.rawValue).font(.control).foregroundStyle(fit == .good ? Color.good : Color.muted).fixedSize()
    }

    func versionRow(_ item: RegistryVersion, blocked: Bool, featured: Bool) -> some View {
        let fit = mac.fit(item)
        let installed = item.existing(in:engine.models)
        return VStack(alignment:.leading,spacing:0) {
            HStack(spacing:14) {
                VStack(alignment:.leading,spacing:5) {
                    Text(browser.showAll ? item.id : item.title).font(.heading).lineLimit(2).truncationMode(.middle).help(item.id)
                    Text(item.size + "  ·  " + item.context + " context").muted()
                    if featured && fit == .good && installed == nil {
                        Text("Suggested for this Mac").font(.captionUI).foregroundStyle(Color.create)
                    }
                }
                Spacer(minLength:0)
                if blocked || !item.canPull {
                    Text(item.id.contains("cloud") || item.size.contains("Usage") ? "Cloud only":"Unavailable for chat").muted()
                } else if let installed {
                    if engine.model == installed.name {
                        Label("In use",systemImage:"checkmark").font(.control).foregroundStyle(Color.good)
                    } else {
                        Action("Use model") {
                            engine.model = installed.name
                        }.disabled(desk.busy || engine.isRemoving)
                    }
                } else {
                    fitLabel(fit)
                    Action("Download","arrow.down",featured && fit == .good ? .primary:.secondary) {
                        if fit == .good { download(item.id) }
                        else { browser.warning = item.id }
                    }.disabled(locked || fit == .storage).accessibilityLabel("Download " + item.id)
                }
            }.padding(.vertical,14)
            if browser.warning == item.id && installed == nil && fit != .storage {
                Rule()
                SettingRow(title:fit == .context ? "This version supports less text than your current setting." : "This model may run slowly or fail to load.",detail:fit == .context ? "Choose a longer context model or lower the window in Chat settings." : "Try a smaller version or reduce the context window in Chat settings.") {
                    HStack {
                        Action("Cancel") { browser.warning = nil }
                        Action("Download anyway") { browser.warning = nil; download(item.id) }.disabled(locked)
                    }
                }
            }
        }
    }
}
