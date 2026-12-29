import Foundation

struct Problem: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    func limited(_ count: Int) -> String { String(prefix(count)) }
    var terms: [String] {
        lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !Self.common.contains($0) }
    }
    private static let common = Set("a an of in to the and or is do does it on at for from how what which with that this are was by can about who why did be have as i my me these sources tell explain".components(separatedBy: " "))
}

struct Page: Codable, Hashable {
    var label: String
    var text: String
}
struct Source: Identifiable, Codable {
    var id = UUID()
    var title: String
    var kind = "Text"
    var origin: String?
    // Pages are immutable. A fresh decode or replacement starts a new cache generation.
    let pages: [Page]
    let revision = UUID()
    enum CodingKeys: String, CodingKey { case id, title, kind, origin, pages, selected, derivedFrom }
    var selected = true
    var derivedFrom: UUID?
    var text: String { pages.map(\.text).joined(separator: "\n\n") }
    var words: Int { pages.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count } }
}

struct Evidence: Codable, Hashable {
    var source: UUID
    var title: String
    var location: String
    var text: String
}
struct Turn: Identifiable, Codable {
    var id = UUID()
    var question: String
    var answer: String
    var model: String
    var evidence: [Evidence]
    var selectedCount: Int?
    var citationSummary: (numbers: [Int], coverage: String?) {
        let numbers = cited
        guard let selectedCount else { return (numbers,nil) }
        let count = Set(numbers.map { evidence[$0-1].source }).count
        return (numbers,evidence.coverage(of:selectedCount) + " · \(count) cited")
    }
    var cited: [Int] { References.numbers(answer, count: evidence.count) }
}

