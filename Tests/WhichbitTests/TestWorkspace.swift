import Foundation
@testable import Whichbit

@MainActor
struct TestWorkspace {
    let library: Library
    let desk: Desk

    init(preferences: UserDefaults? = nil) {
        library = Library(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
        desk = Desk(library: library, preferences: preferences)
    }

    func close() {
        desk.flush()
        try? FileManager.default.removeItem(at: library.folder)
    }
}
