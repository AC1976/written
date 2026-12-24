import AppKit
import Observation
import SwiftUI
import WriterCore

/// A request for a one-line text answer (new chapter, new research question, …).
struct PromptRequest: Identifiable {
    let id = UUID()
    var title: String
    var message: String = ""
    var placeholder: String
    var confirmLabel: String = "Create"
    var submit: @MainActor (String) -> Void
}

enum BibliographyStatus: Equatable {
    case missing                 // no file found
    case loaded(entries: Int)
    case unreadable(String)
}

/// Where the rendered preview lives.
enum PreviewMode { case hidden, docked, window }

/// All app state and actions. Files on disk stay canonical: every change is
/// written back to the sheet's markdown file or to `trunk.yaml`.
@MainActor @Observable
final class ProjectStore {
    static let shared = ProjectStore()

    private(set) var project: Project?
    private(set) var outline = Outline.reconcile(trunk: Trunk(), sheets: [])
    private(set) var hasUnsavedChanges = false
    /// The linked `.bib`, read-only. Reloaded when the app comes to the front.
    private(set) var bibliography = Bibliography.empty
    private(set) var bibliographyStatus: BibliographyStatus = .missing
    private var bibliographyStamp: Date?

    var selection: String? {
        didSet { if oldValue != selection { flush() } }
    }
    var showOutline = true
    var showInspector = true
    var showYAML = false
    var showPalette = false
    var prompt: PromptRequest?
    let library = LibraryModel()
    let storyline = StorylineModel()
    /// Bumped to ask the main window to open the storyline window.
    var storylineToken = 0
    var editorFont = EditorFont(
        id: UserDefaults.standard.string(forKey: "editorFont") ?? EditorFont.defaultID,
        size: UserDefaults.standard.object(forKey: "editorFontSize") as? Double ?? EditorFont.defaultSize,
        spacing: UserDefaults.standard.string(forKey: "editorLineSpacing").flatMap(LineSpacing.init) ?? .relaxed
    ) {
        didSet {
            UserDefaults.standard.set(editorFont.id, forKey: "editorFont")
            UserDefaults.standard.set(Double(editorFont.size), forKey: "editorFontSize")
            UserDefaults.standard.set(editorFont.spacing.rawValue, forKey: "editorLineSpacing")
        }
    }
    /// Bumped to ask the main window to open the library window.
    var libraryToken = 0
    var errorMessage: String?
    /// Confirmation shown after linking a bibliography.
    var bibliographyConfirmation: String?
    var pendingDelete: String?
    /// Bumped to ask the canvas to take keyboard focus.
    var focusEditorToken = 0
    var previewMode: PreviewMode = UserDefaults.standard.bool(forKey: "previewDocked") ? .docked : .hidden {
        didSet { UserDefaults.standard.set(previewMode == .docked, forKey: "previewDocked") }
    }

    @ObservationIgnored private var dirty: Set<String> = []
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var indexByID: [String: Int] = [:]

    private static let lastProjectKey = "lastProjectPath"

    // MARK: - Reading state

    var hasProject: Bool { project != nil }
    var projectName: String { project?.root.deletingPathExtension().lastPathComponent ?? "Writer" }
    var trunk: Trunk { project?.trunk ?? Trunk() }
    var sheets: [Sheet] { project?.sheets ?? [] }

    func sheet(_ id: String?) -> Sheet? {
        guard let id, let project, let i = indexByID[id], i < project.sheets.count else { return nil }
        return project.sheets[i]
    }

    var selectedSheet: Sheet? { sheet(selection) }

    /// The sheet sitting at a position in a chapter's manuscript order.
    func sheetID(inChapter chapterID: String, at index: Int) -> String? {
        guard let order = trunk.chapter(id: chapterID)?.order, order.indices.contains(index) else { return nil }
        return order[index]
    }

    /// ⇧⌘P: show or hide the preview, wherever it currently is.
    func togglePreview() { previewMode = previewMode == .hidden ? .docked : .hidden }
    func popOutPreview() { previewMode = .window }
    func dockPreview() { previewMode = .docked }

    func chapterTitle(_ id: String?) -> String? {
        guard let id else { return nil }
        return trunk.chapter(id: id)?.title
    }

    /// Sheets in the order the sidebar shows them.
    var visibleOrder: [String] {
        outline.inbox + outline.chapters.flatMap { $0.placed + $0.loose }
    }

