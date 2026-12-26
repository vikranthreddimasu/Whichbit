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
    var pages: [Page]
    var selected = true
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
    var cited: [Int] { References.numbers(answer, count: evidence.count) }
}

enum References {
    static func numbers(_ text: String, count: Int) -> [Int] {
        Set(text.matches(of: /\[(\d+)\]/).compactMap { Int($0.1) }.filter { $0 > 0 && $0 <= count }).sorted()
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

extension Notebook {
    static var sample: Notebook {
        let entries = [
            ("Life in the canopy", "Field notes", "On our first morning at Elk Ridge, the canopy team marked three layers in the redwood grove. At the top, exposed crowns catch the wind and collect fog. Below them, old branches hold pockets of soil, moss and leatherleaf ferns. Near the forest floor, a carpet of redwood sorrel opens wherever light slips through.\n\nThe oldest trees have broken tops and deep forks that collect fallen needles. The team found more fern patches on these complex crowns than on the straight young trunks in the eastern plot."),
            ("The fog belt", "Research", "At Elk Ridge we placed rain gauges in a clearing and under the redwoods. During a rainless July week we measured 12 millimeters of water under the canopy and none in the clearing. Fog condensed on needles and fell as droplets, a process known as fog drip. A single week cannot tell us how much water the forest receives in a year.\n\nThe understory stayed damp until noon on foggy days. On two clear mornings the top layer of litter was dry by nine."),
            ("Roots and regeneration", "Field notes", "A fallen coast redwood along the creek opened a gap in the canopy. Light reached a ring of shoots around the old stump. Coast redwoods can sprout from dormant buds at the base of a trunk. These shoots share the parent tree's genetic material.\n\nSeedlings appeared on exposed soil by the trail. To distinguish seedlings from sprouts we mapped their distance from the stump and looked for physical connections. We left uncertain cases unclassified."),
            ("Forest floor survey", "Survey", "The team sampled six one-meter squares at Elk Ridge. Four were shaded by old crowns and two were in a recent gap. All four shaded plots contained sorrel, sword ferns and damp litter. The gap plots had more grasses and young redwood shoots.\n\nThe plots were selected for access rather than at random. Shade and soil moisture varied together, so the observations cannot isolate the effect of light."),
            ("Restoration plan", "Memo", "The Elk Ridge crew will leave fallen wood in place to retain moisture and provide habitat. In autumn the crew will close informal paths near the creek and install two fixed photo stations. In spring volunteers will count surviving sprouts and repeat the forest floor survey.\n\nA second set of rain gauges is planned on the exposed ridge to test whether fog drip differs between the ridge and the sheltered grove.")
        ]
        let sources = entries.map { Source(title: $0.0, kind: $0.1, pages: [Page(label: "Field journal", text: $0.2)]) }
        let evidence = sources.map { Evidence(source: $0.id, title: $0.title, location: "Field journal", text: $0.text) }
        let cards = [
            Item(heading: "What is fog drip?", detail: "Fog condenses on needles and falls as droplets.", citation: 2),
            Item(heading: "Where did ferns grow high in the canopy?", detail: "In soil collected in the forks of old branches.", citation: 1),
            Item(heading: "What did the gap plots contain more of?", detail: "Grasses and young redwood shoots.", citation: 4),
            Item(heading: "Why keep fallen wood in place?", detail: "To retain moisture and provide habitat.", citation: 5)
        ]
        return Notebook(title: "Redwood Forests", sources: sources, outputs: [
            Output(title: "Canopy to forest floor", format: .cards, model: "Example", items: cards, evidence: evidence),
            Output(title: "The Elk Ridge survey", format: .brief, model: "Example", items: [
                Item(heading: "Water from the air", detail: "In a rainless July week, the gauge under the trees collected 12 mm of water. The clearing gauge stayed dry.", citation: 2),
                Item(heading: "A question of shade", detail: "The six plots suggest differences in vegetation, but light and moisture varied together.", citation: 4),
                Item(heading: "Next season", detail: "New ridge gauges will help the crew compare fog drip at different elevations.", citation: 5)
            ], evidence: evidence)
        ], example: true)
    }
}
