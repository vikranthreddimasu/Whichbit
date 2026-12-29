import Foundation
import NaturalLanguage

/// Search rows are transient. Only selected excerpts become durable evidence.
struct Passage: Sendable {
    let source: UUID
    var title: String
    let location: String
    let text: String
    var features: PassageFeatures?
    var evidence: Evidence { Evidence(source:source,title:title,location:location,text:text) }
}

enum Retrieval {
    static func passages(_ source: Source) -> [Evidence] {
        split(source).map(\.evidence)
    }

    static func split(_ source: Source) -> [Passage] {
        let interval = Performance.begin("Split source")
        defer { Performance.end("Split source",interval) }
        var result = [Passage]()
        for page in source.pages {
            var rest = page.text[...]
            var index = 1
            while !rest.isEmpty {
                if Task.isCancelled { return [] }
                let head = rest.prefix(1350)
                var end = head.endIndex
                if end < rest.endIndex, let boundary = head.suffix(430).lastIndex(where: { $0 == "\n" || $0 == "." || $0 == " " }) {
                    end = rest.index(after: boundary)
                }
                let text = String(rest[..<end]).trimmed
                if !text.isEmpty {
                    result.append(Passage(source: source.id, title: source.title, location: page.label + " · §\(index)", text: text))
                }
                if end == rest.endIndex { break }
                rest = rest[rest.index(end, offsetBy: -120)...]
                index += 1
            }
        }
        return result
    }

    // Inverse document frequency plus length-normalized term counts.
    static func rank(_ passages: [Evidence], query: String, budget: Int, overview: Bool, semantic: Bool = false) -> [Evidence] {
        score(passages.map { Passage(source:$0.source,title:$0.title,location:$0.location,text:$0.text) },
              query:query,budget:budget,overview:overview,semantic:semantic)
    }

    static func score(_ passages: [Passage], query: String, budget: Int, overview: Bool, semantic: Bool) -> [Evidence] {
        guard !passages.isEmpty else { return [] }
        let words = Set(query.terms)
        var df: [String: Int] = [:]
        var counts = [[String: Int]]()
        var lengths = [Double]()
        var titles = [String: [String]]()
        for passage in passages {
            if Task.isCancelled { return [] }
            var hits = [String: Int]()
            if let row = passage.features {
                lengths.append(Double(row.length))
                for term in words { hits[term] = row.frequency[term] }
            } else {
                let tokens = passage.text.terms
                lengths.append(Double(tokens.count))
                for term in tokens where words.contains(term) { hits[term, default: 0] += 1 }
            }
            if titles[passage.title] == nil { titles[passage.title] = passage.title.terms.filter(words.contains) }
            for term in titles[passage.title] ?? [] { hits[term, default: 0] += 2 }
            for key in hits.keys { df[key, default: 0] += 1 }
            counts.append(hits)
        }
        let n = Double(passages.count)
        let avg = max(1, lengths.reduce(0,+) / n)
        var scores = counts.indices.map { i in
            var score = 0.0
            for term in counts[i].keys.sorted() {
                let tf = counts[i][term, default: 0]
                let idf = log((n + 1) / (Double(df[term] ?? 0) + 0.5))
                score += idf * Double(tf) * 2.2 / (Double(tf) + 0.3 + 0.9 * lengths[i] / avg)
            }
            return score
        }
        if semantic, !overview, !words.isEmpty, let embedding = NLEmbedding.sentenceEmbedding(for: .english) {
            let candidates = scores.indices.sorted { scores[$0] > scores[$1] }.prefix(80)
            for i in candidates {
                if Task.isCancelled { return [] }
                let distance = embedding.distance(between: query.limited(350), and: passages[i].text.limited(600))
                scores[i] += max(0, 1.0 - distance) * 2
            }
        }
        var remaining = budget
        var result = [Evidence]()
        var seen: [UUID:Int] = [:]
        var used = Set<Int>()
        while result.count < 18 && remaining > 140 {
            var best = -Double.infinity
            var choice: Int?
            for i in passages.indices where !used.contains(i) {
                let count = seen[passages[i].source, default: 0]
                let score = (scores[i] + (overview ? 3 : 0.1)) / (1 + Double(count) * (overview ? 2 : 0.35))
                if score > best { best = score; choice = i }
            }
            guard let i = choice else { break }
            used.insert(i)
            var ref = passages[i].evidence
            ref.text = ref.text.limited(remaining)
            result.append(ref)
            remaining -= ref.text.count + 90
            seen[ref.source, default: 0] += 1
        }
        return result
    }

