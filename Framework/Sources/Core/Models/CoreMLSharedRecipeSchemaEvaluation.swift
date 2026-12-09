//
//  CoreMLSharedRecipeSchemaEvaluation.swift
//  SixLayerFramework
//
//  #792 evaluation artifact: adoption gate and design constraints for a future
//  shared Codable CoreML recipe schema. Does not ship Codable recipe types or
//  a loader — on-disk manifests remain client-owned until adoption is justified.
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

    /// Shared schema is justified only when multiple clients need compatible persistence.
    public static func isSharedSchemaJustified(
        clientsNeedingCompatiblePersistence: Int
    ) -> Bool {
        clientsNeedingCompatiblePersistence >= minimumCompatiblePersistenceClientCount
    }

    /// Match runtime fail-closed behavior for unknown model kinds.
    public static let unknownKindPolicy: UnknownIdentifierPolicy = .failClosed

    /// Match runtime fail-closed behavior for unknown artifact types.
    public static let unknownArtifactTypePolicy: UnknownIdentifierPolicy = .failClosed

    public enum PersistableSupplyProbe: String, Sendable, Equatable {
        case modelURL
        case inMemoryModel
        case runner
    }

    /// Runners and in-memory `MLModel` values cannot appear in a shared on-disk schema.
    public static func canPersistSupply(_ supply: PersistableSupplyProbe) -> Bool {
        supply == .modelURL
    }

    /// Readers reject schema versions outside the supported range.
    public static func acceptsSchemaVersion(
        fileVersion: Int,
        readerSupports: ClosedRange<Int>
    ) -> Bool {
        readerSupports.contains(fileVersion)
    }

    /// Crossing schema versions requires an explicit migration path (no silent reinterpretation).
    public static func requiresExplicitMigration(from: Int, to: Int) -> Bool {
        from != to
    }

    public enum ModelPathError: Error, Equatable, Sendable {
        case emptyPath
        case absolutePathNotAllowed
        case escapedRecipeRoot
    }

    /// Resolve a recipe-relative model path; reject absolute paths and `..` escapes.
    public static func resolveModelURL(
        relativePath: String,
        recipeBaseDirectory: URL
    ) throws -> URL {
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ModelPathError.emptyPath
        }
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            throw ModelPathError.absolutePathNotAllowed
        }

        let base = recipeBaseDirectory.standardizedFileURL
        let candidate = base.appendingPathComponent(trimmed).standardizedFileURL
        guard isPath(candidate.path, containedUnder: base.path) else {
            throw ModelPathError.escapedRecipeRoot
        }
        return candidate
    }

    private static func isPath(_ candidatePath: String, containedUnder basePath: String) -> Bool {
        if candidatePath == basePath {
            return true
        }
        let prefix = basePath.hasSuffix("/") ? basePath : basePath + "/"
        return candidatePath.hasPrefix(prefix)
    }
}
