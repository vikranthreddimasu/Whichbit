import Foundation
import Testing
@testable import Whichbit

@Test func modelCatalog() {
    #expect(ModelChoice.parse("  ollama pull Qwen3:4b ") == "qwen3:4b")
    #expect(ModelChoice.parse("ollama run llama3.2") == "llama3.2:latest")
    #expect(ModelChoice.title(for:"inkling-2-mini:latest") == "Inkling 2 Mini")
    #expect(ModelChoice.title(for:"inkling-2-mini:custom") == "inkling-2-mini:custom")
    #expect(ModelChoice.parse("user/model:tag") == "user/model:tag")
    for tag in ["", "qwen3:cloud", "text-embed", "ollama pull foo; echo other", "https://example.org", "foo:"] {
        #expect(ModelChoice.parse(tag) == nil)
    }
    for item in ModelChoice.all {
        #expect(ModelChoice.parse(item.id) == item.id)
        #expect(item.sizeMB > 0)
    }
}

@Test @MainActor func findPreferences() throws {
    #expect(Preference.models.matches("Download ollama"))
    #expect(Preference.chat.matches("context"))
    #expect(Preference.general.matches("theme"))
    let folder = URL.temporaryDirectory.appending(path:UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let desk = Desk(library:Library(folder:folder))
    defer { desk.flush() }
    desk.settings(.models)
    desk.settingsSearch = "foo"
    desk.back()
    #expect(desk.page == .settings && desk.settingsSearch.isEmpty)
    desk.back()
    #expect(desk.page == .notebook)
}

@Test func chatStyle() throws {
    let suite = UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName:suite))
    defer { prefs.removePersistentDomain(forName:suite) }
    #expect(ChatStyle.saved(in:prefs).followUps)
    prefs.set(false,forKey:"useFollowUps")
    prefs.set("Brief",forKey:"answerLength")
    prefs.set("Bullets",forKey:"answerLayout")
    let style = ChatStyle.saved(in:prefs)
    #expect(!style.followUps)
    #expect(style.instruction.contains("bulleted") && style.instruction.contains("three sentences"))
    #expect(style.instruction.contains("Cite each factual claim"))
    prefs.set("unknown",forKey:"answerLayout")
    #expect(!ChatStyle.saved(in:prefs).instruction.contains("unknown"))
}

// Opt in only. Launch a separate runtime with an empty, temporary model directory.
// Never send a deletion to the normal Ollama service.
@Test(.enabled(if:ProcessInfo.processInfo.environment["WHICHBIT_PULL_TEST"] != nil))
@MainActor func modelLifecycle() async throws {
    let directory = URL.temporaryDirectory.appending(path:"whichbit-model-test-" + UUID().uuidString)
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:directory) }
    let engine = Engine()
    engine.api.port = Int.random(in:41000...49000)
    let process = Process()
    process.executableURL = URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["WHICHBIT_PULL_TEST"]))
    process.arguments = ["serve"]
    var environment = ProcessInfo.processInfo.environment
    environment["OLLAMA_MODELS"] = directory.path
    environment["OLLAMA_HOST"] = "127.0.0.1:" + String(engine.api.port)
    environment["OLLAMA_NO_CLOUD"] = "1"
    process.environment = environment
    process.standardError = FileHandle.nullDevice
    try process.run()
    defer { if process.isRunning { process.terminate(); process.waitUntilExit() } }
    for _ in 0..<40 {
        if (try? await engine.api.models()) != nil { break }
        try await Task.sleep(for:.milliseconds(200))
    }
    try #require(process.isRunning)
    try #require(try await engine.api.models().isEmpty)
    engine.online = true
    let versions = try await OllamaDirectory.versions(OllamaDirectory.fetch("smollm2"),family:"smollm2")
    let tiny = try #require(versions.first { $0.id == "smollm2:135m" && $0.canPull && ($0.mb ?? 999) < 320 }).id
    engine.pull(tiny)
    engine.pull("qwen3:8b")
    #expect(engine.activity == .downloading(tiny))
    engine.transfer?.cancel()
    await engine.transfer?.value
    #expect(engine.activity == .cancelled(tiny))
    engine.pull(tiny)
    await engine.transfer?.value
    try #require(engine.activity == .complete(tiny))
    #expect(engine.model == tiny && engine.ready)
    try #require(process.isRunning)
    try #require(FileManager.default.fileExists(atPath:directory.appending(path:"manifests/registry.ollama.ai/library/smollm2/135m").path))
    engine.remove(tiny)
    await engine.transfer?.value
    #expect(engine.models.isEmpty && !engine.ready && engine.model.isEmpty)
    #expect(try await engine.api.models().isEmpty)
}

