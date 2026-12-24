import SwiftUI
import WriterCore

struct RootView: View {
    @Bindable var store: ProjectStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Group {
            if store.hasProject { WorkspaceView(store: store) } else { WelcomeView(store: store) }
        }
        .background(Theme.bg)
        .background(WindowStyler())
        .ignoresSafeArea()
        .tint(Theme.accent)
        .onChange(of: store.previewMode) { old, new in
            if new == .window { openWindow(id: "preview") } else if old == .window { dismissWindow(id: "preview") }
        }
        .onChange(of: store.storylineToken) { openWindow(id: "storyline") }
        .onChange(of: store.libraryToken) { openWindow(id: "library") }
        .sheet(item: $store.prompt) { PromptSheet(request: $0) }
        .sheet(isPresented: $store.showPalette) { CommandPalette(store: store) }
        .confirmationDialog(
            "Move “\(store.sheet(store.pendingDelete)?.displayTitle ?? "this sheet")” to the Trash?",
            isPresented: Binding(get: { store.pendingDelete != nil }, set: { if !$0 { store.pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Move to Trash", role: .destructive) { store.confirmDelete() }
        } message: {
            Text("The markdown file goes to the Trash, so you can still get it back from there.")
        }
        .alert("Bibliography linked",
               isPresented: Binding(get: { store.bibliographyConfirmation != nil }, set: { if !$0 { store.bibliographyConfirmation = nil } })) {
            Button("OK", role: .cancel) {}
            Button("Show in Finder") { store.revealBibliography() }
        } message: {
            Text(store.bibliographyConfirmation ?? "")
        }
        .alert("Something went wrong",
               isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }
}

/// Three panes: outline, canvas, inspector.
struct WorkspaceView: View {
    @Bindable var store: ProjectStore

    var body: some View {
        HStack(spacing: 0) {
            if store.showOutline {
                OutlineView(store: store)
                Hairline()
            }
            VStack(spacing: 0) {
                TopBar(store: store)
                if let sheet = store.selectedSheet {
                    CanvasView(store: store, sheetID: sheet.id)
                        .id(sheet.id)   // fresh editor (and undo history) per sheet
                    StatusBar(store: store, sheet: sheet)
                } else {
                    EmptyCanvas(store: store)
                }
            }
            .frame(minWidth: 380)
            if store.previewMode == .docked {
                Hairline()
                PreviewPane(store: store, windowed: false)
                    .frame(minWidth: 320)
            }
            if store.showInspector, let sheet = store.selectedSheet {
                Hairline()
                InspectorView(store: store, sheet: sheet)
                    .padding(.top, 44)
                    .background(Theme.card)
            }
        }
        .animation(.easeInOut(duration: 0.16), value: store.showOutline)
        .animation(.easeInOut(duration: 0.16), value: store.showInspector)
        .animation(.easeInOut(duration: 0.16), value: store.previewMode == .docked)
    }
}

private struct TopBar: View {
    let store: ProjectStore

    var body: some View {
        HStack(spacing: 10) {
            // Leaves room for the window's traffic lights when the outline is hidden.
            if !store.showOutline {
                Color.clear.frame(width: 70, height: 1)
                iconButton("sidebar.left", help: "Show outline (⌃⌘S)") { store.showOutline = true }
            }
            if let sheet = store.selectedSheet {
                HStack(spacing: 6) {
                    Text(store.chapterTitle(sheet.chapter) ?? "Inbox").foregroundStyle(Theme.muted)
                    Text("/").foregroundStyle(Theme.track)
                    Text(sheet.displayTitle).foregroundStyle(Theme.text).lineLimit(1)
                }
                .font(Theme.ui(13))
            }
            Spacer(minLength: 12)
            Button { store.showPalette = true } label: {
                HStack(spacing: 8) {
                    Text("Quick actions")
                    Text("⌘K").font(Theme.mono(11.5)).foregroundStyle(Theme.muted)
                }
                .font(Theme.ui(13))
                .padding(.horizontal, 11).padding(.vertical, 5)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line))
            }
            .buttonStyle(.plain)
            .help("Run an action or jump to a sheet (⌘K)")
            if store.selectedSheet != nil {
                iconButton("point.topleft.down.to.point.bottomright.curvepath", help: "Storyline: re-order the manuscript (⇧⌘L)") { store.storylineToken += 1 }
                iconButton("doc.text.magnifyingglass", help: "Show or hide the preview (⇧⌘P)") { store.togglePreview() }
                iconButton("sidebar.right", help: "Show or hide the inspector (⌥⌘I)") { store.showInspector.toggle() }
            }
        }
        .padding(.horizontal, 22)
        .frame(height: 48)
        .padding(.top, 0)
    }

    private func iconButton(_ symbol: String, help: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(Theme.muted).frame(width: 26, height: 26)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct EmptyCanvas: View {
    let store: ProjectStore

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "text.cursor").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.muted)
            Text(store.sheets.isEmpty ? "No sheets yet" : "Select a sheet")
                .font(Theme.ui(18, .semibold)).foregroundStyle(Theme.text)
            Button("New Sheet") { store.newSheet() }
                .keyboardShortcut("n")
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Text("⌘K for quick actions").font(Theme.ui(12)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct WelcomeView: View {
    let store: ProjectStore

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "square.and.pencil").font(.system(size: 44, weight: .light)).foregroundStyle(Theme.accent)
            Text("Writer").font(Theme.ui(34, .bold)).tracking(-0.8)
            Text("Sheets for a dissertation, kept as plain markdown.").foregroundStyle(Theme.muted)
            HStack(spacing: 10) {
                Button("New Project…") { store.chooseAndCreateProject() }.buttonStyle(.borderedProminent)
                Button("Open Project…") { store.chooseAndOpenProject() }
            }
            .controlSize(.large)
            if let path = store.lastProjectPath {
                Button("Reopen \(URL(fileURLWithPath: path).lastPathComponent)") {
                    store.open(URL(fileURLWithPath: path, isDirectory: true))
                }
                .buttonStyle(.link)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
