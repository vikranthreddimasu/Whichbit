import Foundation

struct LocalModel: Decodable, Identifiable, Sendable {
    var name: String
    var size: Int64
    var digest: String?
    var remote_model: String?
    var remote_host: String?
    var id: String { name }
    var local: Bool {
        size > 0 && remote_model == nil && remote_host == nil && Ollama.valid(name) && !name.lowercased().contains("embed")
    }
}

private final class LocalOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// Each published snapshot owns a stable paragraph prefix. Revisit only
/// the unfinished tail, including a separator split across two updates.
struct StreamedAnswer: Sendable {
    private(set) var text = ""
    private(set) var paragraphs = [""]

    mutating func append(_ fragment: String) {
        guard !fragment.isEmpty else { return }
        text += fragment
        if fragment.utf8.contains(10) {
            let tail = paragraphs.removeLast() + fragment
            paragraphs.append(contentsOf:tail.components(separatedBy:"\n\n"))
        } else {
            paragraphs[paragraphs.count-1] += fragment
        }
    }
}

struct Ollama: Sendable {
    var port = 11434
    private static let session = URLSession(configuration: .ephemeral, delegate: LocalOnly(), delegateQueue: nil)
    static func valid(_ tag: String) -> Bool {
        tag.wholeMatch(of: /[A-Za-z0-9_-]+(?:\/[A-Za-z0-9_-]+)?(?:\.[A-Za-z0-9_-]+)*(?::[A-Za-z0-9_.-]+)?/) != nil && !tag.lowercased().contains("cloud")
    }
    private func request(_ endpoint: String, _ body: [String: Any]? = nil) throws -> URLRequest {
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/api/" + endpoint)!)
        req.timeoutInterval = body == nil ? 2 : 240
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return req
    }
    func models() async throws -> [LocalModel] {
        struct List: Decodable { var models: [LocalModel] }
        let (data, response) = try await Self.session.data(for: request("tags"))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("Could not list Ollama models.") }
        return try JSONDecoder().decode(List.self, from: data).models.filter(\.local)
    }

    private struct Packet: Decodable {
        struct Message: Decodable { var content: String? }
        var error: String?
        var status: String?
        var completed: Int64?
        var total: Int64?
        var message: Message?
        var done: Bool?
        var done_reason: String?
        var prompt_eval_count: Int?
    }
    private func read(_ request: URLRequest, handle: (Packet) async throws -> Void) async throws {
        let (bytes, response) = try await Self.session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let decoder = JSONDecoder()
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard let packet = try? decoder.decode(Packet.self, from: Data(line.utf8)) else {
                throw Problem("Ollama returned an unexpected reply (HTTP \(status)).")
            }
            if let error = packet.error { throw Problem(error) }
            guard status == 200 else { throw Problem("Ollama request failed (HTTP \(status)).") }
            try await handle(packet)
        }
    }
    func pull(_ tag: String, update: @Sendable (String,Double?) async -> Void) async throws {
        guard Self.valid(tag) else { throw Problem("Enter a local Ollama model tag such as gemma4:12b.") }
        var success = false
        try await read(request("pull", ["model": tag, "stream": true])) { packet in
            if packet.status == "success" { success = true }
            if let total = packet.total, total > 0, let done = packet.completed {
                let received = ByteCountFormatter.string(fromByteCount:done,countStyle:.file)
                let size = ByteCountFormatter.string(fromByteCount:total,countStyle:.file)
                await update("Current file · " + received + " of " + size, min(1,max(0,Double(done) / Double(total))))
            } else {
                let stage = switch packet.status {
                case "verifying sha256 digest": "Verifying files…"
                case "writing manifest", "removing any unused layers", "success": "Finishing installation…"
                default: "Preparing files…"
                }
                await update(stage, nil)
            }
        }
        guard success else { throw Problem("Download interrupted. Retry to resume.") }
    }

    func remove(_ tag: String) async throws {
        guard Self.valid(tag) else { throw Problem("Invalid model name.") }
        var req = try request("delete", ["model":tag])
        req.httpMethod = "DELETE"
        let (_, response) = try await Self.session.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Problem("Couldn’t remove the model. Refresh the list and try again.")
        }
    }

    static func schema(_ format: Format, count: Int, limit: Int) -> [String:Any] {
        var fields: [String:Any] = [
            "heading": ["type":"string"], "detail": ["type":"string"],
            "citation": ["type":"integer", "enum": Array(1...max(count,1))]
        ]
        if format == .quiz {
            fields["distractors"] = ["type":"array", "items":["type":"string"], "minItems":3, "maxItems":3] as [String:Any]
        }
        let item: [String:Any] = ["type":"object","properties":fields,"required":fields.keys.sorted(),"additionalProperties":false]
        let rows: [String:Any] = ["type":"array","items":item,"minItems":format == .quiz ? limit : min(3,limit),"maxItems":limit]
        let properties: [String:Any] = ["title":["type":"string"], "items":rows]
        return ["type":"object","properties":properties,"required":["title","items"],"additionalProperties":false]
    }

    struct Draft: Decodable {
        var title: String
        var items: [Item]
        static func parse(_ text: String, format: Format, count: Int, limit: Int = 10, evidence: [Evidence]? = nil) throws -> Draft {
            guard var draft = try? JSONDecoder().decode(Self.self, from: Data(text.utf8)) else {
                throw Problem("The model returned incomplete sections. Try fewer items or a larger model.")
            }
            var seen = Set<String>()
            let valid: [Item] = draft.items.compactMap { row in
                guard row.citation > 0 && row.citation <= count && !row.heading.trimmed.isEmpty && !row.detail.trimmed.isEmpty else { return nil }
                var item = row
                if format == .table && (row.heading.contains("\n") || row.detail.contains("\n") || row.heading.trimmed == row.detail.trimmed) { return nil }
                if format == .timeline, let evidence {
                    guard evidence.indices.contains(row.citation-1) else { return nil }
                    let passage = evidence[row.citation-1].text
                    let years = row.heading.matches(of:/\b\d{4}\b/)
                    guard years.allSatisfy({ passage.contains($0.output) }) else { return nil }
                }
                if format == .quiz {
                    func normalized(_ label: String) -> String {
                        " " + label.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator:" ") + " "
                    }
                    var choices = [normalized(row.detail)]
                    let alternatives = (row.distractors ?? []).filter { answer in
                        let label = normalized(answer)
                        guard !label.trimmed.isEmpty, !choices.contains(where: { $0.contains(label) || label.contains($0) }) else { return false }
                        choices.append(label)
                        return true
                    }
                    guard alternatives.count >= 2 else { return nil }
                    item.distractors = Array(alternatives.prefix(3))
                }
                guard seen.insert(item.heading.trimmed.lowercased()).inserted else { return nil }
                return item
            }
            draft.items = Array(valid.prefix(limit))
            guard !draft.items.isEmpty else { throw Problem("No usable items with valid citations. Try changing the focus or model.") }
            if draft.title.trimmed.isEmpty { draft.title = format.rawValue }
            return draft
        }
    }

    func generate(model: String, format: Format?, focus: String, evidence: [Evidence], history: [Turn], context: Int, limit: Int, style: ChatStyle = ChatStyle(), update: @Sendable (String) async -> Void) async throws -> String {
        let plan = try ContextPlan(format:format,focus:focus,evidence:evidence,history:history,context:context,limit:limit,style:style)
        return try await generate(model:model,format:format,plan:plan,context:context) { await update($0.text) }
    }

    @concurrent func generate(model: String, format: Format?, plan: ContextPlan, context: Int, usage: @Sendable (Int) async -> Void = { _ in }, update: @Sendable (StreamedAnswer) async -> Void) async throws -> String {
        guard Self.valid(model) else { throw Problem("Choose a local model.") }
        let options: [String:Any] = ["temperature":0.18,"num_ctx":context,"num_predict": ContextPlan.output(context)]
        var body: [String:Any] = ["model":model,"messages":plan.messages,"options":options,"stream":true]
        if model.lowercased().hasPrefix("gpt-oss:") { body["think"] = "low" }
        if model.lowercased().hasPrefix("gemma4:") { body["think"] = false }
        if model.lowercased().contains("qwen3") { body["think"] = format == nil && !model.contains("instruct") }
        if let format { body["format"] = Self.schema(format, count: plan.evidence.count, limit: plan.candidates) }
        var reply = StreamedAnswer()
        var buffer = ""
        var finished = false
        var last = Date.distantPast
        try await read(request("chat", body)) { packet in
            buffer += packet.message?.content ?? ""
            if packet.done == true {
                if let tokens = packet.prompt_eval_count { await usage(tokens) }
                finished = true
                if packet.done_reason == "length" {
                    guard !(reply.text + buffer).trimmed.isEmpty else { throw Problem("The model reached its token limit before answering. Try a shorter request, a larger context, or a non-reasoning model.") }
                    if format != nil { throw Problem("The model ran out of room. Choose fewer sections or increase the context size.") }
                    buffer += "\n\n[Response reached the token limit. Ask for a shorter answer.]"
                }
            }
            if !buffer.isEmpty && (packet.done == true || Date().timeIntervalSince(last) > 0.08) {
                reply.append(buffer)
                buffer = ""
                await update(reply)
                last = Date()
            }
        }
        guard finished, !reply.text.trimmed.isEmpty, !reply.text.contains("</think>") else { throw Problem("Ollama stopped before finishing. Retry with a smaller model or a shorter request.") }
        return reply.text.trimmed
    }
}