enum References {
    // The model can return either [2] [5] or [2, 5]. Keep ordinary Markdown
    // links intact and never silently discard an out-of-range number.
    private static let citation = try! NSRegularExpression(pattern:#"\[([0-9]+(?:[ \t]*,[ \t]*[0-9]+)*)\](?!\()"#)

    static func groups(in text: String) -> [(Range<String.Index>, [Int])] {
        guard text.contains("[") else { return [] }
        return citation.matches(in:text,range:NSRange(text.startIndex...,in:text)).compactMap { match in
            guard let range = Range(match.range,in:text), let inner = Range(match.range(at:1),in:text) else { return nil }
            let parts = text[inner].split(separator:",")
            let numbers = parts.compactMap { Int($0.trimmingCharacters(in:.whitespaces)) }
            return numbers.count == parts.count ? (range,numbers) : nil
        }
    }

    static func numbers(_ text: String, count: Int) -> [Int] {
        guard count > 0 else { return [] }
        return Set(groups(in:text).flatMap { $0.1 }.filter { (1...count).contains($0) }).sorted()
    }
    static func markdown(_ body: String, _ refs: [Evidence]) -> String {
        guard !refs.isEmpty else { return body }
        return body + "\n\n## Retrieved passages\n\n" + refs.enumerated().map {
            "[\($0.offset+1)] \($0.element.title), \($0.element.location)\n\n> " + $0.element.text.replacingOccurrences(of: "\n", with: "\n> ")
        }.joined(separator: "\n\n")
    }
}

enum Format: String, Codable, CaseIterable, Identifiable {
    case audio = "Audio overview", map = "Mind map", brief = "Briefing", cards = "Flashcards", quiz = "Quiz", slides = "Slide deck", guide = "Study guide", table = "Data table", faq = "FAQ", timeline = "Timeline", custom = "Custom report", note = "Note"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .audio: "waveform"
        case .map: "point.3.connected.trianglepath.dotted"
        case .brief: "doc.text"
        case .cards: "rectangle.on.rectangle.angled"
        case .quiz: "checkmark.circle"
        case .slides: "rectangle.on.rectangle"
        case .guide: "book"
        case .table: "tablecells"
        case .faq: "bubble.left.and.bubble.right"
        case .timeline: "calendar"
        case .custom: "doc.badge.gearshape"
        case .note: "square.and.pencil"
        }
    }
    var instruction: String {
        switch self {
        case .audio: "Write an engaging spoken overview in short sections. Alternate two presenters, the first asks a natural question and the second answers. No speaker names or stage directions."
        case .map: "Map the central topic into distinct branches. Each heading is a related concept, each detail explains its connection."
        case .brief: "Write an executive briefing with key findings, implications and limitations."
        case .cards: "Make flashcards with a single recall question as heading and a short direct answer as detail."
        case .quiz: "Create multiple choice questions. Heading is the question. Detail is ONLY the correct short answer. Provide three plausible but clearly false alternatives in distractors. Never restate or extend the correct answer. Use mutually exclusive choices."
        case .slides: "Write a presentation. Use short slide titles with concise details of 25 words or fewer."
        case .guide: "Write a study guide with key concepts, definitions, worked examples and review prompts."
        case .table: "Make a table. One item per row, heading is an entity and detail is a concise value or comparison."
        case .faq: "Write frequently asked questions as headings and clear answers as details."
        case .timeline: "Order key events from earliest to latest. Use date or phase for each heading, event for detail. Never invent dates."
        case .custom: "Write a report with titled sections following the user's direction."
        case .note: ""
        }
    }
}
struct Item: Codable, Hashable {
    var heading: String
    var detail: String
    var citation: Int
    var distractors: [String]?
}
struct Output: Identifiable, Codable {
    var id = UUID()
    var title: String
    var format: Format
    var date = Date()
    var prompt = ""
    var model = ""
    var body = ""
    var items: [Item] = []
    var evidence: [Evidence] = []
    var selectedCount: Int?
    var content: String {
        if items.isEmpty { return body }
        return items.map { item in
            let options = item.distractors.map { "\n" + ($0 + [item.detail]).sorted().map { "- " + $0 }.joined(separator: "\n") + "\n" } ?? ""
            return "## \(item.heading)\n\(options)\n\(item.detail) [\(item.citation)]"
        }.joined(separator: "\n\n")
    }
    var markdown: String { References.markdown("# \(title)\n\n" + content, evidence) }
    var csv: String {
        func cell(_ s: String) -> String {
            let safe = s.trimmed.first.map { "=+-@".contains($0) } == true ? "'" + s : s
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return "Topic,Detail,Source,Location\r\n" + items.map {
            let e = evidence[$0.citation - 1]
            return [$0.heading, $0.detail, e.title, e.location].map(cell).joined(separator: ",")
        }.joined(separator: "\r\n")
    }
}

struct ConversationLog:Codable, Identifiable {
    var id = UUID()
    var turns: [Turn]
    var name: String?
    var pinned: Bool?
    var date: Date?
    var draft: String?
    var title: String { name ?? turns.first?.question ?? draft?.trimmed.limited(80) ?? "New chat" }
    var isBlank: Bool { turns.isEmpty && name == nil && draft == nil && pinned != true }
}

struct Notebook: Codable, Identifiable {
    var version = 1
    var id = UUID()
    var title: String
    var modified = Date()
    var sources: [Source] = []
    var turns: [Turn] = []
    var history: [ConversationLog]?
    // Keep the original active turns and history keys readable by earlier releases.
    var activeChatID: UUID?
    var chatName: String?
    var chatPinned: Bool?
    var chatDate: Date?
    var chatDraft: String?
    var pinned: Bool?
    var chatID: UUID { activeChatID ?? id }
    var currentChat: ConversationLog {
        ConversationLog(id:chatID,turns:turns,name:chatName,pinned:chatPinned,date:chatDate,draft:chatDraft)
    }
    var chats: [ConversationLog] {
        ([currentChat] + (history ?? [])).sorted {
            if ($0.pinned == true) != ($1.pinned == true) { return $0.pinned == true }
            return ($0.date ?? .distantPast) > ($1.date ?? .distantPast)
        }
    }
    var outputs: [Output] = []
    var example = false
    var selected: [Source] { sources.filter(\.selected) }
    var markdown: String {
        let conversations = chats.filter { !$0.turns.isEmpty }.map { chat in
            (["## " + chat.title] + chat.turns.map {
                References.markdown("### " + $0.question + "\n\n" + $0.answer, $0.evidence)
            }).joined(separator:"\n\n")
        }
        return (["# " + title] + sources.map { "## " + $0.title + "\n\n" + $0.text } + conversations + outputs.map(\.markdown)).joined(separator: "\n\n---\n\n")
    }
    static func decode(_ data: Data) throws -> Notebook {
        let book = try JSONDecoder().decode(Notebook.self, from: data)
        func unique<T: Identifiable>(_ list: [T]) -> Bool { Set(list.map(\.id)).count == list.count }
        guard book.version == 1, !book.title.trimmed.isEmpty, unique(book.sources), unique(book.outputs), unique(book.turns), unique(book.history ?? []),
              !(book.history ?? []).contains(where:{ $0.id == book.chatID }),
              (book.history ?? []).allSatisfy({ unique($0.turns) }),
              book.outputs.allSatisfy({ output in
                  (output.format == .note || !output.items.isEmpty) &&
                  output.items.allSatisfy { $0.citation > 0 && $0.citation <= output.evidence.count }
              }) else { throw Problem("Invalid or incompatible notebook. The original file is unchanged.") }
        return book
    }
}

extension Array where Element == Evidence {
    func coverage(of count: Int) -> String {
        let distinct = Set(map(\.source)).count
        return "Passages from \(distinct) of \(count) selected " + (count == 1 ? "source" : "sources")
    }
}
