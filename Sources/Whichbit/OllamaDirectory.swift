import Foundation

// Fit describes memory headroom, not a benchmark. A model's download size
// excludes the runtime, the KV cache and other apps sharing unified memory.
struct MacCapacity: Sendable {
    var memoryGB: Int
    var context: Int
    var freeBytes: Int64?

    enum Fit: String, Sendable {
        case good = "Good fit", tight = "Tight on memory", large = "Likely too large"
        case storage = "Low disk space", unknown = "Check sizes", context = "Short context"
    }

    func fit(_ version: RegistryVersion) -> Fit {
        let result = fit(version.mb)
        guard result == .good, let limit = version.contextTokens, limit < context else { return result }
        return .context
    }

    func fit(_ mb: Int?) -> Fit {
        guard let mb, mb > 0 else { return .unknown }
        if let freeBytes, freeBytes < Int64(mb)*1_000_000 { return .storage }
        let reserve = max(3.0,Double(memoryGB)*0.25)
        // Registry sizes are decimal MB. Physical memory and the reserve are in GiB.
        let working = Double(mb) * 1_000_000 / 1_073_741_824 * 1.15 + Double(context)/4096
        if working <= Double(memoryGB) - reserve { return .good }
        return working <= Double(memoryGB) - 1 ? .tight : .large
    }
    var caption: String {
        let disk = freeBytes.map { bytes in
            let gb = bytes / 1_000_000_000
            return "  ·  " + (gb == 0 ? "<1" : String(gb)) + " GB disk available"
        } ?? ""
        return "\(memoryGB) GB memory  ·  \(context/1024)K context" + disk
    }
}

struct ModelFamily: Codable, Identifiable, Sendable {
    let id: String
    let summary: String
    let traits: [String]
    let sizes: [String]

    var title: String { Self.display(id) }
    static func display(_ id: String) -> String {
        for (token,label) in [("llama","Llama"),("qwen","Qwen"),("gemma","Gemma"),("mistral","Mistral"),("deepseek","DeepSeek"),("phi","Phi"),("gpt","GPT"),("smollm","SmolLM")] {
            guard id.hasPrefix(token) else { continue }
            let suffix = id.dropFirst(token.count)
            if suffix.isEmpty { return label }
            if suffix.first?.isNumber == true { return label + (token == "qwen" ? "" : " ") + suffix }
            if suffix.first == "-" { return label + suffix }
        }
        return id
    }
    var restriction: String? {
        if traits.contains("embedding") || id.contains("embed") { return "Embeddings" }
        if traits.contains("decision") { return "Decision model" }
        if id.contains("ocr") || id.contains("safeguard") || id.contains("guard") || id == "phonon" { return "Specialized" }
        if traits.contains("cloud") && sizes.isEmpty { return "Cloud only" }
        return nil
    }

    // The index reports parameter counts, not bytes. Only estimate common
    // dense sizes here. Use the actual listed files in the family view.
    var startingMB: Int? {
        let numbers = sizes.compactMap { value -> Double? in
            guard let number = Double(value.dropLast()) else { return nil }
            return value.last == "b" ? number * 1000 : number
        }
        return numbers.min().map { Int(min(1e9,$0 * 0.7 + 300)) }
    }

    var terms: String {
        let base = ([id,summary] + traits + sizes).joined(separator:" ").lowercased()
        var related = ""
        if id == "gpt-oss" { related += " openai" }
        if id.hasPrefix("gemma") { related += " google" }
        if traits.contains("thinking") || base.contains("reasoning") { related += " reasoning research analysis math compare" }
        if base.contains("code") || base.contains("coding") || base.contains("programming") { related += " code coding programming developer" }
        if base.contains("multilingual") || base.contains("languages") || base.contains("translation") { related += " multilingual languages translation translate" }
        if let startingMB, startingMB < 3000 { related += " quick fast small lightweight" }
        if ["gpt-oss","gemma3","llama3.2","mistral","llama3.1","gemma4"].contains(id) { related += " everyday writing write rewriting notes summaries summary summarize documents document pdfs papers study guide studying questions answers reading research chat" }
        return base + related
    }
    func matches(_ query: String) -> Bool {
        let q = String(query.lowercased().prefix(150).split(separator:":",omittingEmptySubsequences:false).first ?? "")
        if q.isEmpty { return true }
        let index = terms
        let words = q.split(whereSeparator:\.isWhitespace)
        let keywords = words.filter { !["a","an","the","my","me","to","for","with","i","want","help"].contains($0) }
        return (keywords.isEmpty ? words : keywords).allSatisfy { index.contains($0) }
    }
}

