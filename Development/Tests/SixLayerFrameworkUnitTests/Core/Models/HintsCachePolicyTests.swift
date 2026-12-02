//
//  HintsCachePolicyTests.swift
//  SixLayerFrameworkTests
//
//  #719: both cache policies return the same hints on the async and synchronous (view-init) paths,
//  `.none` reads fresh content, `.inMemory` keeps its cache per registry, and the standard
//  registry is in-memory.
//

import Testing
import Foundation
@testable import SixLayerFramework

@Suite("Hints Cache Policy (#719)")
struct HintsCachePolicyTests {

    private func uniqueEntityName(_ prefix: String) -> String {
        "\(prefix)_\(UUID().uuidString.prefix(8))"
    }

    /// Field hints and one section from the same fixture, so both paths are checked for each.
    private static func fixtureJSON(ocrHint: String) -> [String: Any] {
        let section: [String: Any] = [
            "id": "fuel",
            "title": "Fuel",
            "fields": ["total", "gallons"]
        ]
        return [
            "total": ["ocrHints": [ocrHint]],
            "gallons": ["ocrHints": ["gallons"]],
            "_sections": [section]
        ]
    }

    private func assertFixtureContent(_ result: DataHintsResult, ocrHint: String) {
        #expect(result.fieldHints["total"]?.ocrHints == [ocrHint])
        #expect(result.fieldHints["gallons"]?.ocrHints == ["gallons"])
        #expect(result.sectionLayouts.map(\.id) == ["fuel"])
        #expect(result.sectionLayouts.first?.fieldIds == ["total", "gallons"])
    }

    // MARK: - Both policies return the same content

    /// BUSINESS PURPOSE: Either cache policy gives the same hints on the async path (#719)
    /// TESTING SCOPE: Field hints and sections from one fixture via `loadHintsResult`
    @Test(arguments: [DataHintsCachePolicy.none, DataHintsCachePolicy.inMemory])
    func bothPoliciesLoadFieldHintsAndSectionsAsync(policy: DataHintsCachePolicy) async throws {
        let folder = try HintsTestFixtures.makeHintsFolder()
        defer { HintsTestFixtures.removeRoot(ofHintsFolder: folder) }
        let name = uniqueEntityName("Hints719Async")
        try HintsTestFixtures.writeHints(Self.fixtureJSON(ocrHint: "total"), named: name, in: folder)
        let registry = DataHintsRegistry(
            loader: FileBasedDataHintsLoader(searchDirectories: [folder]),
            cachePolicy: policy
        )

        assertFixtureContent(await registry.loadHintsResult(for: name), ocrHint: "total")
    }

    /// BUSINESS PURPOSE: Either cache policy gives the same hints on the synchronous view-init path (#719)
    /// TESTING SCOPE: `loadHintsResultSynchronously` returns field hints and sections without awaiting
    @Test(arguments: [DataHintsCachePolicy.none, DataHintsCachePolicy.inMemory])
    func bothPoliciesLoadFieldHintsAndSectionsSynchronously(policy: DataHintsCachePolicy) throws {
        let folder = try HintsTestFixtures.makeHintsFolder()
        defer { HintsTestFixtures.removeRoot(ofHintsFolder: folder) }
        let name = uniqueEntityName("Hints719Sync")
        try HintsTestFixtures.writeHints(Self.fixtureJSON(ocrHint: "total"), named: name, in: folder)
        let registry = DataHintsRegistry(
            loader: FileBasedDataHintsLoader(searchDirectories: [folder]),
            cachePolicy: policy
        )

        assertFixtureContent(registry.loadHintsResultSynchronously(for: name), ocrHint: "total")
    }

    // MARK: - .none reads fresh content

    /// BUSINESS PURPOSE: With `.none`, an edited hints file is seen on the next async load (#719)
    /// TESTING SCOPE: No retained state between loads of the same registry
    /// METHODOLOGY: Load, rewrite the file, load again; the second load must return the new content
    @Test func noneRegistryReadsFreshContentAfterFileChangeAsync() async throws {
        let folder = try HintsTestFixtures.makeHintsFolder()
        defer { HintsTestFixtures.removeRoot(ofHintsFolder: folder) }
        let name = uniqueEntityName("Hints719FreshAsync")
        try HintsTestFixtures.writeHints(["total": ["ocrHints": ["old"]]], named: name, in: folder)
        let registry = DataHintsRegistry(
            loader: FileBasedDataHintsLoader(searchDirectories: [folder]),
            cachePolicy: .none
        )

        #expect(await registry.loadHintsResult(for: name).fieldHints["total"]?.ocrHints == ["old"])

        try HintsTestFixtures.writeHints(["total": ["ocrHints": ["new"]]], named: name, in: folder)

        #expect(await registry.loadHintsResult(for: name).fieldHints["total"]?.ocrHints == ["new"])
    }

