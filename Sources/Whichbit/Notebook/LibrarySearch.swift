import Foundation

struct LibraryHit: Identifiable, Sendable {
    enum Target: Hashable, Sendable {
        case notebook, chat(UUID,UUID?), source(UUID,String), output(UUID)
    }
    struct ID: Hashable { let book: UUID; let target: Target }
    let id: ID
    let title: String
    let icon: String
    let kind: String

    /// Build display titles away from the keyboard and focus transaction.
    @concurrent static func titleResults(_ query: String, active: Notebook, others: [NotebookSummary]) async throws -> [Self] {
        try Task.checkCancellation()
        let results = titles(query,in:[NotebookSummary(active)] + others)
        try Task.checkCancellation()
        return results
    }

    static func titles(_ query: String, in catalog: [NotebookSummary]) -> [Self] {
        let value = query.trimmed
        var hits = [Self]()
        for book in catalog {
            if Task.isCancelled { break }
            func append(_ target: Target, _ title: String, _ icon: String, _ label: String? = nil) {
                if value.isEmpty || title.localizedCaseInsensitiveContains(value) {
                    hits.append(Self(id:ID(book:book.id,target:target),title:title.limited(120),icon:icon,kind:label ?? book.title.limited(21)))
                }
            }
            append(.notebook,book.title,"folder","Notebook")
            for chat in book.chats where !chat.blank {
                append(.chat(chat.id,value.isEmpty ? nil : chat.firstTurn),chat.title,"bubble.left")
            }
            if !value.isEmpty {
                for source in book.sources { append(.source(source.id,""),source.title,source.icon) }
                for output in book.outputs { append(.output(output.id),output.title,output.icon) }
            }
        }
        return hits
    }

    static func search(_ query: String, in books: [Notebook]) -> [Self] {
        let value = query.trimmed
        func matches(_ text: String) -> Bool { text.localizedCaseInsensitiveContains(value) }
        var titles = [Self]()
        var details = [Self]()
        for book in books {
            if Task.isCancelled { return [] }
            func hit(_ target: Target, _ title: String, _ icon: String, _ label: String? = nil) -> Self {
                Self(id:ID(book:book.id,target:target),title:title.limited(120),icon:icon,kind:label ?? book.title.limited(21))
            }
            if value.isEmpty || matches(book.title) { titles.append(hit(.notebook,book.title,"folder","Notebook")) }
            for chat in book.chats where !chat.isBlank {
                if value.isEmpty || matches(chat.title) || (chat.draft.map(matches) ?? false) {
                    let turn = !value.isEmpty && chat.name == nil && matches(chat.title) ? chat.turns.first?.id : nil
                    titles.append(hit(.chat(chat.id,turn),chat.title,"bubble.left"))
                }
                if !value.isEmpty {
                    for turn in chat.turns where matches(turn.question) || matches(turn.answer) {
                        if Task.isCancelled { return [] }
                        if chat.name == nil && turn.id == chat.turns.first?.id && matches(chat.title) { continue }
                        details.append(hit(.chat(chat.id,turn.id),turn.question,"bubble.left"))
                    }
                }
                if Task.isCancelled { return [] }
            }
            if value.isEmpty { continue }
            for source in book.sources {
                if Task.isCancelled { return [] }
                if matches(source.title) { titles.append(hit(.source(source.id,""),source.title,source.symbol)) }
                else if source.pages.contains(where:{ !Task.isCancelled && matches($0.text) }) {
                    details.append(hit(.source(source.id,value),source.title,source.symbol))
                }
            }
            for output in book.outputs {
                if Task.isCancelled { return [] }
                let result = hit(.output(output.id),output.title,output.format.symbol)
                if matches(output.title) { titles.append(result) }
                else if matches(output.content) { details.append(result) }
            }
        }
        return titles + details
    }
}

enum SourceSearch {
    @concurrent static func find(_ query: String,in sources: [Source]) async throws -> [UUID:String] {
        var matches = [UUID:String]()
        guard !query.isEmpty else { return matches }
        for source in sources {
            try Task.checkCancellation()
            if source.title.localizedCaseInsensitiveContains(query) || source.kind.localizedCaseInsensitiveContains(query) { continue }
            for page in source.pages {
                try Task.checkCancellation()
                if let hit = page.text.range(of:query,options:.caseInsensitive,locale:.current) {
                    let start = page.text.index(hit.lowerBound,offsetBy:-14,limitedBy:page.text.startIndex) ?? page.text.startIndex
                    matches[source.id] = String(page.text[start...].prefix(90)).replacingOccurrences(of:"\n",with:" ")
                    break
                }
            }
        }
        return matches
    }
}

struct ReaderLine: Sendable {
    let text: String
    let heading: Bool

    @concurrent static func prepare(_ source: Source,query: String) async throws -> [ReaderLine] {
        var lines = [ReaderLine]()
        for page in source.pages {
            try Task.checkCancellation()
            var header = source.pages.count > 1 || page.label != source.kind
            for paragraph in page.text.components(separatedBy:"\n\n") {
                try Task.checkCancellation()
                guard query.isEmpty || paragraph.range(of:query,options:[.caseInsensitive,.diacriticInsensitive]) != nil else { continue }
                if header { lines.append(Self(text:page.label,heading:true)); header = false }
                lines.append(Self(text:paragraph,heading:false))
            }
        }
        return lines
    }
}
