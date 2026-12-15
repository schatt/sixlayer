//
//  HintsTestFixtures.swift
//  SixLayerFrameworkTests
//
//  Temp-folder `.hints` fixtures shared by unit tests (#715).
//  Fixtures live under the system temporary directory, never under the user's Documents folder.
//

import Foundation
@testable import SixLayerFramework

/// FileManager whose Documents directory is a test-owned folder, so tests never touch the real ~/Documents.
final class FakeDocumentsFileManager: FileManager, @unchecked Sendable {
    private let documentsURL: URL

    init(documentsURL: URL) {
        self.documentsURL = documentsURL
        super.init()
    }

    override func urls(for directory: FileManager.SearchPathDirectory, in domainMask: FileManager.SearchPathDomainMask) -> [URL] {
        directory == .documentDirectory ? [documentsURL] : super.urls(for: directory, in: domainMask)
    }
}

enum HintsTestFixtures {

    /// Creates a fresh `<tmp>/hints-fixture-<uuid>/Hints/` folder. Remove it with `removeRoot(ofHintsFolder:)`.
    static func makeHintsFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("hints-fixture-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("Hints", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Writes `{name}.hints` into `folder`.
    static func writeHints(_ json: [String: Any], named name: String, in folder: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: json, options: .prettyPrinted)
        try data.write(to: folder.appendingPathComponent("\(name).hints"), options: .atomic)
    }

    /// Writes `{modelName}_{uuid8}.hints` into a fresh fixture folder.
    /// Returns the file URL and the unique model name to pass to loaders.
    static func writeHintsFile(modelName: String, json: [String: Any]) throws -> (fileURL: URL, uniqueModelName: String) {
        let hintsFolder = try makeHintsFolder()
        let uniqueModelName = "\(modelName)_\(UUID().uuidString.prefix(8))"
        try writeHints(json, named: uniqueModelName, in: hintsFolder)
        return (hintsFolder.appendingPathComponent("\(uniqueModelName).hints"), uniqueModelName)
    }

    /// Fresh fixture folder holding `{modelName}.hints` with one fully declarative `title` string field,
    /// enough for the type-only form path (hints alone describe the model).
    static func makeFullyDeclarativeHintsFolder(modelName: String) throws -> URL {
        let folder = try makeHintsFolder()
        try writeHints(
            ["title": ["fieldType": "string", "isOptional": false]],
            named: modelName,
            in: folder
        )
        return folder
    }

    /// Loader that searches only the fixture's own `Hints/` folder.
    static func loader(for fileURL: URL) -> FileBasedDataHintsLoader {
        FileBasedDataHintsLoader(searchDirectories: [fileURL.deletingLastPathComponent()])
    }

    /// Removes the whole fixture root that contains `hintsFolder` (`<tmp>/hints-fixture-<uuid>/`).
    static func removeRoot(ofHintsFolder hintsFolder: URL) {
        try? FileManager.default.removeItem(at: hintsFolder.deletingLastPathComponent())
    }

    /// Removes the fixture root for a file returned by `writeHintsFile`.
    static func cleanup(_ fileURL: URL) {
        removeRoot(ofHintsFolder: fileURL.deletingLastPathComponent())
    }
}