    /// BUSINESS PURPOSE: With `.none`, the synchronous view path also sees an edited file (#719)
    /// TESTING SCOPE: The view-init read calls the loader each time; it does not reuse an earlier result
    @Test func noneRegistryReadsFreshContentAfterFileChangeSynchronously() throws {
        let folder = try HintsTestFixtures.makeHintsFolder()
        defer { HintsTestFixtures.removeRoot(ofHintsFolder: folder) }
        let name = uniqueEntityName("Hints719FreshSync")
        try HintsTestFixtures.writeHints(["total": ["ocrHints": ["old"]]], named: name, in: folder)
        let registry = DataHintsRegistry(
            loader: FileBasedDataHintsLoader(searchDirectories: [folder]),
            cachePolicy: .none
        )

        #expect(registry.loadHintsResultSynchronously(for: name).fieldHints["total"]?.ocrHints == ["old"])

        try HintsTestFixtures.writeHints(["total": ["ocrHints": ["new"]]], named: name, in: folder)

        #expect(registry.loadHintsResultSynchronously(for: name).fieldHints["total"]?.ocrHints == ["new"])
    }

    // MARK: - .inMemory keeps its first read

    /// BUSINESS PURPOSE: `.inMemory` keeps the first async result, so repeated loads do not re-read disk (#719)
    /// TESTING SCOPE: Shows the policies differ in behavior, so the `.none` freshness test is not vacuous
    @Test func inMemoryRegistryKeepsFirstAsyncReadAfterFileChange() async throws {
        let folder = try HintsTestFixtures.makeHintsFolder()
        defer { HintsTestFixtures.removeRoot(ofHintsFolder: folder) }
        let name = uniqueEntityName("Hints719KeepAsync")
        try HintsTestFixtures.writeHints(["total": ["ocrHints": ["old"]]], named: name, in: folder)
        let registry = DataHintsRegistry(
            loader: FileBasedDataHintsLoader(searchDirectories: [folder]),
            cachePolicy: .inMemory
        )

        #expect(await registry.loadHintsResult(for: name).fieldHints["total"]?.ocrHints == ["old"])

        try HintsTestFixtures.writeHints(["total": ["ocrHints": ["new"]]], named: name, in: folder)

        #expect(await registry.loadHintsResult(for: name).fieldHints["total"]?.ocrHints == ["old"])
    }

    /// BUSINESS PURPOSE: `.inMemory` keeps the first synchronous result for the view-init path (#719)
    /// TESTING SCOPE: The synchronous read populates the registry's cache and later reads reuse it
    @Test func inMemoryRegistryKeepsFirstSynchronousReadAfterFileChange() throws {
        let folder = try HintsTestFixtures.makeHintsFolder()
        defer { HintsTestFixtures.removeRoot(ofHintsFolder: folder) }
        let name = uniqueEntityName("Hints719KeepSync")
        try HintsTestFixtures.writeHints(["total": ["ocrHints": ["old"]]], named: name, in: folder)
        let registry = DataHintsRegistry(
            loader: FileBasedDataHintsLoader(searchDirectories: [folder]),
            cachePolicy: .inMemory
        )

        #expect(registry.loadHintsResultSynchronously(for: name).fieldHints["total"]?.ocrHints == ["old"])

        try HintsTestFixtures.writeHints(["total": ["ocrHints": ["new"]]], named: name, in: folder)

        #expect(registry.loadHintsResultSynchronously(for: name).fieldHints["total"]?.ocrHints == ["old"])
    }

    // MARK: - .inMemory isolation on the synchronous path

    /// BUSINESS PURPOSE: A synchronously cached entry in one `.inMemory` registry is never served to another (#719)
    /// TESTING SCOPE: Same model name in two folders; registry A populates its cache on the view-init path; B must read its own folder
    @Test func inMemoryRegistrySynchronousCacheIsScopedToItsLoader() throws {
        let folderA = try HintsTestFixtures.makeHintsFolder()
        let folderB = try HintsTestFixtures.makeHintsFolder()
        defer {
            HintsTestFixtures.removeRoot(ofHintsFolder: folderA)
            HintsTestFixtures.removeRoot(ofHintsFolder: folderB)
        }
        let name = uniqueEntityName("Hints719IsoSync")
        try HintsTestFixtures.writeHints(["total": ["ocrHints": ["from-a"]]], named: name, in: folderA)
        try HintsTestFixtures.writeHints(["total": ["ocrHints": ["from-b"]]], named: name, in: folderB)

        let registryA = DataHintsRegistry(
            loader: FileBasedDataHintsLoader(searchDirectories: [folderA]),
            cachePolicy: .inMemory
        )
        let registryB = DataHintsRegistry(
            loader: FileBasedDataHintsLoader(searchDirectories: [folderB]),
            cachePolicy: .inMemory
        )

        #expect(registryA.loadHintsResultSynchronously(for: name).fieldHints["total"]?.ocrHints == ["from-a"])
        #expect(registryB.loadHintsResultSynchronously(for: name).fieldHints["total"]?.ocrHints == ["from-b"])
    }

    // MARK: - Production registry

    /// BUSINESS PURPOSE: The production registry keeps its own in-memory cache (#719)
    /// TESTING SCOPE: `DataHintsRegistry.standard` is configured with `.inMemory`
    @Test func standardRegistryUsesInMemoryPolicy() {
        #expect(DataHintsRegistry.standard.cachePolicy == .inMemory)
    }
}
