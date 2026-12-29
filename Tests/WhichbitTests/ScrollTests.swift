import SwiftUI
import Testing
@testable import Whichbit

// Exercises actual lazy row creation, layout and recycling without ordering a
// window on screen. Times include run-loop scheduling, not display presentation.
@Test(.enabled(if: ProcessInfo.processInfo.environment["WHICHBIT_SCROLL"] == "1"))
@MainActor func scrollLongConversation() async throws {
    _ = NSApplication.shared
    let workspace = TestWorkspace()
    defer { workspace.close() }
    let desk = workspace.desk
    let refs = Notebook.sample.outputs[0].evidence
    desk.book.turns = (1...500).map { i in
        Turn(question:"What did the team find at station \(i)?",answer:"The gauges measured **12 mm** of fog drip at site \(i) during the rainless week [2].\n\nThe record for station \(i) covers only one week, so further measurements are needed [1, 2].\n\nCompare the ridge and grove at station \(i) in spring [5].",model:"fixture",evidence:refs)
    }
    let bounds = NSRect(x:0,y:0,width:1060,height:850)
    let window = NSWindow(contentRect:bounds,styleMask:.borderless,backing:.buffered,defer:false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let host = NSHostingView(rootView:Conversation(desk:desk,windowHeight:850).frame(width:1060,height:850))
    window.contentView = host
    host.frame = bounds
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for:.milliseconds(150))
    func find(_ view:NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView, scroll.bounds.height > 400 { return scroll }
        for child in view.subviews { if let result = find(child) { return result } }
        return nil
    }
    let scroll = try #require(find(host))
    let clip = scroll.contentView
    for pass in 0..<3 {
        var times = [Double]()
        let startY = clip.bounds.minY
        for _ in 0..<360 {
            let start = ProcessInfo.processInfo.systemUptime
            clip.scroll(to:NSPoint(x:0,y:clip.bounds.minY + (pass == 1 ? 52 : -52)))
            scroll.reflectScrolledClipView(clip)
            await Task.yield()
            host.layoutSubtreeIfNeeded()
            times.append((ProcessInfo.processInfo.systemUptime-start)*1000)
        }
        let travel = abs(clip.bounds.minY-startY)
        #expect(travel > 12000)
        times.sort()
        print("SCROLL pass=\(pass) points=\(Int(travel)) median=\(times[180]) p95=\(times[342]) total=\(times.reduce(0,+)) ms")
    }
}

@Test @MainActor func groupedPassages() {
    let body = "Trees 🌲 [2, 5, 8].\n\n**Fog** [2] [0, 10] [4](https://example.org)"
    #expect(References.numbers(body,count:8) == [2,5,8])
    let formatted = References.format(body,count:8)
    let urls = formatted.runs.compactMap { $0.link }
    #expect(urls.filter { $0.scheme == "folio" }.map { $0.lastPathComponent } == ["2","5","8","2"])
    #expect(urls.last?.host == "example.org")
    #expect(String(formatted.characters).contains("\n\nFog"))
    #expect(String(formatted.characters).contains("[10]"))
    #expect(String(formatted.characters).hasPrefix("Trees 🌲\u{00a0}[2,\u{00a0}5,\u{00a0}8]."))
}

@Test @MainActor func changedAnswerInvalidatesCache() {
    let cache = AnswerCache()
    var turn = Turn(question:"When?",answer:"July [1]",model:"fixture",evidence:Notebook.sample.outputs[0].evidence)
    let original = cache.text(for:turn,selected:nil)
    #expect(original.runs.contains { $0.link != nil })
    #expect(cache.text(for:turn,selected:1) != original)
    #expect(cache.text(for:turn,selected:nil) == original)
    turn.answer = "August [1]"
    #expect(String(cache.text(for:turn,selected:nil).characters).hasPrefix("August"))
    turn.evidence = []
    #expect(String(cache.text(for:turn,selected:nil).characters) == "August [1]")
}
