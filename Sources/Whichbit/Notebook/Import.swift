import AppKit
import PDFKit
import Vision
import Synchronization

struct PageUpdate: Sendable {
    let number: Int
    let excerpt: String
    let limited: Bool
}

enum Importer {
    static let extensions = ["txt","md","markdown","csv","tsv","json","rtf","docx","pdf","html","htm","jpg","jpeg","png","heic","tiff","vtt","srt"]
    static let byteLimit = 64 * 1024 * 1024

    static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{0}", with: "").replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression).trimmed
    }
    static func make(_ title: String, _ kind: String, _ pages: [Page], origin: String? = nil) throws -> Source {
        let valid = pages.filter { !$0.text.trimmed.isEmpty }
        guard !valid.isEmpty else { throw Problem("No readable text found. Try a clearer scan or paste the transcript.") }
        guard valid.reduce(0, { $0 + $1.text.utf8.count }) <= 4_000_000 else { throw Problem("Over 4 MB of extracted text. Split the document into smaller files.") }
        return Source(title: title.trimmed.limited(160), kind: kind, origin: origin, pages: valid)
    }
    private static let vision = Mutex(())
    static func ocr(_ image: CGImage) throws -> String {
        try vision.withLock { _ in
            try Task.checkCancellation()
            return try recognize(image)
        }
    }
    private static func recognize(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
    }
    static func needsScan(_ page: PDFPage, text: String) -> Bool {
        if text.count < 15 { return true }
        guard text.count < 240 else { return false }
        let bounds = page.bounds(for:.cropBox)
        let body = bounds.insetBy(dx:0,dy:bounds.height * 0.14)
        return page.selection(for:body)?.string?.trimmed.isEmpty != false
    }

    static func pdf(_ data: Data, pageUpdate: @Sendable (PageUpdate) -> Void = { _ in }, progress: @Sendable (String) -> Void = { _ in }) throws -> [Page] {
        guard let doc = PDFDocument(data: data), !doc.isLocked else { throw Problem("This PDF is protected or unreadable. Import an unlocked copy.") }
        var pages = [Page]()
        var extracted = 0
        for i in 0..<doc.pageCount {
            try Task.checkCancellation()
            progress("Reading page \(i+1) of \(doc.pageCount)")
            guard let page = doc.page(at: i) else {
                pageUpdate(PageUpdate(number:i+1,excerpt:"",limited:true))
                continue
            }
            let text = try autoreleasepool {
                var text = page.string?.trimmed ?? ""
                var limited = false
                if needsScan(page,text:text), let image = page.thumbnail(of: NSSize(width: 1800, height: 2200), for: .cropBox).cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    progress("Scanning page \(i+1) of \(doc.pageCount)")
                    let interval = Performance.begin("OCR")
                    defer { Performance.end("OCR",interval) }
                    let result: String
                    do { result = try ocr(image) }
                    catch is CancellationError { throw CancellationError() }
                    catch {
                        limited = true
                        result = ""
                    }
                    if result.count > text.count { text = result }
                }
                let cleaned = clean(text)
                pageUpdate(PageUpdate(number:i+1,excerpt:cleaned.limited(450),limited:limited || cleaned.count < 15))
                return cleaned
            }
            try Task.checkCancellation()
            extracted += text.utf8.count
            guard extracted <= 4_000_000 else { throw Problem("Over 4 MB of extracted text. Split the document into smaller files.") }
            pages.append(Page(label: "Page \(i+1)", text: text))
        }
        return pages
    }
    static func html(_ data: Data) throws -> (String?,String) {
        let doc = try XMLDocument(data: data, options: [.documentTidyHTML,.nodeLoadExternalEntitiesNever])
        let title = try doc.nodes(forXPath: "//title").first?.stringValue
        for el in try doc.nodes(forXPath:"//script|//style|//nav|//footer|//noscript|//svg|//form") { el.detach() }
        let root = try doc.nodes(forXPath:"//article").first ?? doc.nodes(forXPath:"//main").first ?? doc.nodes(forXPath:"//body").first
        let parts = try root?.nodes(forXPath:".//p|.//h1|.//h2|.//h3|.//li|.//tr|.//pre|.//blockquote").compactMap(\.stringValue) ?? []
        let text = parts.isEmpty ? (root?.stringValue ?? "") : parts.joined(separator:"\n\n")
        return (title, clean(text))
    }

    static func docx(_ url: URL) throws -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath:"/usr/bin/unzip")
        proc.arguments = ["-p",url.path,"word/document.xml"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        try proc.run()
        var data = Data()
        while let chunk = try pipe.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
            data.append(chunk)
            if data.count > byteLimit || Task.isCancelled { proc.terminate(); throw Problem("Stopped reading the Word document.") }
        }
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else { throw Problem("Could not open this Word document.") }
        let xml = try XMLDocument(data: data, options: .nodeLoadExternalEntitiesNever)
        return try xml.nodes(forXPath: "//*[local-name()='p']").compactMap(\.stringValue).joined(separator:"\n")
    }

    static func batch(_ urls: [URL]) async -> [Result<Source,Problem>] {
        await withTaskGroup(of:(Int,Result<Source,Problem>).self) { group in
            for (i,url) in urls.enumerated() {
                group.addTask {
                    do { try Task.checkCancellation(); return (i,.success(try await file(url))) }
                    catch { return (i,.failure(Problem(error.localizedDescription))) }
                }
            }
            var results = [(Int,Result<Source,Problem>)]()
            for await pair in group { results.append(pair) }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    @concurrent static func file(_ url: URL) async throws -> Source {
        try await extract(url,data:bytes(url))
    }

    @concurrent static func bytes(_ url: URL) async throws -> Data {
        let interval = Performance.begin("Read bytes")
        defer { Performance.end("Read bytes",interval) }
        let suffix = url.pathExtension.lowercased()
        guard extensions.contains(suffix) else { throw Problem("This file type is unsupported. Export it as PDF or text.") }
        guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) <= byteLimit else { throw Problem("File exceeds 64 MB.") }
        let data = try Data(contentsOf:url,options:.mappedIfSafe)
        guard data.count <= byteLimit else { throw Problem("File exceeds 64 MB.") }
        return data
    }

    @concurrent static func extract(_ url: URL,data: Data,pageUpdate: @escaping @Sendable (PageUpdate) -> Void = { _ in },progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> Source {
        try Task.checkCancellation()
        let interval = Performance.begin("Extract")
        defer { Performance.end("Extract",interval) }
        let suffix = url.pathExtension.lowercased()
        let title = url.deletingPathExtension().lastPathComponent
        if suffix == "pdf" { return try make(title, "PDF", pdf(data,pageUpdate:pageUpdate,progress:progress)) }
        var text: String
        var kind = suffix.uppercased()
        switch suffix {
        case "jpg","jpeg","png","tiff","heic":
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:3400] as CFDictionary) else { throw Problem("Image could not be decoded.") }
            text = try ocr(image)
            kind = "Scan"
        case "rtf": text = NSAttributedString(rtf:data, documentAttributes:nil)?.string ?? ""
        case "docx": text = try docx(url)
        case "html","htm": text = try html(data).1
        default:
            guard let value = String(data:data, encoding:.utf8) ?? (data.starts(with:[255,254]) || data.starts(with:[254,255]) ? String(data:data,encoding:.utf16) : nil) else {
                throw Problem("Save this file as UTF-8 text and try again.")
            }
            text = value
        }
        return try make(title, kind, [Page(label:kind,text:clean(text))])
    }
    static func web(_ input: String,pageUpdate: @Sendable (PageUpdate) -> Void = { _ in },progress: @Sendable (String) -> Void = { _ in }) async throws -> Source {
        guard let url = URL(string: input.trimmed), url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else { throw Problem("Enter an HTTPS page address.") }
        let (data,response) = try await WebDownload().fetch(url)
        try Task.checkCancellation()
        if response.mimeType == "application/pdf" { return try make(url.lastPathComponent,"PDF",pdf(data,pageUpdate:pageUpdate,progress:progress),origin:input) }
        let fallback = url.host ?? input
        if response.mimeType == "text/plain" { return try make(fallback,"Web",[Page(label:fallback,text:String(decoding:data,as:UTF8.self))],origin:input) }
        guard response.mimeType == "text/html" else { throw Problem("Use a public HTML page, text file or PDF link.") }
        let (title, text) = try html(data)
        return try make(title?.trimmed.isEmpty == false ? title! : fallback, "Web", [Page(label:fallback,text:text)],origin:input)
    }
}

