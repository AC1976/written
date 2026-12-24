import Foundation
import Observation
import WriterCore

/// State of the bibliography library window. The `.bib` file is the record; this only edits it.
@MainActor @Observable
final class LibraryModel {
    enum Target: Equatable { case entry(String), new(SourceKind) }

    @ObservationIgnored weak var store: ProjectStore?
    var draft: SourceDraft?
    var search = ""
    /// Where the user wants to go while the current form has unsaved changes.
    var pending: Target?
    var error: String?
    var confirmingDelete = false
    /// Set when saving would rename a source that sheets already cite.
    var confirmingRename = false
    /// A new source gets a suggested citekey until the user types their own.
    var keyIsSuggested = true

    var existingKeys: Set<String> { Set(store?.bibliography.entries.map(\.key) ?? []) }
    var problems: [String] { draft?.problems(existingKeys: existingKeys) ?? [] }

    func go(to target: Target) {
        if case .entry(let key) = target, key == draft?.originalKey { return }
        if let draft, draft.hasChanges, !(draft.isNew && draft.values.isEmpty) { pending = target; return }
        open(target)
    }

    func open(_ target: Target) {
        pending = nil
        switch target {
        case .new(let kind):
            draft = SourceDraft(new: kind)
            keyIsSuggested = true
        case .entry(let key):
            keyIsSuggested = false
            do {
                draft = SourceDraft(key: key, in: try store?.bibliographyText() ?? "")
                if draft == nil { error = "“\(key)” could not be opened. Is it still in the .bib file?" }
            } catch { self.error = error.localizedDescription }
        }
    }

    func edit(_ change: (inout SourceDraft) -> Void) {
        guard var copy = draft else { return }
        change(&copy)
        if copy.isNew, keyIsSuggested { copy.key = copy.suggestedKey(existing: existingKeys) }
        draft = copy
    }

    /// Save button: asks first when a rename would break cites.
    func save() {
        guard let draft, draft.hasChanges, problems.isEmpty else { return }
        if let old = draft.originalKey, old != draft.key, !(store?.sheets(citing: old).isEmpty ?? true) {
            confirmingRename = true
            return
        }
        write(updatingSheets: false)
    }

    @discardableResult
    func write(updatingSheets: Bool) -> Bool {
        guard let draft, let store else { return false }
        do {
            try store.changeBibliography {
                try BibFile.saving(draft.entryText(), key: draft.key, replacing: draft.originalKey,
                                   expected: draft.originalText, in: $0)
            }
            if updatingSheets, let old = draft.originalKey { store.renameCites(from: old, to: draft.key) }
            open(.entry(draft.key))
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func delete() {
        guard let draft, let key = draft.originalKey, let store else { return }
        do {
            try store.changeBibliography { try BibFile.removing(key, expected: draft.originalText, from: $0) }
            self.draft = nil
        } catch { self.error = error.localizedDescription }
    }

    /// The file was re-read: show what is in it now, unless there is unsaved work.
    func refresh() {
        guard let draft, let key = draft.originalKey, !draft.hasChanges, let store else { return }
        self.draft = (try? store.bibliographyText()).flatMap { SourceDraft(key: key, in: $0) }
    }

    /// On quit or project change: keep valid work, but never rename behind the user's back.
    func saveIfSafe() {
        guard let draft, draft.hasChanges, problems.isEmpty,
              draft.isNew || draft.key == draft.originalKey else { return }
        write(updatingSheets: false)
    }

    func reset() {
        draft = nil
        pending = nil
        search = ""
    }
}
