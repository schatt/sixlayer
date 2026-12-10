//
//  CoreMLSharedRecipeSchemaEvaluation.swift
//  SixLayerFramework
//
//  Shared helpers and policy constants for the Codable CoreML recipe schema (#792).
//  Path containment is used by ``CoreMLSharedRecipeSchema.makeSequence``.
//

import Foundation

/// Policy constants and path-security helpers for the shared Codable recipe schema.
public enum CoreMLSharedRecipeSchemaEvaluation: Sendable {

    /// Historical gate used while the schema was under evaluation; the schema is now shipped.
    public static let minimumCompatiblePersistenceClientCount = 2

    /// Product posture after #792 create/ship: shared schema v1 is available.
    public static let currentAdoptionRecommendation: AdoptionRecommendation = .shipSharedSchema

    public enum AdoptionRecommendation: String, Sendable, Equatable {
        case deferUntilMultipleClientsNeedCompatiblePersistence
        case shipSharedSchema
    }

    public enum UnknownIdentifierPolicy: String, Sendable, Equatable {
        case failClosed
        case skipUnknown
    }

    public static func isSharedSchemaJustified(
        clientsNeedingCompatiblePersistence: Int
    ) -> Bool {
        clientsNeedingCompatiblePersistence >= minimumCompatiblePersistenceClientCount
    }

    public static let unknownKindPolicy: UnknownIdentifierPolicy = .failClosed
    public static let unknownArtifactTypePolicy: UnknownIdentifierPolicy = .failClosed

    public enum PersistableSupplyProbe: String, Sendable, Equatable {
        case modelURL
        case inMemoryModel
        case runner
    }

    public static func canPersistSupply(_ supply: PersistableSupplyProbe) -> Bool {
        supply == .modelURL
    }

    public static func acceptsSchemaVersion(
        fileVersion: Int,
        readerSupports: ClosedRange<Int>
    ) -> Bool {
        readerSupports.contains(fileVersion)
    }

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