/// URLSession delivers chunks on its serial delegate queue. Cap decoded bytes
/// even when the response has no Content-Length or uses compression.
private final class WebDownload: NSObject, URLSessionDataDelegate {
    private struct State {
        var data = Data()
        var completion: CheckedContinuation<(Data,URLResponse),Error>?
        var failure: Problem?
    }
    private let state = Mutex(State())

    func fetch(_ url: URL) async throws -> (Data,URLResponse) {
        let session = URLSession(configuration:.ephemeral,delegate:self,delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with:URLRequest(url:url,timeoutInterval:30))
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                state.withLock { $0.completion = continuation }
                task.resume()
                if Task.isCancelled { task.cancel() }
            }
        } onCancel: {
            // A cancellation before continuation installation is picked up
            // immediately after resume. Never cancel an unregistered task.
            if self.state.withLock({ $0.completion != nil }) { task.cancel() }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        let url = request.url
        completionHandler(url?.scheme == "https" && url?.user == nil && url?.password == nil ? request : nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), response.url?.scheme == "https", response.expectedContentLength <= Importer.byteLimit else {
            state.withLock { $0.failure = Problem(response.expectedContentLength > Importer.byteLimit ? "Download exceeds 64 MB." : "This page is unavailable. Try pasting the text.") }
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let exceeded = state.withLock { value in
            if value.data.count + data.count > Importer.byteLimit {
                value.failure = Problem("Download exceeds 64 MB.")
                return true
            }
            value.data.append(data)
            return false
        }
        if exceeded { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        state.withLock { value in
            if let problem = value.failure { value.completion?.resume(throwing:problem) }
            else if let error { value.completion?.resume(throwing:error) }
            else if let response = task.response { value.completion?.resume(returning:(value.data,response)) }
            else { value.completion?.resume(throwing:Problem("No response from this page.")) }
            value.completion = nil
        }
    }
}
