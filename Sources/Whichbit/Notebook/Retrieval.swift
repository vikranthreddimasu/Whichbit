import Foundation
import NaturalLanguage

enum Retrieval {
    static func passages(_ source: Source) -> [Evidence] {
        var result = [Evidence]()
        for page in source.pages {
            var rest = page.text[...]
            var index = 1
            while !rest.isEmpty {
                let head = rest.prefix(1350)
                var end = head.endIndex
                if end < rest.endIndex, let boundary = head.suffix(430).lastIndex(where: { $0 == "\n" || $0 == "." || $0 == " " }) {
                    end = rest.index(after: boundary)
                }
                let text = String(rest[..<end]).trimmed
                if !text.isEmpty {
                    result.append(Evidence(source: source.id, title: source.title, location: page.label + " · §\(index)", text: text))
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
        guard !passages.isEmpty else { return [] }
        let words = Set(query.terms)
        var df: [String: Int] = [:]
        var counts = [[String: Int]]()
        var lengths = [Double]()
        for passage in passages {
            let tokens = passage.text.terms
            lengths.append(Double(tokens.count))
            var hits = [String: Int]()
            for term in tokens where words.contains(term) { hits[term, default: 0] += 1 }
            for term in passage.title.terms where words.contains(term) { hits[term, default: 0] += 2 }
            for key in hits.keys { df[key, default: 0] += 1 }
            counts.append(hits)
        }
        let n = Double(passages.count)
        let avg = max(1, lengths.reduce(0,+) / n)
        var scores = counts.indices.map { i in
            var score = 0.0
            for (term, tf) in counts[i] {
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
            var ref = passages[i]
            ref.text = ref.text.limited(remaining)
            result.append(ref)
            remaining -= ref.text.count + 90
            seen[ref.source, default: 0] += 1
        }
        return result
    }

    @concurrent static func retrieve(_ book: Notebook, query: String, overview: Bool, context: Int) async throws -> [Evidence] {
        let all = book.selected.flatMap { passages($0) }
        try Task.checkCancellation()
        let dense = all.prefix(3).contains { $0.text.utf8.count > 2 * $0.text.count }
        let budget = (context - 2700) * (dense ? 1 : 2)
        let results = rank(all, query: query, budget: budget, overview: overview, semantic: true)
        try Task.checkCancellation()
        guard !results.isEmpty else { throw Problem("Select at least one source with readable text.") }
        return results
    }
}