    @concurrent static func retrieve(_ book: Notebook, query: String, overview: Bool, context: Int) async throws -> [Evidence] {
        let budget = max(0, context - ContextPlan.output(context)) * 3
        let results: [Evidence]
        if ProcessInfo.processInfo.environment["WHICHBIT_DISABLE_INDEX"] == "1" {
            results = score(book.selected.flatMap(split),query:query,budget:budget,overview:overview,semantic:true)
        } else {
            results = try await PassageIndex.shared.search(book,query:query,budget:budget,overview:overview,semantic:true)
        }
        try Task.checkCancellation()
        guard !results.isEmpty else { throw Problem("Select at least one source with readable text.") }
        return results
    }
}

struct PassageFeatures: Sendable {
    let length: Int
    let frequency: [String:Int]

    init(_ text: String) {
        let terms = text.terms
        length = terms.count
        frequency = terms.reduce(into:[:]) { $0[$1,default:0] += 1 }
    }
}

// One actor serializes builds. A second caller sees the completed entry, never a partial one.
actor PassageIndex {
    static let shared = PassageIndex()
    private struct Key: Hashable {
        let book, source, revision: UUID
        let tokenizerVersion = 1
    }
    private struct Entry {
        var passages: [Passage]
        var bytes: Int
        var used: Int
    }
    private var entries = [Key:Entry]()
    private var usedBytes = 0
    private var tick = 0
    private let limit: Int
    private var pressure: DispatchSourceMemoryPressure?
    private(set) var builds = 0

    init(limit: Int = 64 * 1024 * 1024) { self.limit = limit }

    func clear() {
        entries.removeAll()
        usedBytes = 0
    }

    func search(_ book: Notebook, query: String, budget: Int, overview: Bool, semantic: Bool = false) throws -> [Evidence] {
        let interval = Performance.begin("Rank sources")
        defer { Performance.end("Rank sources",interval) }
        if pressure == nil {
            let monitor = DispatchSource.makeMemoryPressureSource(eventMask:[.warning,.critical])
            monitor.setEventHandler { [weak self] in Task { await self?.clear() } }
            monitor.resume()
            pressure = monitor
        }
        var passages = [Passage]()
        var workingBytes = 0
        let selected = book.selected
        for (offset,source) in selected.enumerated() {
            try Task.checkCancellation()
            tick += 1
            let key = Key(book:book.id,source:source.id,revision:source.revision)
            if entries[key] == nil {
                var entry = Entry(passages:Retrieval.split(source),bytes:256,used:tick)
                for i in entry.passages.indices {
                    let chunk = entry.passages[i]
                    try Task.checkCancellation()
                    let features = PassageFeatures(chunk.text)
                    entry.bytes += 320 + 2 * chunk.text.utf8.count + features.frequency.count * 96
                    if entry.bytes + workingBytes > limit { break }
                    entry.passages[i].features = features
                }
                try Task.checkCancellation()
                if workingBytes + entry.bytes > limit {
                    // Retain already split passages, even when the index cannot
                    // cache this selection. Score computes missing features.
                    passages.append(contentsOf:entry.passages)
                    for remaining in selected.dropFirst(offset + 1) {
                        try Task.checkCancellation()
                        passages.append(contentsOf:Retrieval.split(remaining))
                    }
                    try Task.checkCancellation()
                    return Retrieval.score(passages,query:query,budget:budget,overview:overview,semantic:semantic)
                }
                while usedBytes + entry.bytes > limit, let victim = entries.min(by:{ $0.value.used < $1.value.used }) {
                    usedBytes -= victim.value.bytes
                    entries.removeValue(forKey:victim.key)
                }
                entries[key] = entry
                usedBytes += entry.bytes
                builds += 1
            }
            entries[key]?.used = tick
            guard let entry = entries[key] else { break }
            workingBytes += entry.bytes
            if workingBytes > limit { break }
            for var passage in entry.passages {
                passage.title = source.title
                passages.append(passage)
            }
        }
        try Task.checkCancellation()
        // Oversize notebooks use the reference path, never a partial selection.
        if workingBytes > limit || book.selected.contains(where: {
            entries[Key(book:book.id,source:$0.id,revision:$0.revision)] == nil
        }) {
            return Retrieval.score(book.selected.flatMap(Retrieval.split),query:query,budget:budget,overview:overview,semantic:semantic)
        }
        return Retrieval.score(passages,query:query,budget:budget,overview:overview,semantic:semantic)
    }
}