    func placement(of id: String) -> Placement { outline.placement(of: id) }

    var issueMessages: [String] {
        guard let project else { return [] }
        let fileIssues = project.loadIssues.map { "Could not read \($0.file): \($0.message)" }
        return fileIssues + outline.issues.map(describe)
    }

    private func describe(_ issue: OutlineIssue) -> String {
        func title(_ id: String) -> String { sheet(id)?.displayTitle ?? id }
        switch issue {
        case let .unknownChapter(s, c): return "“\(title(s))” points at a chapter that no longer exists (\(c)). It is shown in the Inbox."
        case let .unknownResearchQuestion(s, q): return "“\(title(s))” points at an unknown research question (\(q))."
        case let .orderedSheetMissing(c, s): return "Chapter “\(chapterTitle(c) ?? c)” lists a sheet that does not exist (\(s))."
        case let .orderedSheetElsewhere(c, s): return "Chapter “\(chapterTitle(c) ?? c)” lists “\(title(s))”, which belongs to another chapter."
        case let .duplicateOrderEntry(c, s): return "Chapter “\(chapterTitle(c) ?? c)” lists “\(title(s))” twice."
        case let .duplicateSheetID(id): return "Two files share the sheet id \(id)."
        }
    }

    // MARK: - Opening and creating projects

    func reopenLast() {
        guard project == nil else { return }
        // `Writer --project /path/to/Project.writer` opens that folder without touching preferences.
        if let flag = CommandLine.arguments.firstIndex(of: "--project"), flag + 1 < CommandLine.arguments.count {
            let url = URL(fileURLWithPath: CommandLine.arguments[flag + 1], isDirectory: true)
            if FileManager.default.fileExists(atPath: url.path) { set(projectFrom: url) }
            return
        }
        guard let path = UserDefaults.standard.string(forKey: Self.lastProjectKey) else { return }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        if FileManager.default.fileExists(atPath: url.path) { open(url) }
    }

    var lastProjectPath: String? { UserDefaults.standard.string(forKey: Self.lastProjectKey) }

    func chooseAndOpenProject() {
        if let url = Panels.chooseProjectFolder() { open(url) }
    }

    func chooseAndCreateProject() {
        guard let url = Panels.chooseNewProjectLocation() else { return }
        let hasTrunk = FileManager.default.fileExists(atPath: url.appendingPathComponent(Project.trunkFileName).path)
        if hasTrunk { open(url); return }   // never overwrite an existing project's trunk
        flush()
        do {
            set(project: try Project.create(at: url))
            remember(url)
        } catch { fail("Could not create the project", error) }
    }

    func open(_ url: URL) {
        library.saveIfSafe()
        flush()
        if set(projectFrom: url) { remember(url) }
    }

    @discardableResult
    private func set(projectFrom url: URL) -> Bool {
        do {
            set(project: try Project.load(from: url))
            return true
        } catch {
            fail("Could not open the project", error)
            return false
        }
    }

    func reload() {
        guard let root = project?.root else { return }
        flush()
        let keep = selection
        do {
            set(project: try Project.load(from: root))
            if let keep, sheet(keep) != nil { selection = keep }
        } catch { fail("Could not reload the project", error) }
    }

    func closeProject() {
        library.saveIfSafe()
        library.reset()
        storyline.reset()
        flush()
        project = nil
        selection = nil
        rebuild()
    }

    private func remember(_ url: URL) {
        UserDefaults.standard.set(url.path, forKey: Self.lastProjectKey)
    }

    private func set(project new: Project) {
        if project?.root != new.root { library.reset(); storyline.reset() }
        library.store = self
        project = new
        dirty.removeAll()
        hasUnsavedChanges = false
        rebuild()
        bibliographyStamp = nil
        reloadBibliography()
        // Resume where the writing left off.
        selection = new.sheets.max { $0.modified < $1.modified }?.id
    }

    // MARK: - Bibliography