struct RegistryVersion: Codable, Identifiable, Sendable {
    let id: String
    let mb: Int?
    let size: String
    let context: String
    let digest: String
    var tag: String { String(id.split(separator:":").last ?? "") }
    var canPull: Bool { mb != nil && Ollama.valid(id) && !id.lowercased().contains("embed") }
    var contextTokens: Int? {
        let label = context.uppercased()
        guard let n = Int(label.dropLast()), n > 0, n < 1_000_000 else { return nil }
        switch label.last {
        case "K": return n * 1024
        case "M": return n * 1024 * 1024
        default: return Int(label)
        }
    }
    func existing(in models: [LocalModel]) -> LocalModel? {
        if let exact = models.first(where:{ $0.name.lowercased() == id.lowercased() }) { return exact }
        if let choice = ModelChoice.all.first(where:{ $0.id == id && $0.mlxDigest != nil }),
           let installed = models.first(where:choice.matches) { return installed }
        // The library displays a 12-character digest for aliases such as :latest.
        return models.first { model in
            guard let hash = model.digest, digest.count >= 12 else { return false }
            return hash.replacingOccurrences(of:"sha256:",with:"").hasPrefix(digest)
        }
    }
    var standard: Bool {
        tag == "latest" || tag.wholeMatch(of:/e?[0-9]+(?:\.[0-9]+)?[bm]/) != nil
    }
    var title: String {
        ModelFamily.display(id.components(separatedBy:":")[0]) + " " + (tag == "latest" ? "· Default" : standard ? tag.uppercased() : tag)
    }
}

// Ollama's public /library and /tags pages expose a different inventory
// from /api/tags. Parse only the public index and same-family tag anchors.
// No scripts, WebView, images or arbitrary links are loaded.
enum OllamaDirectory {
    private static func clean(_ raw: Substring) -> String {
        var value = String(raw).replacing(/<[^>]*>/,with:" ")
        for (key,entity) in [("&amp;","&"),("&#39;","’"),("&#x27;","’"),("&quot;","\""),("&nbsp;"," "),("&lt;","<"),("&gt;",">")] {
            value = value.replacingOccurrences(of:key,with:entity)
        }
        return value.split(whereSeparator:\.isWhitespace).joined(separator:" ")
    }
    static func families(_ html: String) throws -> [ModelFamily] {
        var result = [ModelFamily]()
        var seen = Set<String>()
        for entry in html.components(separatedBy:"href=\"/library/").dropFirst() {
            guard let end = entry.firstIndex(of:"\"") else { continue }
            let name = String(entry[..<end])
            guard name.wholeMatch(of:/[a-z0-9][a-z0-9_.-]{0,99}/) != nil,
                  let close = entry.range(of:"</a>") else { continue }
            let body = entry[..<close.lowerBound]
            guard let paragraph = body.firstMatch(of:/<p\b[^>]*>([\s\S]*?)<\/p>/),
                  seen.insert(name).inserted else { continue }
            var traits = [String](), sizes = [String]()
            let badges = body[paragraph.range.upperBound...]
            for span in badges[..<(badges.range(of:"<svg")?.lowerBound ?? badges.endIndex)].matches(of:/<span\b[^>]*>\s*([a-zA-Z0-9_.-]+)\s*<\/span>/) {
                let word = String(span.1).lowercased()
                if word.wholeMatch(of:/e?[0-9]+(?:\.[0-9]+)?[bm]/) != nil { sizes.append(word) }
                else { traits.append(word) }
            }
            result.append(ModelFamily(id:name,summary:clean(paragraph.1).limited(600),traits:traits,sizes:sizes))
        }
        guard !result.isEmpty else { throw Problem("Ollama’s library format has changed. Try again later.") }
        return result
    }

