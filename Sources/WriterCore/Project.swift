import Foundation
import Yams

/// A project folder on disk:
///
///     MyPhD.writer/
///       trunk.yaml
///       refs.bib
///       sheets/*.md
public struct Project: Sendable {
    public struct LoadIssue: Equatable, Sendable {
        public var file: String
        public var message: String
    }

    public var root: URL
    public var trunk: Trunk
    public var sheets: [Sheet]
    /// Files that could not be read or parsed. Never silently dropped or overwritten.
    public var loadIssues: [LoadIssue]
    /// Sheet ID -> file name inside `sheets/`, so saves keep the user's file names.
    public var fileNames: [String: String]

    public static let trunkFileName = "trunk.yaml"
    public static let sheetsDirectoryName = "sheets"

    public var trunkURL: URL { root.appendingPathComponent(Project.trunkFileName) }
    public var sheetsURL: URL { root.appendingPathComponent(Project.sheetsDirectoryName, isDirectory: true) }

    public static let defaultBibliographyName = "refs.bib"

    /// Where the bibliography lives: the trunk's `bibliography` path, else `refs.bib` in the project folder.
    public var bibliographyURL: URL {
        guard let path = trunk.bibliography, !path.isEmpty else {
            return root.appendingPathComponent(Project.defaultBibliographyName)
        }
        let expanded = (path as NSString).expandingTildeInPath
        return expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : root.appendingPathComponent(expanded)
    }

    /// The path to store in the trunk for a chosen file: relative when it sits inside the project.
    public func storedBibliographyPath(for url: URL) -> String {
        let base = root.standardizedFileURL.path + "/"
        let path = url.standardizedFileURL.path
        return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path
    }

    public var outline: Outline { Outline.reconcile(trunk: trunk, sheets: sheets) }

    public static func create(at root: URL) throws -> Project {
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent(sheetsDirectoryName, isDirectory: true),
                               withIntermediateDirectories: true)
        let project = Project(root: root, trunk: Trunk(), sheets: [], loadIssues: [], fileNames: [:])
        try project.saveTrunk()
        return project
    }

    public static func load(from root: URL) throws -> Project {
        let fm = FileManager.default
        var issues: [LoadIssue] = []

        var trunk = Trunk()
        let trunkURL = root.appendingPathComponent(trunkFileName)
        if fm.fileExists(atPath: trunkURL.path) {
            let text = try String(contentsOf: trunkURL, encoding: .utf8)
            trunk = try YAMLDecoder().decode(Trunk.self, from: text)
        }

        var sheets: [Sheet] = []
        var fileNames: [String: String] = [:]
        let dir = root.appendingPathComponent(sheetsDirectoryName, isDirectory: true)
        let files = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        for name in files.sorted() where name.hasSuffix(".md") && !name.hasPrefix(".") {
            do {
                let text = try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
                let sheet = try Sheet(markdown: text)
                sheets.append(sheet)
                fileNames[sheet.id] = fileNames[sheet.id] ?? name
            } catch {
                issues.append(LoadIssue(file: name, message: String(describing: error)))
            }
        }
        return Project(root: root, trunk: trunk, sheets: sheets, loadIssues: issues, fileNames: fileNames)
    }

    public func saveTrunk() throws {
        let yaml = try YAMLEncoder().encode(trunk)
        try yaml.write(to: trunkURL, atomically: true, encoding: .utf8)
    }

    /// Writes a sheet, keeping its existing file name when it has one.
    @discardableResult
    public mutating func save(_ sheet: Sheet) throws -> String {
        let fm = FileManager.default
        try fm.createDirectory(at: sheetsURL, withIntermediateDirectories: true)
        let name = fileNames[sheet.id] ?? uniqueFileName(for: sheet)
        try sheet.markdown().write(to: sheetsURL.appendingPathComponent(name), atomically: true, encoding: .utf8)
        fileNames[sheet.id] = name
        if let i = sheets.firstIndex(where: { $0.id == sheet.id }) { sheets[i] = sheet } else { sheets.append(sheet) }
        return name
    }

    private func uniqueFileName(for sheet: Sheet) -> String {
        let day = String(DateCoding.format(sheet.created).prefix(10))
        let base = "\(day)-\(sheet.id.replacingOccurrences(of: "sheet-", with: "").prefix(8))"
        var name = "\(base).md"
        var n = 2
        while FileManager.default.fileExists(atPath: sheetsURL.appendingPathComponent(name).path) {
            name = "\(base)-\(n).md"
            n += 1
        }
        return name
    }
}
