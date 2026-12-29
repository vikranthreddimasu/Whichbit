import SwiftUI

@main
struct WhichbitApp: App {
    @NSApplicationDelegateAdaptor(QuitDelegate.self) private var delegate
    @State private var desk = Desk(preferences:.standard)
    @AppStorage("appearance") private var appearance = "System"
    var body: some Scene {
        Window("Whichbit",id:"folio") {
            Root(desk:desk)
                .windowToolbarFullScreenVisibility(.onHover)
                .preferredColorScheme(appearance == "System" ? nil : appearance == "Light" ? .light : .dark)
                .task { delegate.desk = desk; await desk.engine.refresh() }
                .task(priority:.background) {
                    // First text focus can synchronously load Writing Tools.
                    // Prime AppKit once after launch without taking focus.
                    for _ in 0..<5 {
                        do { try await Task.sleep(for:.seconds(1)) } catch { return }
                        guard NSApp.isActive, let window = NSApp.keyWindow,
                              !desk.busy, desk.fly == nil, !desk.settingUp else { continue }
                        if window.firstResponder is NSTextView { return }
                        let lastEvent = NSApp.currentEvent?.timestamp ?? 0
                        guard ProcessInfo.processInfo.systemUptime - lastEvent > 0.75 else { continue }
                        _ = NSTextInputContext.current
                        return
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in
                    if desk.engine.process?.isRunning == true { desk.engine.process?.terminate() }
                }
        }.windowStyle(.hiddenTitleBar).defaultSize(width:1260,height:806)
            .commands {
                CommandGroup(replacing:.newItem) {
                    Group {
                        Button("New Notebook…") { desk.fly = .create }.keyboardShortcut("n")
                        Button("Open Library") { desk.openLibrary() }.keyboardShortcut("o")
                        Button("Restore Notebook…") { desk.restore() }.keyboardShortcut("o",modifiers:[.command,.shift]).disabled(desk.busy)
                        Divider()
                        Button("Add Sources…") { desk.page = .notebook; desk.fly = .add }.keyboardShortcut("i").disabled(desk.importing)
                        Button("Export Notebook…") { desk.backup() }.keyboardShortcut("e",modifiers:[.command,.shift])
                    }.disabled(desk.navigationBlocked || desk.settingUp)
                    Button("Search All Notebooks") { desk.page = .notebook; desk.fly = .search }.keyboardShortcut("k").disabled(desk.settingUp)
                    Button("New Note") { desk.show(.note(nil)) }.keyboardShortcut("n",modifiers:[.command,.shift]).disabled(desk.settingUp)
                }
                CommandGroup(replacing:.appSettings) {
                    Button("Settings…") { desk.settings() }.keyboardShortcut(",").disabled(desk.settingUp)
                }
                CommandMenu("Notebook") {
                    Button("Keyboard Shortcuts") { desk.settings(.shortcuts) }.keyboardShortcut("/").disabled(desk.settingUp)
                    Button("Go Back") { desk.navigate(.back) }.keyboardShortcut("[").disabled(!desk.canNavigate(.back))
                    Button("Go Forward") { desk.navigate(.forward) }.keyboardShortcut("]").disabled(!desk.canNavigate(.forward))
                    Button("Back or Dismiss") { if desk.settingUp { desk.finishSetup() } else { desk.back() } }.keyboardShortcut(.escape,modifiers:[])
                        .disabled(!desk.settingUp && (!desk.canGoBack || desk.renamingTitle))
                    Divider()
                    Button("Toggle Sidebar") {
                        desk.fly = nil
                        if let width = NSApp.keyWindow?.contentView?.bounds.width, !WorkspaceLayout(width:width,desk:desk).fitsSidebar {
                            desk.revealSidebar()
                        } else { desk.showSidebar.toggle() }
                    }.keyboardShortcut("1").disabled(desk.settingUp || desk.page != .notebook)
                    Button("Toggle Sources") { desk.toggleDrawer(.sources) }.keyboardShortcut("3").disabled(desk.settingUp)
                    Button("Toggle Studio") { desk.toggleDrawer(.studio) }.keyboardShortcut("2").disabled(desk.settingUp)
                    Button("New Chat") { desk.startChat() }.keyboardShortcut("t").disabled(desk.navigationBlocked || desk.settingUp)
                    Divider()
                    Group {
                        Button("Previous Chat") { desk.moveChat(-1) }.keyboardShortcut("[",modifiers:[.command,.shift])
                            .disabled(desk.book.history?.isEmpty != false)
                        Button("Next Chat") { desk.moveChat(1) }.keyboardShortcut("]",modifiers:[.command,.shift])
                            .disabled(desk.book.history?.isEmpty != false)
                        Button(desk.book.chatPinned == true ? "Unpin Chat":"Pin Chat") {
                            desk.editChat(desk.book.chatID,pin:desk.book.chatPinned != true)
                        }.keyboardShortcut("p",modifiers:[.command,.option]).disabled(desk.busy)
                        Button("Rename Chat…") {
                            desk.fly = .renameChat(ChatRowID(notebook:desk.book.id,chat:desk.book.chatID))
                        }.keyboardShortcut("r",modifiers:[.command,.option]).disabled(desk.busy)
                    }.disabled(desk.navigationBlocked || desk.settingUp || desk.fly != nil || desk.page != .notebook || desk.renamingTitle)
                    Divider()
                    Button(desk.busy ? "Stop " + (desk.activeFormat?.rawValue ?? "Answer") : "Stop Import") {
                        if desk.busy { desk.job?.cancel() } else { desk.imports?.cancel() }
                    }.keyboardShortcut(".").disabled(!desk.busy && !desk.importing)
                }
            }
    }
}

@MainActor final class QuitDelegate: NSObject, NSApplicationDelegate {
    weak var desk: Desk?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let desk else { return .terminateNow }
        if let edit = desk.inactiveEdit {
            Task {
                await edit.value
                sender.reply(toApplicationShouldTerminate:finish(desk) == .terminateNow)
            }
            return .terminateLater
        }
        return finish(desk)
    }

    private func finish(_ desk: Desk) -> NSApplication.TerminateReply {
        desk.flush()
        if let failure = desk.savingError ?? desk.journal.issue {
            let alert = NSAlert()
            alert.messageText = "Changes couldn’t be saved"
            alert.informativeText = failure
            alert.addButton(withTitle:"Keep Working")
            alert.addButton(withTitle:"Quit Without Saving")
            if alert.runModal() != .alertSecondButtonReturn { return .terminateCancel }
            desk.store.discardPendingOnExit()
        }
        desk.exports.sync {}
        desk.job?.cancel()
        desk.imports?.cancel()
        return .terminateNow
    }
}