    static func versions(_ html: String, family: String) throws -> [RegistryVersion] {
        var result = [RegistryVersion]()
        var seen = Set<String>()
        for entry in html.components(separatedBy:"href=\"/library/" + family + ":").dropFirst() {
            guard let end = entry.firstIndex(of:"\""), let close = entry.range(of:"</a>") else { continue }
            let tag = String(entry[..<end])
            guard tag.wholeMatch(of:/[A-Za-z0-9_.-]{1,128}/) != nil else { continue }
            guard let start = entry.firstIndex(of:">"), start < close.lowerBound else { continue }
            let body = clean(entry[entry.index(after:start)..<close.lowerBound])
            let sections = body.components(separatedBy:"•").map(\.trimmed)
            guard sections.count >= 3, let digest = sections[0].split(separator:" ").last,
                  digest.wholeMatch(of:/[0-9a-f]{12,64}/) != nil, seen.insert(tag).inserted else { continue }
            let size = sections[1]
            let amounts = size.matches(of:/([0-9]+(?:\.[0-9]+)?)\s*(MB|GB|TB)/).compactMap { part -> Int? in
                guard let n = Double(part.1), n > 0, n <= 1_000_000 else { return nil }
                let multiplier = part.2 == "TB" ? 1e6 : part.2 == "GB" ? 1e3 : 1
                return Int(ceil(n * multiplier))
            }
            let label = size.replacing(/([0-9])(MB|GB|TB)/) { "\($0.1) \($0.2)" }.replacingOccurrences(of:" - ",with:"–")
            let context = sections[2].replacingOccurrences(of:" context window",with:"")
            result.append(RegistryVersion(id:family+":"+tag,mb:amounts.max(),size:label.limited(42),context:context.limited(16),digest:String(digest)))
        }
        guard !result.isEmpty else { throw Problem("No version information available. Try refreshing the list.") }
        return result
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
    private static let client = URLSession(configuration:.ephemeral,delegate:NoRedirects(),delegateQueue:nil)
    static func fetch(_ family: String?) async throws -> String {
        var url = URL(string:"https://ollama.com/library")!
        if let family {
            guard family.wholeMatch(of:/[a-z0-9][a-z0-9_.-]{0,99}/) != nil else { throw Problem("Invalid family.") }
            url.append(path:family + "/tags")
        }
        let req = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:18)
        let (data,response) = try await client.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 8_000_000,
              let html = String(data:data,encoding:.utf8) else { throw Problem("Couldn’t load the Ollama library.") }
        return html
    }

    struct Listing<T: Codable & Sendable>: Codable, Sendable {
        let date: Date
        let items: [T]
        var stale: Bool { Date().timeIntervalSince(date) > 6 * 3600 }
    }

    @concurrent static func load<T: Codable & Sendable>(_ family: String?, refresh: Bool, parse: @Sendable (String) throws -> [T]) async throws -> Listing<T> {
        if let family, family.wholeMatch(of:/[a-z0-9][a-z0-9_.-]{0,99}/) == nil { throw Problem("Invalid family.") }
        let directory = URL.cachesDirectory.appending(path:"studio.folio.localnotebook/ollama-v1",directoryHint:.isDirectory)
        let url = directory.appending(path:family.map { "tags-" + $0 + ".json" } ?? "library.json")
        let cached = (try? Data(contentsOf:url)).flatMap { try? JSONDecoder().decode(Listing<T>.self,from:$0) }
        if let cached, !refresh && !cached.stale { return cached }
        do {
            let page = try await fetch(family)
            try Task.checkCancellation()
            let listing = Listing(date:Date(),items:try parse(page))
            try? FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            try? JSONEncoder().encode(listing).write(to:url,options:.atomic)
            return listing
        } catch {
            try Task.checkCancellation()
            if let cached, !refresh { return cached }
            throw error
        }
    }
}
