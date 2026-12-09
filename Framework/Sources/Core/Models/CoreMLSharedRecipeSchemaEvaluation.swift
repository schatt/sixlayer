//
//  CoreMLSharedRecipeSchemaEvaluation.swift
//  SixLayerFramework
//
//  #792 evaluation artifact: adoption gate and design constraints for a future
//  shared Codable CoreML recipe schema. Does not ship Codable recipe types or
//  a loader — on-disk manifests remain client-owned until adoption is justified.
//
//  Deliberately incorrect stub for TDD red (#792); corrected in green.
//

import Foundation

/// Evaluation outcome and constraints for a shared Codable CoreML recipe schema.
public enum CoreMLSharedRecipeSchemaEvaluation: Sendable {

    /// Minimum independent clients that must need wire-compatible persisted
    /// recipes before SixLayer should own a shared schema.
    public static let minimumCompatiblePersistenceClientCount = 2

    /// Current product recommendation from the #792 evaluation inventory.
    public static let currentAdoptionRecommendation: AdoptionRecommendation =
        .deferUntilMultipleClientsNeedCompatiblePersistence

    public enum AdoptionRecommendation: String, Sendable, Equatable {
        case deferUntilMultipleClientsNeedCompatiblePersistence
        case shipSharedSchema
    }

    public enum UnknownIdentifierPolicy: String, Sendable, Equatable {
        case failClosed
        case skipUnknown
    }

    /// WRONG for red: treat a single client as enough justification.
    public static func isSharedSchemaJustified(
        clientsNeedingCompatiblePersistence: Int
    ) -> Bool {
        clientsNeedingCompatiblePersistence >= 1
    }

    /// WRONG for red: skip unknowns instead of failing closed.
    public static let unknownKindPolicy: UnknownIdentifierPolicy = .skipUnknown

    /// WRONG for red: skip unknowns instead of failing closed.
    public static let unknownArtifactTypePolicy: UnknownIdentifierPolicy = .skipUnknown

    public enum PersistableSupplyProbe: String, Sendable, Equatable {
        case modelURL
        case inMemoryModel
        case runner
    }

    /// WRONG for red: claim every supply can be persisted.
    public static func canPersistSupply(_ supply: PersistableSupplyProbe) -> Bool {
        true
    }

    /// WRONG for red: accept any non-negative version.
    public static func acceptsSchemaVersion(
        fileVersion: Int,
        readerSupports: ClosedRange<Int>
    ) -> Bool {
        fileVersion >= 0
    }

    /// WRONG for red: never require migration.
    public static func requiresExplicitMigration(from: Int, to: Int) -> Bool {
        false
    }

    public enum ModelPathError: Error, Equatable, Sendable {
        case emptyPath
        case absolutePathNotAllowed
        case escapedRecipeRoot
    }

    /// WRONG for red: resolve with URL appending and allow escapes / absolute paths.
    public static func resolveModelURL(
        relativePath: String,
        recipeBaseDirectory: URL
    ) throws -> URL {
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            throw ModelPathError.emptyPath
        }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed)
        }
        return recipeBaseDirectory.appendingPathComponent(trimmed)
    }
}
