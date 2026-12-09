//
//  CoreMLSharedRecipeSchema792Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Evaluation gates and design constraints for a shared Codable CoreML recipe
//  schema (#792). Locks adopt-vs-defer and the rules any future schema must obey.
//

import Foundation
import Testing
@testable import SixLayerFramework

@Suite("CoreML shared recipe schema evaluation (#792)")
struct CoreMLSharedRecipeSchema792Tests {

    @Test func sharedSchemaStaysDeferredUntilMultipleClientsNeedCompatiblePersistence() {
        #expect(
            CoreMLSharedRecipeSchemaEvaluation.minimumCompatiblePersistenceClientCount == 2
        )
        #expect(
            CoreMLSharedRecipeSchemaEvaluation.isSharedSchemaJustified(
                clientsNeedingCompatiblePersistence: 0
            ) == false
        )
        #expect(
            CoreMLSharedRecipeSchemaEvaluation.isSharedSchemaJustified(
                clientsNeedingCompatiblePersistence: 1
            ) == false
        )
        #expect(
            CoreMLSharedRecipeSchemaEvaluation.isSharedSchemaJustified(
                clientsNeedingCompatiblePersistence: 2
            ) == true
        )
        #expect(
            CoreMLSharedRecipeSchemaEvaluation.currentAdoptionRecommendation
                == .deferUntilMultipleClientsNeedCompatiblePersistence
        )
    }

    @Test func unknownKindsAndArtifactTypesFailClosed() {
        #expect(
            CoreMLSharedRecipeSchemaEvaluation.unknownKindPolicy == .failClosed
        )
        #expect(
            CoreMLSharedRecipeSchemaEvaluation.unknownArtifactTypePolicy == .failClosed
        )
    }

    @Test func onlyModelURLSuppliesArePersistableInASharedSchema() {
        #expect(
            CoreMLSharedRecipeSchemaEvaluation.canPersistSupply(.modelURL) == true
        )
        #expect(
            CoreMLSharedRecipeSchemaEvaluation.canPersistSupply(.inMemoryModel) == false
        )
        #expect(
            CoreMLSharedRecipeSchemaEvaluation.canPersistSupply(.runner) == false
        )
    }

    @Test func schemaVersionsOutsideReaderSupportAreRejected() {
        let supported: ClosedRange<Int> = 1...1
        #expect(
            CoreMLSharedRecipeSchemaEvaluation.acceptsSchemaVersion(
                fileVersion: 1,
                readerSupports: supported
            )
        )
        #expect(
            !CoreMLSharedRecipeSchemaEvaluation.acceptsSchemaVersion(
                fileVersion: 2,
                readerSupports: supported
            )
        )
        #expect(
            !CoreMLSharedRecipeSchemaEvaluation.acceptsSchemaVersion(
                fileVersion: 0,
                readerSupports: supported
            )
        )
    }

    @Test func versionChangesRequireExplicitMigration() {
        #expect(
            CoreMLSharedRecipeSchemaEvaluation.requiresExplicitMigration(from: 1, to: 2)
        )
        #expect(
            !CoreMLSharedRecipeSchemaEvaluation.requiresExplicitMigration(from: 1, to: 1)
        )
    }

    @Test func modelPathsMustStayRelativeAndContainedUnderRecipeBase() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("sixlayer-792-recipe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let models = base.appendingPathComponent("models", isDirectory: true)
        try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)

        let resolved = try CoreMLSharedRecipeSchemaEvaluation.resolveModelURL(
            relativePath: "models/reader.mlmodelc",
            recipeBaseDirectory: base
        )
        #expect(resolved.standardizedFileURL.path.hasPrefix(base.standardizedFileURL.path))
        #expect(resolved.lastPathComponent == "reader.mlmodelc")

        #expect(throws: CoreMLSharedRecipeSchemaEvaluation.ModelPathError.emptyPath) {
            try CoreMLSharedRecipeSchemaEvaluation.resolveModelURL(
                relativePath: "  ",
                recipeBaseDirectory: base
            )
        }
        #expect(throws: CoreMLSharedRecipeSchemaEvaluation.ModelPathError.absolutePathNotAllowed) {
            try CoreMLSharedRecipeSchemaEvaluation.resolveModelURL(
                relativePath: "/tmp/evil.mlmodelc",
                recipeBaseDirectory: base
            )
        }
        #expect(throws: CoreMLSharedRecipeSchemaEvaluation.ModelPathError.escapedRecipeRoot) {
            try CoreMLSharedRecipeSchemaEvaluation.resolveModelURL(
                relativePath: "../outside.mlmodelc",
                recipeBaseDirectory: base
            )
        }
        #expect(throws: CoreMLSharedRecipeSchemaEvaluation.ModelPathError.escapedRecipeRoot) {
            try CoreMLSharedRecipeSchemaEvaluation.resolveModelURL(
                relativePath: "models/../../outside.mlmodelc",
                recipeBaseDirectory: base
            )
        }
    }
}
