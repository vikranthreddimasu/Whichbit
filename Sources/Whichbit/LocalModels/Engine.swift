import Foundation
import Observation

@Observable @MainActor final class Engine {
    var api = Ollama()
    var models = [LocalModel]()
    private let preferences: UserDefaults?
    var model: String {
        didSet { preferences?.set(model, forKey: "model") }
    }
    var context: Int {
        didSet { preferences?.set(context, forKey: "context") }
    }

    init(preferences: UserDefaults? = nil) {
        self.preferences = preferences
        model = preferences?.string(forKey: "model") ?? ""
        let saved = preferences?.integer(forKey: "context") ?? 0
        context = saved > 0 ? saved : 8192
    }

    var ready: Bool { online && models.contains { $0.name == model } }
    var checking = false
    var online = false
    var progress: Double?
    var status = ""
    var issue = ""
    var activity: ModelActivity?
    var transfer: Task<Void,Never>?
    var isRemoving: Bool { if case .removing = activity { true } else { false } }
    var managing: Bool {
        if case .downloading = activity { return true }
        return checking || isRemoving || transfer != nil
    }
    var process: Process?

    func refresh() async {
        guard !managing else { return }
        activity = nil
        checking = true
        issue = ""
        defer { checking = false }
        do {
            if let available = try? await api.models() { set(available); return }
            let runtime = Bundle.main.resourceURL?.appending(path:"Ollama/ollama")
            if let runtime, FileManager.default.isExecutableFile(atPath:runtime.path) {
                api.port = 11485
                if let available = try? await api.models() { set(available); return }
                if process?.isRunning != true {
                    let proc = Process()
                    proc.executableURL = runtime
                    proc.arguments = ["serve"]
                    var env = ProcessInfo.processInfo.environment
                    env["OLLAMA_NO_CLOUD"] = "1"
                    env["OLLAMA_HOST"] = "127.0.0.1:11485"
                    env["OLLAMA_NUM_PARALLEL"] = "1"
                    env["OLLAMA_MODELS"] = URL.homeDirectory.appending(path:".ollama/models").path
                    proc.environment = env
                    proc.standardOutput = FileHandle.nullDevice
                    proc.standardError = FileHandle.nullDevice
                    try proc.run()
                    process = proc
                }
                for _ in 0..<30 {
                    try await Task.sleep(for:.milliseconds(200))
                    if let available = try? await api.models() { set(available); return }
                }
            }
            throw Problem("Start Ollama on this Mac, then click Refresh.")
        } catch { online = false; issue = error.localizedDescription }
    }
    private func set(_ available: [LocalModel]) {
        online = true
        models = available.sorted { $0.name < $1.name }
        if !ready {
            // Never silently switch to an arbitrary installed model on refresh.
            model = ""
        }
    }
    func pull(_ tag: String, selectWhenReady: Bool = false) {
        guard online, !managing, Ollama.valid(tag), !tag.lowercased().contains("embed") else { return }
        let previous = model
        activity = .downloading(tag)
        progress = nil
        status = "Connecting to the registry…"
        transfer = Task {
            defer { transfer = nil; progress = nil; status = "" }
            do {
                try await api.pull(tag) { [weak self] message, fraction in
                    await MainActor.run { self?.status = message; self?.progress = fraction }
                }
                try Task.checkCancellation()
                set(try await api.models())
                guard let match = models.first(where:{ $0.name.lowercased() == tag.lowercased() || $0.name.lowercased() == tag.lowercased() + ":latest" }) else {
                    throw Problem("Ollama did not list this as a local chat model. Check the tag or try a suggested model.")
                }
                if model.isEmpty || (selectWhenReady && model == previous) { model = match.name }
                activity = .complete(match.name)
            } catch {
                activity = Task.isCancelled ? .cancelled(tag) : .failed(tag,Self.downloadMessage(error))
            }
        }
    }

    static func downloadMessage(_ error: Error) -> String {
        let detail = error.localizedDescription
        let text = detail.lowercased()
        if text.contains("file does not exist") || text.contains("not found") {
            return "Ollama couldn’t find that model. Check the spelling and version."
        }
        if text.contains("no space left") {
            return "There isn’t enough space in the Ollama model folder. Free up disk space and retry."
        }
        if text.contains("timeout") || text.contains("timed out") || text.contains("no such host") {
            return "The registry didn’t respond. Check your internet connection and retry."
        }
        if let urlError = error as? URLError, urlError.code == .cannotConnectToHost {
            return "Can’t connect to Ollama. Click Refresh to reconnect."
        }
        return detail
    }

    func remove(_ tag: String) {
        guard online, !managing, models.contains(where:{ $0.name == tag }) else { return }
        activity = .removing(tag)
        transfer = Task {
            defer { transfer = nil }
            do {
                try await api.remove(tag)
                set(models.filter { $0.name != tag })
                activity = nil
            } catch { activity = .removalFailed(tag,error.localizedDescription) }
        }
    }

    var displayName: String {
        ModelChoice.title(for:model).replacingOccurrences(of:":",with:" ").limited(22)
    }
}
