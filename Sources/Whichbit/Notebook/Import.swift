import AppKit
import PDFKit
import Vision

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
    static func ocr(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
    }
    static func pdf(_ data: Data) throws -> [Page] {
        guard let doc = PDFDocument(data: data), !doc.isLocked else { throw Problem("This PDF is protected or unreadable. Import an unlocked copy.") }
        var pages = [Page]()
        for i in 0..<doc.pageCount {
            try Task.checkCancellation()
            guard let page = doc.page(at: i) else { continue }
            let text = try autoreleasepool {
                var text = page.string?.trimmed ?? ""
                if text.count < 15, let image = page.thumbnail(of: NSSize(width: 1800, height: 2200), for: .cropBox).cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    let result = try ocr(image)
                    if result.count > text.count { text = result }
                }
                return clean(text)
            }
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

    @concurrent static func file(_ url: URL) async throws -> Source {
        let suffix = url.pathExtension.lowercased()
        guard extensions.contains(suffix) else { throw Problem("This file type is unsupported. Export it as PDF or text.") }
        guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) <= byteLimit else { throw Problem("File exceeds 64 MB.") }
        let title = url.deletingPathExtension().lastPathComponent
        let data = try Data(contentsOf:url, options:.mappedIfSafe)
        if suffix == "pdf" { return try make(title, "PDF", pdf(data)) }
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
    static func web(_ input: String) async throws -> Source {
        guard let url = URL(string: input.trimmed), url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else { throw Problem("Enter an HTTPS page address.") }
        let session = URLSession(configuration:.ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (bytes, response) = try await session.bytes(for: URLRequest(url:url,timeoutInterval:30))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), response.url?.scheme == "https" else { throw Problem("This page is unavailable. Try pasting the text.") }
        guard response.expectedContentLength <= byteLimit else { throw Problem("Download exceeds 64 MB.") }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            guard data.count <= byteLimit else { throw Problem("Download exceeds 64 MB.") }
        }
        if response.mimeType == "application/pdf" { return try make(url.lastPathComponent,"PDF",pdf(data),origin:input) }
        let fallback = url.host ?? input
        if response.mimeType == "text/plain" { return try make(fallback,"Web",[Page(label:fallback,text:String(decoding:data,as:UTF8.self))],origin:input) }
        guard response.mimeType == "text/html" else { throw Problem("Use a public HTML page, text file or PDF link.") }
        let (title, text) = try html(data)
        return try make(title?.trimmed.isEmpty == false ? title! : fallback, "Web", [Page(label:fallback,text:text)],origin:input)
    }
}
