import Foundation

/// A small offline catalog. The registry can change sizes between releases.
struct ModelChoice: Identifiable {
    let id: String
    let title: String
    let sizeMB: Int
    // Snapshot of the public tags. Match installed aliases without a network request.
    let digest: String
    var mlxDigest: String? = nil

    func matches(_ model: LocalModel) -> Bool {
        if model.name == id { return true }
        guard let hash = model.digest?.replacingOccurrences(of:"sha256:",with:"") else { return false }
        return hash.hasPrefix(digest) || mlxDigest.map { hash.hasPrefix($0) } == true
    }
    static let all = [
        Self(id:"gemma4:12b",title:"Gemma 4 12B",sizeMB:8022,digest:"6114515d63c1",mlxDigest:"c7597fc90b86"),
        Self(id:"gpt-oss:20b",title:"GPT-OSS 20B",sizeMB:13794,digest:"f38aa0c53da5"),
        Self(id:"gemma3:4b",title:"Gemma 3 4B",sizeMB:3351,digest:"68ceab7e468a"),
        Self(id:"llama3.2:3b",title:"Llama 3.2 3B",sizeMB:2020,digest:"a80c4f17acd5"),
        Self(id:"gemma3:1b",title:"Gemma 3 1B",sizeMB:807,digest:"97558784bdc9")
    ]
    var attribution: String {
        switch id {
        case "gemma4:12b": "Google · Everyday"
        case "gpt-oss:20b": "OpenAI · Advanced"
        case "llama3.2:3b": "Meta · Lightweight"
        default: "Google · Lightweight"
        }
    }

    static func canFeature(_ tag: String) -> Bool {
        let family = tag.lowercased().prefix(while:{ $0 != ":" })
        return !family.contains("qwen") && !family.contains("deepseek")
    }

    static func title(for tag: String) -> String {
        if tag == "inkling-2-mini" || tag == "inkling-2-mini:latest" { return "Inkling 2 Mini" }
        return all.first { $0.id == tag }?.title ?? tag.replacingOccurrences(of:":latest",with:"")
    }
    static func parse(_ input: String) -> String? {
        var tag = input.trimmed.lowercased()
        for prefix in ["ollama pull ","ollama run "] where tag.hasPrefix(prefix) {
            tag = String(tag.dropFirst(prefix.count)).trimmed
            break
        }
        guard Ollama.valid(tag), !tag.contains("embed") else { return nil }
        return tag.contains(":") ? tag : tag + ":latest"
    }
    var size: String {
        // Ollama can serve an MLX or GGUF build for the same tag. Budget for the larger one.
        if mlxDigest != nil { return "7.7–8 GB" }
        return ByteCountFormatter.string(fromByteCount:Int64(sizeMB)*1_000_000,countStyle:.file)
    }
}

enum ModelActivity: Equatable {
    case downloading(String), complete(String), failed(String,String), cancelled(String)
    case removing(String), removalFailed(String,String)
    var tag: String {
        switch self {
        case .downloading(let name),.complete(let name),.failed(let name,_),.cancelled(let name),
             .removing(let name),.removalFailed(let name,_): name
        }
    }
}

struct ChatStyle: Sendable {
    var length = "Balanced"
    var layout = "Auto"
    var followUps = true

    static func saved(in defaults: UserDefaults = .standard) -> Self {
        Self(length:defaults.string(forKey:"answerLength") ?? "Balanced",
             layout:defaults.string(forKey:"answerLayout") ?? "Auto",
             followUps:defaults.object(forKey:"useFollowUps") as? Bool ?? true)
    }

    var instruction: String {
        let form = switch layout {
        case "Bullets": "Use a plain bulleted list with one idea per line."
        case "Prose": "Write connected paragraphs without list markers."
        default: "Give a direct, useful answer in short paragraphs."
        }
        let depth = switch length {
        case "Brief": " Keep to the essential answer in at most three sentences."
        case "Detailed": " Explain the reasoning, relevant examples, and limitations when supported."
        default: ""
        }
        return form + depth + " Cite each factual claim inline with a passage number like [1] or [2]. Never invent references. If the passages are insufficient, say what is missing."
    }
}

enum ModelGoal: String, CaseIterable {
    case everyday = "Everyday", fast = "Quick answers", summary = "Summaries"
    case compare = "Compare sources", writing = "Writing"

    // Rank by task first. An installed alias can replace a download of the same weights.
    private var ranking: [String] {
        let everyday = "gemma4:12b", reasoning = "gpt-oss:20b"
        let compact = ["gemma3:4b","llama3.2:3b","gemma3:1b"]
        switch self {
        case .compare: return [reasoning,everyday] + compact
        case .fast: return compact
        case .everyday,.summary,.writing: return [everyday,reasoning] + compact
        }
    }

    func pick(mac: MacCapacity, models: [LocalModel], current: String) -> ModelPick? {
        var runtime = mac
        runtime.freeBytes = nil
        let local = models.filter { $0.local && ModelChoice.canFeature($0.name) }
        for id in ranking {
            guard let choice = ModelChoice.all.first(where:{ $0.id == id }) else { continue }
            let matches = local.filter(choice.matches)
            let usable = matches.filter { runtime.fit(Int(ceil(Double($0.size)/1e6))) == .good }
            if let installed = usable.first(where:{ $0.name == current }) ?? usable.first {
                return ModelPick(choice:choice,installed:installed,goal:self)
            }
            if matches.isEmpty, mac.fit(choice.sizeMB) == .good {
                return ModelPick(choice:choice,installed:nil,goal:self)
            }
        }
        return nil
    }
}

struct ModelPick {
    let choice: ModelChoice
    let installed: LocalModel?
    let goal: ModelGoal

    var reason: String {
        if choice.id == "gemma3:1b" { return "A small model for short passages. Check important details against the source." }
        switch goal {
        case .everyday: return "For questions about your files, notes and study guides."
        case .fast: return "A smaller model for short answers and quick lookups."
        case .summary: return "For summarizing articles and pulling key points from notes."
        case .compare:
            return choice.id == "gpt-oss:20b" ? "For reasoning across sources and spotting contradictions. Replies may take longer." :
                "For comparing passages with less memory. Start with two sources at a time."
        case .writing: return "For turning your notes into outlines and drafts."
        }
    }
}
