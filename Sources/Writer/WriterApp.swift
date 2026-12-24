import AppKit
import SwiftUI
import WriterCore

@main
struct WriterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = ProjectStore.shared

    var body: some Scene {
        Window("Writer", id: "main") {
            RootView(store: store)
                .frame(minWidth: 960, minHeight: 560)
                .task { store.reopenLast() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands { WriterCommands(store: store) }

        Window("Storyline", id: "storyline") {
            StorylineView(store: store, model: store.storyline)
                .frame(minWidth: 620, minHeight: 440)
        }
        .defaultSize(width: 1120, height: 760)

        Window("Bibliography", id: "library") {
            LibraryView(store: store, model: store.library)
                .frame(minWidth: 760, minHeight: 500)
        }
        .defaultSize(width: 940, height: 720)

        Window("Preview", id: "preview") {
            PreviewPane(store: store, windowed: true)
                .frame(minWidth: 520, minHeight: 400)
                // Closing the window (red button) hides the preview; docking sets the mode first.
                .onDisappear { if store.previewMode == .window { store.previewMode = .hidden } }
        }
        .defaultSize(width: 780, height: 860)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Lets the app come to the front even when started from `swift run`.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationDidBecomeActive(_ notification: Notification) { ProjectStore.shared.reloadBibliography() }
    func applicationDidResignActive(_ notification: Notification) { ProjectStore.shared.flush() }
    func applicationWillTerminate(_ notification: Notification) {
        ProjectStore.shared.library.saveIfSafe()
        ProjectStore.shared.flush()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

// MARK: - Menu bar

struct WriterCommands: Commands {
    let store: ProjectStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Sheet") { store.newSheet() }
                .keyboardShortcut("n")
                .disabled(!store.hasProject)
            Divider()
            Button("New Project…") { store.chooseAndCreateProject() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Open Project…") { store.chooseAndOpenProject() }
                .keyboardShortcut("o")
            Button("Close Project") { store.closeProject() }
                .disabled(!store.hasProject)
        }

        CommandGroup(replacing: .saveItem) {
            Button("Save") {
                if NSApp.keyWindow?.identifier?.rawValue.contains("library") == true { store.library.save() }
                else { store.flush() }
            }
                .keyboardShortcut("s")
                .disabled(!store.hasProject)
            Button("Reload from Disk") { store.reload() }
                .keyboardShortcut("r")
                .disabled(!store.hasProject)
            Divider()
            Button("Bibliography Library") { store.openLibrary() }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(!store.hasProject)
            Button("Link Bibliography…") { store.chooseAndLinkBibliography() }
                .disabled(!store.hasProject)
            Button("Show Project in Finder") { store.revealInFinder(nil) }
                .disabled(!store.hasProject)
        }

        CommandGroup(after: .sidebar) {
            Divider()
            Button(store.showOutline ? "Hide Outline" : "Show Outline") { store.showOutline.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .control])
            Button(store.showInspector ? "Hide Inspector" : "Show Inspector") { store.showInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
            Button(store.showYAML ? "Hide Raw YAML" : "Show Raw YAML") {
                store.showYAML.toggle()
                if store.showYAML { store.showInspector = true }
            }
            .keyboardShortcut("y", modifiers: [.command, .option])
            Button(store.previewMode == .hidden ? "Show Preview" : "Hide Preview") { store.togglePreview() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(!store.hasProject)
            Button(store.previewMode == .window ? "Dock Preview in Window" : "Move Preview to Its Own Window") {
                store.previewMode == .window ? store.dockPreview() : store.popOutPreview()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift, .option])
            .disabled(!store.hasProject)
            Divider()
            Button("Storyline") { store.storylineToken += 1 }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!store.hasProject)
            Menu("Editor Font") { EditorFontMenuItems(store: store) }
            Divider()
            Button("Quick Actions…") { store.showPalette = true }
                .keyboardShortcut("k")
        }

        CommandMenu("Sheet") {
            SheetMenuItems(store: store, id: store.selection)
        }

        CommandMenu("Go") {
            Button("Next Sheet") { store.selectAdjacent(1) }
                .keyboardShortcut("]")
            Button("Previous Sheet") { store.selectAdjacent(-1) }
                .keyboardShortcut("[")
            Divider()
            Button("New Chapter…") { store.askNewChapter() }
                .disabled(!store.hasProject)
            Button("New Research Question…") { store.askNewResearchQuestion() }
                .disabled(!store.hasProject)
            Button("New Theme…") { store.askNewTheme() }
                .disabled(!store.hasProject)
        }
    }
}
