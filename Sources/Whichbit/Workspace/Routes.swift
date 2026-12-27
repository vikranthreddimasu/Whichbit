import Foundation

enum Panel: Identifiable {
    case source(UUID), output(UUID), generate(Format), note(Turn?), passages([Evidence],Int,UUID? = nil), paste
    var id: String {
        switch self {
        case .source(let id), .output(let id): id.uuidString
        case .generate(let format): format.rawValue
        case .note(let turn): turn?.id.uuidString ?? "note"
        case .passages(_,_,let turn): "passages-" + (turn?.uuidString ?? "sample")
        case .paste: "paste"
        }
    }
}

enum Drawer: String { case sources = "Sources", studio = "Studio" }

enum PageMode { case notebook, library, settings }
struct ChatRowID: Hashable, Codable {
    let notebook: UUID
    let chat: UUID
}

enum Fly: Hashable {
    case chat(ChatRowID), renameChat(ChatRowID)
    case web, books, suggestions, actions, models, studioScope, composerAdd, sidebarAdd, add, search, create, rename, source, output, row(UUID)
    var centered: Bool { if case .renameChat = self { return true }; return self == .search || self == .create || self == .rename || self == .add }
}
enum Preference: String, CaseIterable {
    case general = "General", models = "Local models", chat = "Chat", shortcuts = "Keyboard shortcuts", data = "Data and privacy"
    var icon: String {
        switch self {
        case .general: "gearshape"
        case .models: "cpu"
        case .chat: "text.bubble"
        case .shortcuts: "keyboard"
        case .data: "lock"
        }
    }
}
