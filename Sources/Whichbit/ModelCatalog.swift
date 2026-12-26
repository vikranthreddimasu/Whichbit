import Foundation

/// A small offline catalog. The registry can change sizes between releases.
struct ModelChoice: Identifiable {
    let id: String
    let title: String
    let sizeMB: Int
    // Snapshot of the public tags. Match installed aliases without a network request.
    let digest: String
    static let all = [
        Self(id:"gemma3:1b",title:"Gemma 3 1B",sizeMB:806,digest:"97558784bdc9"),
        Self(id:"qwen3:1.7b",title:"Qwen3 1.7B",sizeMB:1400,digest:"8f68893c685c"),
        Self(id:"llama3.2:3b",title:"Llama 3.2 3B",sizeMB:2000,digest:"a80c4f17acd5"),
        Self(id:"qwen3:4b",title:"Qwen3 4B",sizeMB:2500,digest:"359d7dd4bcda"),
        Self(id:"gemma3:4b",title:"Gemma 3 4B",sizeMB:3400,digest:"68ceab7e468a"),
        Self(id:"qwen3:8b",title:"Qwen3 8B",sizeMB:5200,digest:"500a1f067a9f")
    ]
    static func title(for tag: String) -> String {
        all.first { $0.id == tag }?.title ?? tag.replacingOccurrences(of:":latest",with:"")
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
    var size: String { ByteCountFormatter.string(fromByteCount:Int64(sizeMB)*1_000_000,countStyle:.file) }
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

    // Editorial preferences, not measured performance scores. Within a tier,
    // prefer the current model, then another local copy, then a download.
    private func tiers(memory: Int) -> [[String]] {
        let small = "qwen3:1.7b", tiny = "gemma3:1b", notes = "llama3.2:3b"
        let balanced = "qwen3:4b", prose = "gemma3:4b", deep = "qwen3:8b"
        switch self {
        case .everyday:
            return memory < 16 ? [[small,notes,balanced],[prose],[tiny],[deep]]
                : [[balanced,prose,notes,deep],[small],[tiny]]
        case .fast: return [[small,tiny],[notes],[balanced]]
        case .summary: return [[notes,balanced,prose,deep],[small],[tiny]]
        case .compare: return [[deep],[balanced,prose],[notes,small]]
        case .writing: return [[prose],[balanced,deep],[notes,small]]
        }
    }

    func pick(mac: MacCapacity, models: [LocalModel], current: String) -> ModelPick? {
        var runtime = mac
        runtime.freeBytes = nil // Installed files need no additional download space.
        for tier in tiers(memory:mac.memoryGB) {
            let options = tier.compactMap { id in ModelChoice.all.first { $0.id == id } }
            let local = models.filter { $0.local && runtime.fit(Int(ceil(Double($0.size)/1e6))) == .good }
            for model in local.filter({ $0.name == current }) + local.filter({ $0.name != current }) {
                if let choice = options.first(where:{ choice in
                    model.name == choice.id || model.digest?.replacingOccurrences(of:"sha256:",with:"").hasPrefix(choice.digest) == true
                }) {
                    return ModelPick(choice:choice,installed:model,goal:self)
                }
            }
            if let choice = options.first(where:{ option in
                mac.fit(option.sizeMB) == .good && !models.contains { $0.name == option.id }
            }) {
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
        switch goal {
        case .everyday:
            return choice.sizeMB <= 1400 ? "A lightweight starting point for questions about short passages." :
                "A good starting point for questions, notes and study guides."
        case .fast:
            return "For finding a date, definition or quote when a short answer is enough."
        case .summary:
            return choice.sizeMB <= 1400 ? "Start with one short section at a time for clearer summaries." :
                "For turning articles and meeting notes into key points and action items."
        case .compare:
            return choice.id == "qwen3:8b" ? "For weighing conflicting evidence across sources. Expect slower replies." :
                "For comparing two passages at a time. Break longer comparisons into smaller questions."
        case .writing:
            return choice.id == "gemma3:4b" ? "For rewriting notes as polished drafts, including across languages." :
                "For drafting outlines and rewriting short passages from your notes."
        }
    }
}