@Test func guidedChoice() {
    var mac = MacCapacity(memoryGB:24,context:8192,freeBytes:25_000_000_000)
    func pick(_ goal: ModelGoal, _ local: [LocalModel] = []) -> ModelPick? {
        goal.pick(mac:mac,models:local,current:"qwen3:4b")
    }
    #expect(pick(.everyday)?.choice.id == "gemma4:12b")
    #expect(pick(.compare)?.choice.id == "gpt-oss:20b")
    #expect(pick(.writing)?.choice.id == "gemma4:12b")
    #expect(pick(.summary)?.choice.id == "gemma4:12b")
    let mlx = LocalModel(name:"custom-gemma:latest",size:7714091504,digest:"c7597fc90b86aff6")
    #expect(pick(.everyday,[mlx])?.installed?.name == mlx.name)
    #expect(pick(.fast)?.choice.id == "gemma3:4b")
    let current = LocalModel(name:"qwen3:4b",size:2_500_000_000)
    let alias = LocalModel(name:"gpt-oss:latest",size:13_793_441_427,digest:"sha256:f38aa0c53da5ffff")
    #expect(pick(.compare,[alias,current])?.installed?.name == alias.name)
    let other = LocalModel(name:"qwen3:latest",size:alias.size,digest:alias.digest)
    #expect(pick(.compare,[other])?.installed == nil)
    let remote = LocalModel(name:"gemma4:12b-cloud",size:900,remote_host:"example.org")
    #expect(pick(.everyday,[remote])?.installed == nil)
    #expect(pick(.everyday,[current])?.installed == nil)
    mac.context = 16384
    #expect(pick(.compare)?.choice.id == "gemma4:12b")
    mac.context = 8192
    mac.freeBytes = 9_000_000_000
    #expect(pick(.compare)?.choice.id == "gemma4:12b")
    mac.freeBytes = 10
    #expect(pick(.everyday) == nil)
    #expect(pick(.compare,[alias])?.installed?.name == alias.name)
    mac.freeBytes = nil
    mac.memoryGB = 16
    #expect(pick(.compare)?.choice.id == "gemma4:12b")
    mac.memoryGB = 8
    #expect(pick(.everyday)?.choice.id == "llama3.2:3b")
    mac.context = 32768
    #expect(pick(.everyday,[current]) == nil)
    for memory in [8,12,16,18,24,32,64,128] {
        mac.memoryGB = memory
        for context in [4096,8192,16384,32768] {
            mac.context = context
            for goal in ModelGoal.allCases {
                if let choice = pick(goal,[current])?.choice {
                    #expect(mac.fit(choice.sizeMB) == .good)
                    #expect(!choice.id.contains("qwen") && !choice.id.contains("deepseek"))
                }
            }
        }
    }
}

@Test @MainActor func firstRunModels() throws {
    let suite = UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName:suite))
    let folder = URL.temporaryDirectory.appending(path:suite)
    let library = Library(folder:folder)
    defer {
        prefs.removePersistentDomain(forName:suite)
        try? FileManager.default.removeItem(at:folder)
    }
    let new = Desk(library:library,preferences:prefs)
    #expect(new.settingUp)
    new.explorer.goal = .compare
    new.flush()
    let resumed = Desk(library:library,preferences:prefs)
    #expect(resumed.settingUp && resumed.explorer.goal == .compare)
    resumed.finishSetup()
    let returning = Desk(library:library,preferences:prefs)
    #expect(!returning.settingUp && returning.explorer.goal == .compare)
    prefs.removePersistentDomain(forName:suite)
    let upgraded = Desk(library:library,preferences:prefs)
    #expect(!upgraded.settingUp && upgraded.explorer.goal == .everyday)
}
