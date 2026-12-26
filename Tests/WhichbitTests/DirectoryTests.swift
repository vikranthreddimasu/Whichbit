import Foundation
import Testing
@testable import Whichbit

enum CatalogFixture {
    static let families = [
        ModelFamily(id:"qwen3",summary:"A family of general-purpose reasoning models for writing, mathematics and code.",traits:["thinking","tools"],sizes:["0.6b","4b","8b","32b"]),
        ModelFamily(id:"llama3.2",summary:"Compact multilingual models for everyday questions and short summaries.",traits:["tools"],sizes:["1b","3b"]),
        ModelFamily(id:"gemma3",summary:"Multilingual writing, reasoning and text analysis.",traits:["vision"],sizes:["1b","4b","27b"]),
        ModelFamily(id:"large",summary:"A large language model for code.",traits:[],sizes:["70b"]),
        ModelFamily(id:"other",summary:"Cloud inference.",traits:["cloud"],sizes:[]),
        ModelFamily(id:"vectors",summary:"Vector representations of text.",traits:["embedding"],sizes:["1b"])
    ]
    static let versions = [("1.7b",1400),("4b",2500),("8b",5200),("14b",9300),("32b",20000),("235b",142000)].map { tag, size in
        RegistryVersion(id:"qwen3:"+tag,mb:size,size:ByteCountFormatter.string(fromByteCount:Int64(size)*1_000_000,countStyle:.file),context:"40K",digest:tag)
    }
}

@Test func directoryParsing() throws {
    let sample = """
    <a href="/library/test"><p>Code &amp; writing</p><span>tools</span><span>4b</span><svg></svg><span>60M</span></a>
    <a href="/library/../other"><p>Invalid</p></a>
    """
    let items = try OllamaDirectory.families(sample)
    #expect(items.count == 1)
    #expect(items.first?.summary == "Code & writing")
    #expect(items.first?.sizes == ["4b"])
    #expect(items.first?.traits == ["tools"])
    let tags = """
    <a href="/library/test:4b"><span>abcdef123456</span> • 3.1GB - 4.2GB • 128K context window • Text</a>
    <a href="/library/test:4b">test:4b</a>
    <a href="/library/test:cloud">123456abcdef • High Usage • 16K context window</a>
    <a href="/library/other:4b">123456abcdef • 5GB • 32K context window</a>
    """
    let rows = try OllamaDirectory.versions(tags,family:"test")
    #expect(rows.count == 2)
    let alias = LocalModel(name:"test:latest",size:4200000000,digest:"abcdef1234569999999")
    #expect(rows.first?.existing(in:[alias])?.name == "test:latest")
    #expect(rows.first?.mb == 4200 && rows.first?.context == "128K")
    #expect(rows.last?.canPull == false)
    #expect(throws:Problem.self) { try OllamaDirectory.families("wrong format") }
    #expect(throws:Problem.self) { try OllamaDirectory.versions(tags,family:"missing") }
}

@Test @MainActor func libraryBrowsing() throws {
    let browser = ModelExplorer()
    browser.open = true
    browser.index = .init(date:Date(),items:CatalogFixture.families)
    var mac = MacCapacity(memoryGB:16,context:8192,freeBytes:nil)
    #expect(mac.fit(2500) == .good && mac.fit(20000) == .large && mac.fit(nil) == .unknown)
    #expect(browser.results(mac).count == 6)
    let short = RegistryVersion(id:"short:1b",mb:700,size:"700 MB",context:"2K",digest:"xyz")
    #expect(mac.fit(short) == .context)
    browser.query = "summarize my PDFs"
    #expect(browser.results(mac).count == 2)
    browser.clear()
    browser.filter = .fits
    #expect(browser.results(mac).map(\.id) == ["qwen3","llama3.2","gemma3"])
    browser.filter = .languages
    #expect(browser.results(mac).count == 2)
    browser.clear()
    browser.query = "qwen3:4b"
    let family = try #require(browser.results(mac).first)
    browser.enter(family)
    #expect(browser.versionQuery == "4b" && browser.showAll)
    browser.back()
    #expect(browser.open && browser.selected == nil && browser.query == "qwen3:4b")
    browser.back()
    #expect(!browser.open)
    #expect(CatalogFixture.versions.highlights(for:mac).isEmpty)
    let deep = RegistryVersion(id:"deepseek-r1:1b",mb:900,size:"900 MB",context:"32K",digest:"d")
    #expect([deep].highlights(for:mac).isEmpty)
    let gemma = RegistryVersion(id:"gemma4:12b",mb:8022,size:"8 GB",context:"128K",digest:"g")
    #expect([gemma].highlights(for:mac).first?.id == gemma.id)
    let small = RegistryVersion(id:"gemma4:e2b",mb:4600,size:"4.6 GB",context:"128K",digest:"e")
    #expect([small,gemma].highlights(for:mac,preferred:gemma.id).first?.id == gemma.id)
    mac.context = 32768
    #expect(mac.fit(5200) == .tight)
    mac.freeBytes = 200_000_000
    #expect(mac.fit(2500) == .storage)
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["WHICHBIT_DIRECTORY"] != nil))
func liveDirectory() async throws {
    let index = try await OllamaDirectory.families(OllamaDirectory.fetch(nil))
    print("Official library:",index.count,"families")
    #expect(index.count > 100)
    #expect(index.contains { $0.id == "qwen3" && $0.traits.contains("thinking") && $0.sizes.contains("4b") })
    #expect(index.contains { $0.id == "nomic-embed-text" && $0.restriction != nil })
    for name in ["qwen3","gemma3","gemma4","gpt-oss","llama3.2","smollm2"] {
        let versions = try await OllamaDirectory.versions(OllamaDirectory.fetch(name),family:name)
        print(name,versions.count,"tags,",versions.filter(\.canPull).count,"local")
        for model in ModelChoice.all where model.id.hasPrefix(name + ":") {
            #expect(versions.contains { $0.id == model.id && $0.canPull })
        }
        #expect(versions.contains { $0.canPull && $0.id.hasPrefix(name + ":") })
        if name == "qwen3" { #expect(versions.contains { $0.id == "qwen3:4b" && $0.canPull }) }
        if name == "smollm2" { #expect(versions.contains { $0.id == "smollm2:135m" && $0.canPull }) }
    }
}
