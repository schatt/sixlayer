//
//  PresentationProfilesCatalogTests.swift
//  SixLayerFrameworkUnitTests
//
//  Tests for Hints/PresentationProfiles.hints loading (GitHub #277).
//

import Foundation
import Testing
#if canImport(SwiftUI)
import SwiftUI
#endif
@testable import SixLayerFramework

@Suite("Presentation profiles catalog")
struct PresentationProfilesCatalogTests {

    private func tempBundleWithProfiles(_ json: [String: Any]) throws -> (bundle: Bundle, tearDown: () -> Void) {
        let hintsFolder = try HintsTestFixtures.makeHintsFolder()
        try HintsTestFixtures.writeHints(json, named: "PresentationProfiles", in: hintsFolder)
        guard let bundle = Bundle(path: hintsFolder.deletingLastPathComponent().path) else {
            HintsTestFixtures.removeRoot(ofHintsFolder: hintsFolder)
            throw NSError(domain: "PresentationProfilesCatalogTests", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Bundle(path:) failed"
            ])
        }
        let tearDown: () -> Void = { HintsTestFixtures.removeRoot(ofHintsFolder: hintsFolder) }
        return (bundle, tearDown)
    }

    @Test func loadsKnownProfile() throws {
        let json: [String: Any] = [
            "profiles": [
                "vehicleCards": [
                    "_dataType": "collection",
                    "_presentationPreference": "cards",
                    "_complexity": "moderate",
                    "_context": "browse",
                    "_customPreferences": ["k": "v"]
                ] as [String: Any]
            ] as [String: Any]
        ]
        let (bundle, tearDown) = try tempBundleWithProfiles(json)
        defer { tearDown() }

        let catalog = PresentationProfilesCatalog()
        let hints = catalog.presentationHints(forProfileID: "vehicleCards", bundle: bundle)

        #expect(hints.dataType == .collection)
        #expect(hints.presentationPreference == .cards)
        #expect(hints.complexity == .moderate)
        #expect(hints.context == .browse)
        #expect(hints.customPreferences["k"] == "v")
        #expect(hints.fieldHints.isEmpty)
    }

    @Test func unknownProfileReturnsDefaults() throws {
        let json: [String: Any] = [
            "profiles": [
                "onlyProfile": [
                    "_presentationPreference": "list"
                ] as [String: Any]
            ] as [String: Any]
        ]
        let (bundle, tearDown) = try tempBundleWithProfiles(json)
        defer { tearDown() }

        let catalog = PresentationProfilesCatalog()
        let hints = catalog.presentationHints(forProfileID: "doesNotExist", bundle: bundle)

        #expect(hints.presentationPreference == .automatic)
        #expect(hints.dataType == .generic)
    }

    @Test func presentationHintsInitUsesCatalog() throws {
        let json: [String: Any] = [
            "profiles": [
                "p": [
                    "_presentationPreference": "grid",
                    "_complexity": "veryComplex"
                ] as [String: Any]
            ] as [String: Any]
        ]
        let (bundle, tearDown) = try tempBundleWithProfiles(json)
        defer { tearDown() }

        let catalog = PresentationProfilesCatalog()
        let hints = PresentationHints(presentationProfileID: "p", bundle: bundle, catalog: catalog)
        #expect(hints.presentationPreference == .grid)
        #expect(hints.complexity == .veryComplex)
    }

    @Test func missingProfilesKeyYieldsEmptyCatalog() throws {
        let json: [String: Any] = ["notProfiles": [:] as [String: Any]]
        let (bundle, tearDown) = try tempBundleWithProfiles(json)
        defer { tearDown() }

        let catalog = PresentationProfilesCatalog()
        let hints = catalog.presentationHints(forProfileID: "any", bundle: bundle)
        #expect(hints.presentationPreference == .automatic)
    }

    @Test func resetCacheAllowsReload() throws {
        let hintsFolder = try HintsTestFixtures.makeHintsFolder()
        defer { HintsTestFixtures.removeRoot(ofHintsFolder: hintsFolder) }

        let json1: [String: Any] = [
            "profiles": ["a": ["_presentationPreference": "list"] as [String: Any]] as [String: Any]
        ]
        try HintsTestFixtures.writeHints(json1, named: "PresentationProfiles", in: hintsFolder)
        guard let bundle = Bundle(path: hintsFolder.deletingLastPathComponent().path) else {
            Issue.record("Bundle(path:) failed")
            return
        }

        let catalog = PresentationProfilesCatalog()
        #expect(catalog.presentationHints(forProfileID: "a", bundle: bundle).presentationPreference == .list)

        let json2: [String: Any] = [
            "profiles": ["a": ["_presentationPreference": "cards"] as [String: Any]] as [String: Any]
        ]
        try HintsTestFixtures.writeHints(json2, named: "PresentationProfiles", in: hintsFolder)
        catalog.resetCache(bundle: bundle)
        #expect(catalog.presentationHints(forProfileID: "a", bundle: bundle).presentationPreference == .cards)
    }
}