    /// Re-reads the `.bib` if it changed on disk. Cheap enough to call whenever the app activates.
    func reloadBibliography(force: Bool = false) {
        guard let project else { bibliography = .empty; bibliographyStatus = .missing; return }
        let url = project.bibliographyURL
        let stamp = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        guard force || stamp != bibliographyStamp || stamp == nil else { return }
        bibliographyStamp = stamp
        defer { library.refresh() }
        guard stamp != nil else { bibliography = .empty; bibliographyStatus = .missing; return }
        do {
            bibliography = try Bibliography.load(from: url)
            bibliographyStatus = .loaded(entries: bibliography.entries.count)
        } catch {
            bibliography = .empty
            bibliographyStatus = .unreadable(error.localizedDescription)
        }
    }

    func chooseAndLinkBibliography() {
        guard project != nil, let url = Panels.chooseBibliography() else { return }
        library.saveIfSafe()   // into the file it came from, before switching
        library.reset()
        project!.trunk.bibliography = project!.storedBibliographyPath(for: url)
        saveTrunk()
        bibliographyStamp = nil
        reloadBibliography(force: true)
        bibliographyConfirmation = confirmationText()
    }

    private func confirmationText() -> String {
        let summary = switch bibliographyStatus {
        case .loaded(0): "No references were found in this file. Check that it is a .bib file."
        case .loaded(let n): "\(n) \(n == 1 ? "reference" : "references") loaded."
        case .missing: "The file could not be found."
        case .unreadable(let message): "The file could not be read: \(message)"
        }
        return "\(bibliographyFileName)\nin \(bibliographyFolder)\n\n\(summary)"
    }

    var bibliographyFileName: String { project?.bibliographyURL.lastPathComponent ?? "" }

    /// The folder holding the `.bib`, with the home folder shortened to `~`.
    var bibliographyFolder: String {
        guard let url = project?.bibliographyURL else { return "" }
        return (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }

    func resizeEditorText(by delta: CGFloat) {
        editorFont.size = min(max(editorFont.size + delta, EditorFont.sizes.lowerBound), EditorFont.sizes.upperBound)
    }

    // MARK: - Storyline

    /// Makes the tried-out order the manuscript's order.
    func applyStoryline() {
        guard project != nil else { return }
        let base = Storyline(outline: outline)
        let changes = base.applying(storyline.moves).changes(from: base)
        for (id, chapter) in changes.chapters {
            edit(id) { $0.chapter = chapter }
        }
        for (chapterID, order) in changes.orders {
            guard let i = project!.trunk.chapters.firstIndex(where: { $0.id == chapterID }) else { continue }
            // Keep entries whose file could not be read, so they are not forgotten.
            let unread = project!.trunk.chapters[i].order.filter { sheet($0) == nil }
            project!.trunk.chapters[i].order = order + unread
        }
        saveTrunk()
        rebuild()
        flush()
        storyline.moves = []
    }

    /// A title-only sheet at the end of a chapter (or in the inbox).
    func newStub(titled title: String, inChapter chapterID: String?) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard project != nil, !title.isEmpty else { return }
        flush()
        var stub = Sheet(chapter: chapterID)
        stub.status = .stub
        stub.body = title + "\n"
        do {
            try project?.save(stub)
            if let chapterID { project!.trunk.place(sheetID: stub.id, inChapter: chapterID, at: nil) }
            saveTrunk()
            rebuild()
        } catch { fail("Could not create the stub", error) }
    }

    // MARK: - Library

    func openLibrary(_ key: String? = nil) {
        if let key, bibliography[key] != nil { library.go(to: .entry(key)) }
        libraryToken += 1
    }

    /// The `.bib` as it is on disk right now. Empty when there is no file yet.
    func bibliographyText() throws -> String {
        guard let project else { return "" }
        let url = project.bibliographyURL
        if !FileManager.default.fileExists(atPath: url.path) {
            // A linked file that has gone missing must not be replaced by a new, empty one.
            if project.trunk.bibliography != nil { throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: url.path]) }
            return ""
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Applies an edit to the file as it is now, keeping copies from before.
    func changeBibliography(_ change: (String) throws -> String) throws {
        guard let project else { return }
        let url = project.bibliographyURL.resolvingSymlinksInPath()
        let old = try bibliographyText()
        let new = try change(old)
        if !old.isEmpty {
            // `.original` is the file before Writer first touched it; `.bak` is one save back.
            let original = url.appendingPathExtension("original")
            if !FileManager.default.fileExists(atPath: original.path) {
                try old.write(to: original, atomically: true, encoding: .utf8)
            }
            try old.write(to: url.appendingPathExtension("bak"), atomically: true, encoding: .utf8)
        }
        try new.write(to: url, atomically: true, encoding: .utf8)
        reloadBibliography(force: true)
    }

