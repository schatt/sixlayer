//
//  CoreMLSharedRecipeSchema.swift
//  SixLayerFramework
//
//  Shared Codable CoreML recipe schema (#792).
//  Deliberately incorrect stub for TDD red; corrected in green.
//

import Foundation

public struct CoreMLSharedRecipeInput: Codable, Equatable, Sendable {
    public var stepID: String
    public var type: String

    public init(stepID: String, type: String) {
        self.stepID = stepID
        self.type = type
    }
}

public enum CoreMLSharedRecipeOutputRole: Codable, Equatable, Sendable {
    case feedForward
    case decodeSlot(String)
    case ocrResultMerge
}

public enum CoreMLSharedRecipeIncompleteAction: Codable, Equatable, Sendable {
    case fail
    case none
    case fillFromMode(String)
}

public struct CoreMLSharedRecipeStep: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var modelRelativePath: String
    public var kind: String
    public var outputType: String
    public var inputs: [CoreMLSharedRecipeInput]
    public var outputRole: CoreMLSharedRecipeOutputRole

    public init(
        id: String,
        name: String,
        modelRelativePath: String,
        kind: String,
        outputType: String,
        inputs: [CoreMLSharedRecipeInput] = [],
        outputRole: CoreMLSharedRecipeOutputRole
    ) {
        self.id = id
        self.name = name
        self.modelRelativePath = modelRelativePath
        self.kind = kind
        self.outputType = outputType
        self.inputs = inputs
        self.outputRole = outputRole
    }
}

public struct CoreMLSharedRecipeManifest: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var artifactTypes: [String]
    public var whenIncomplete: CoreMLSharedRecipeIncompleteAction
    public var steps: [CoreMLSharedRecipeStep]

    public init(
        schemaVersion: Int,
        artifactTypes: [String] = [],
        whenIncomplete: CoreMLSharedRecipeIncompleteAction = .fail,
        steps: [CoreMLSharedRecipeStep]
    ) {
        self.schemaVersion = schemaVersion
        self.artifactTypes = artifactTypes
        self.whenIncomplete = whenIncomplete
        self.steps = steps
    }
}

public enum CoreMLSharedRecipeSchemaError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case unknownKind(String)
    case unknownArtifactType(String)
    case modelPath(CoreMLSharedRecipeSchemaEvaluation.ModelPathError)
    case invalidFillMode(String)
    case emptySteps
}

public enum CoreMLSharedRecipeSchema: Sendable {
    /// WRONG for red: pretend current is 0.
    public static let currentSchemaVersion = 0

    /// WRONG for red: accept anything non-negative via decode path.
    public static let supportedSchemaVersions: ClosedRange<Int> = 0...99

    public static func encode(_ manifest: CoreMLSharedRecipeManifest) throws -> Data {
        try JSONEncoder().encode(manifest)
    }

    /// WRONG for red: decode without version gate.
    public static func decode(_ data: Data) throws -> CoreMLSharedRecipeManifest {
        try JSONDecoder().decode(CoreMLSharedRecipeManifest.self, from: data)
    }

    /// WRONG for red: always return input.
    public static func migrate(
        _ manifest: CoreMLSharedRecipeManifest,
        to version: Int
    ) throws -> CoreMLSharedRecipeManifest {
        manifest
    }

    public static func requiresExplicitMigration(from: Int, to: Int) -> Bool {
        false
    }

    /// WRONG for red: no kind/type/path validation; absolute paths allowed.
    public static func makeSequence(
        from manifest: CoreMLSharedRecipeManifest,
        recipeBaseDirectory: URL,
        modelAdapters: CoreMLStepModelAdapterRegistry = .shared
    ) throws -> CoreMLStepSequence {
        let steps = try manifest.steps.map { step -> CoreMLStep in
            let url: URL
            let trimmed = step.modelRelativePath.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("/") {
                url = URL(fileURLWithPath: trimmed)
            } else {
                url = recipeBaseDirectory.appendingPathComponent(trimmed)
            }
            return CoreMLStep(
                id: step.id,
                name: step.name,
                supply: .url(url),
                kind: CoreMLStepKindID(rawValue: step.kind),
                outputType: CoreMLArtifactTypeID(rawValue: step.outputType),
                inputs: step.inputs.map {
                    CoreMLStepInputReference($0.stepID, type: CoreMLArtifactTypeID(rawValue: $0.type))
                },
                outputRole: mapRole(step.outputRole)
            )
        }
        return CoreMLStepSequence(
            steps: steps,
            artifactTypes: Set(manifest.artifactTypes.map { CoreMLArtifactTypeID(rawValue: $0) }),
            whenIncomplete: .fail
        )
    }

    private static func mapRole(_ role: CoreMLSharedRecipeOutputRole) -> CoreMLStepOutputRole {
        switch role {
        case .feedForward:
            return .feedForward
        case .decodeSlot(let id):
            return .decodeSlot(CoreMLDecodeSlotID(rawValue: id))
        case .ocrResultMerge:
            return .ocrResultMerge
        }
    }
}