    func sheets(citing key: String) -> [Sheet] {
        sheets.filter { Citations.keys(in: $0.body).contains(key) }
    }

    func renameCites(from old: String, to new: String) {
        for sheet in sheets(citing: old) {
            let body = NSMutableString(string: sheet.body)
            for range in Citations.ranges(in: sheet.body).reversed() where body.substring(with: range) == "@" + old {
                body.replaceCharacters(in: range, with: "@" + new)
            }
            updateBody(sheet.id, body as String)
        }
        flush()
    }

    func revealBibliography() {
        guard let url = project?.bibliographyURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func rebuild() {
        let sheets = project?.sheets ?? []
        indexByID = Dictionary(sheets.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        outline = Outline.reconcile(trunk: trunk, sheets: sheets)
        if let s = selection, indexByID[s] == nil { selection = nil }
    }

    // MARK: - Saving

    func flush() {
        saveTask?.cancel()
        guard project != nil else { return }
        for id in dirty {
            guard let s = sheet(id) else { continue }
            do { try project?.save(s) } catch { fail("Could not save “\(s.displayTitle)”", error) }
        }
        dirty.removeAll()
        hasUnsavedChanges = false
    }

    private func scheduleSave() {
        hasUnsavedChanges = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    private func saveTrunk() {
        do { try project?.saveTrunk() } catch { fail("Could not save trunk.yaml", error) }
    }

    private func fail(_ message: String, _ error: Error) {
        errorMessage = "\(message).\n\n\(error.localizedDescription)"
    }

    // MARK: - Sheet edits

    /// Edits one sheet, stamps `modified`, and queues it for saving.
    /// `structural` edits (chapter changes) also rebuild the outline.
    private func edit(_ id: String, structural: Bool = false, _ change: (inout Sheet) -> Void) {
        guard project != nil, let i = indexByID[id], i < project!.sheets.count else { return }
        change(&project!.sheets[i])
        project!.sheets[i].modified = Sheet.wholeSeconds(Date())
        dirty.insert(id)
        scheduleSave()
        if structural { rebuild() }
    }

    func updateBody(_ id: String, _ text: String) {
        guard sheet(id)?.body != text else { return }
        edit(id) { $0.body = text }
    }

    func setStatus(_ id: String?, _ status: SheetStatus) {
        guard let id else { return }
        edit(id) { $0.status = status }
    }

    func toggleResearchQuestion(_ id: String, _ rq: String) {
        edit(id) { s in
            if let i = s.researchQuestions.firstIndex(of: rq) { s.researchQuestions.remove(at: i) } else { s.researchQuestions.append(rq) }
        }
    }

    func toggleTheme(_ id: String, _ theme: String) {
        edit(id) { s in
            if let i = s.themes.firstIndex(of: theme) { s.themes.remove(at: i) } else { s.themes.append(theme) }
        }
    }

    func newSheet(inChapter chapter: String? = nil) {
        guard project != nil else { return }
        flush()
        let sheet = Sheet(chapter: chapter)
        do {
            try project?.save(sheet)
            rebuild()
            selection = sheet.id
            focusEditorToken += 1
        } catch { fail("Could not create a sheet", error) }
    }

    // MARK: - Placement

    /// Proposes a chapter (or none = inbox). Leaves any old ordered slot behind.
    func setChapter(_ id: String?, to chapterID: String?) {
        guard let id, sheet(id)?.chapter != chapterID else { return }
        if let chapterID {
            place(id, inChapter: chapterID)   // moving to a chapter lands at its end
        } else {
            project?.trunk.unplace(sheetID: id)
            saveTrunk()
            edit(id, structural: true) { $0.chapter = nil }
        }
    }

    /// Moves a placed sheet up or down within its chapter's order.
    func nudge(_ id: String?, by delta: Int) {
        guard let id, case let .placed(chapter, index) = placement(of: id) else { return }
        place(id, inChapter: chapter, at: index + delta)
    }

    /// Puts the sheet into a chapter's manuscript order: at `index`, or at the end.
    func place(_ id: String?, inChapter chapterID: String, at index: Int? = nil) {
        guard let id, project != nil else { return }
        if sheet(id)?.chapter != chapterID { edit(id) { $0.chapter = chapterID } }
        project!.trunk.place(sheetID: id, inChapter: chapterID, at: index)
        saveTrunk()
        rebuild()
    }

    /// Drag and drop: a sheet dropped on another sheet takes that sheet's slot.
    func dropSheet(_ draggedID: String, onto targetID: String) {
        guard draggedID != targetID, sheet(draggedID) != nil, sheet(targetID) != nil else { return }
        switch placement(of: targetID) {
        case let .placed(chapter, index): place(draggedID, inChapter: chapter, at: index)
        case let .proposed(chapter): place(draggedID, inChapter: chapter)
        case .inbox: setChapter(draggedID, to: nil)
        }
    }

    /// A sheet dropped on a chapter heading goes to the end of that chapter.
    func dropSheet(_ draggedID: String, ontoChapter chapterID: String) {
        guard sheet(draggedID) != nil else { return }
        place(draggedID, inChapter: chapterID)
    }

    /// A sheet dropped on the Inbox heading leaves its chapter.
    func dropSheetOntoInbox(_ draggedID: String) {
        guard sheet(draggedID) != nil else { return }
        setChapter(draggedID, to: nil)
    }

    /// Removes the sheet from the chapter's order; it stays proposed there ("loose").
    func unplace(_ id: String?) {
        guard let id, project != nil else { return }
        project!.trunk.unplace(sheetID: id)
        saveTrunk()
        rebuild()
    }

    func moveSheets(inChapter chapterID: String, from: IndexSet, to: Int) {
        guard project != nil, let ci = project!.trunk.chapters.firstIndex(where: { $0.id == chapterID }),
              let placed = outline.chapters.first(where: { $0.chapterID == chapterID })?.placed else { return }
        var order = placed
        order.move(fromOffsets: from, toOffset: to)
        project!.trunk.chapters[ci].order = order
        saveTrunk()
        rebuild()
    }

    // MARK: - Trunk items

    func askNewChapter(assignTo id: String? = nil) {
        prompt = PromptRequest(title: "New chapter", placeholder: "Chapter title") { [self] title in
            guard project != nil else { return }
            let chapterID = project!.trunk.addChapter(title: title)
            saveTrunk()
            rebuild()
            if let id { setChapter(id, to: chapterID) }
        }
    }

    func askNewResearchQuestion(assignTo id: String? = nil) {
        prompt = PromptRequest(title: "New research question", placeholder: "How does … ?") { [self] text in
            guard project != nil, let rq = project!.trunk.addResearchQuestion(text: text) else { return }
            saveTrunk()
            rebuild()
            if let id { toggleResearchQuestion(id, rq) }
        }
    }

    func askNewTheme(assignTo id: String? = nil) {
        prompt = PromptRequest(title: "New theme", placeholder: "Theme name") { [self] name in
            guard project != nil else { return }
            let themeID = project!.trunk.addTheme(name: name)
            saveTrunk()
            rebuild()
            if let id { toggleTheme(id, themeID) }
        }
    }

    // MARK: - Deleting and revealing

    func requestDelete(_ id: String?) { pendingDelete = id }

    /// Moves the sheet's file to the Trash (recoverable) and forgets it.
    func confirmDelete() {
        guard let id = pendingDelete, project != nil else { return }
        pendingDelete = nil
        dirty.remove(id)
        if let name = project!.fileNames[id] {
            do {
                try FileManager.default.trashItem(at: project!.sheetsURL.appendingPathComponent(name), resultingItemURL: nil)
            } catch { fail("Could not move the sheet to the Trash", error); return }
        }
        project!.sheets.removeAll { $0.id == id }
        project!.fileNames[id] = nil
        project!.trunk.unplace(sheetID: id)
        saveTrunk()
        if selection == id { selection = nil }
        rebuild()
    }

    func revealInFinder(_ id: String?) {
        guard let project else { return }
        if let id, let name = project.fileNames[id] {
            NSWorkspace.shared.activateFileViewerSelecting([project.sheetsURL.appendingPathComponent(name)])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([project.root])
        }
    }

    // MARK: - Navigation

    func selectAdjacent(_ delta: Int) {
        let order = visibleOrder
        guard !order.isEmpty else { return }
        guard let current = selection, let i = order.firstIndex(of: current) else { selection = order.first; return }
        selection = order[min(max(i + delta, 0), order.count - 1)]
    }
}
