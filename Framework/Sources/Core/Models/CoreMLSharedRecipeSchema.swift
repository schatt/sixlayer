//
//  CoreMLSharedRecipeSchema.swift
//  SixLayerFramework
//
//  Shared Codable CoreML recipe schema (#792).
//  On-disk manifests use recipe-relative model paths + kind/output metadata.
//  Runners and in-memory MLModel values are not representable; clients bind those
//  in code after loading URL-backed steps.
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
        schemaVersion: Int = CoreMLSharedRecipeSchema.currentSchemaVersion,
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

/// Encode/decode and materialize a shared Codable CoreML recipe schema.
public enum CoreMLSharedRecipeSchema: Sendable {
    public static let currentSchemaVersion = 1
    public static let supportedSchemaVersions: ClosedRange<Int> = 1...1

    private static let builtInArtifactTypeRawValues: Set<String> = [
        CoreMLArtifactTypeID.panelRect.rawValue,
        CoreMLArtifactTypeID.ocrText.rawValue,
        CoreMLArtifactTypeID.recognizedTexts.rawValue,
        CoreMLArtifactTypeID.structuredData.rawValue,
        CoreMLArtifactTypeID.ocrResult.rawValue
    ]

    public static func encode(_ manifest: CoreMLSharedRecipeManifest) throws -> Data {
        try JSONEncoder().encode(manifest)
    }

    public static func decode(_ data: Data) throws -> CoreMLSharedRecipeManifest {
        let manifest = try JSONDecoder().decode(CoreMLSharedRecipeManifest.self, from: data)
        try requireSupportedSchemaVersion(manifest.schemaVersion)
        return manifest
    }

    public static func migrate(
        _ manifest: CoreMLSharedRecipeManifest,
        to version: Int
    ) throws -> CoreMLSharedRecipeManifest {
        try requireSupportedSchemaVersion(version)
        guard manifest.schemaVersion == version else {
            // No cross-version migrations yet; require an explicit future path.
            throw CoreMLSharedRecipeSchemaError.unsupportedSchemaVersion(version)
        }
        return manifest
    }

    public static func requiresExplicitMigration(from: Int, to: Int) -> Bool {
        from != to
    }

    public static func makeSequence(
        from manifest: CoreMLSharedRecipeManifest,
        recipeBaseDirectory: URL,
        modelAdapters: CoreMLStepModelAdapterRegistry = .shared
    ) throws -> CoreMLStepSequence {
        try requireSupportedSchemaVersion(manifest.schemaVersion)
        guard !manifest.steps.isEmpty else {
            throw CoreMLSharedRecipeSchemaError.emptySteps
        }

        let knownArtifactTypes = builtInArtifactTypeRawValues.union(manifest.artifactTypes)
        let incomplete = try mapIncomplete(manifest.whenIncomplete)

        let steps = try manifest.steps.map { step -> CoreMLStep in
            try requireKnownKind(step.kind, modelAdapters: modelAdapters)
            try requireKnownArtifactType(step.outputType, known: knownArtifactTypes)
            for input in step.inputs {
                try requireKnownArtifactType(input.type, known: knownArtifactTypes)
            }

            let modelURL = try CoreMLSharedRecipeSchemaError.wrappingModelPath {
                try CoreMLSharedRecipeSchemaEvaluation.resolveModelURL(
                    relativePath: step.modelRelativePath,
                    recipeBaseDirectory: recipeBaseDirectory
                )
            }

            return CoreMLStep(
                id: step.id,
                name: step.name,
                supply: .url(modelURL),
                kind: CoreMLStepKindID(rawValue: step.kind),
                outputType: CoreMLArtifactTypeID(rawValue: step.outputType),
                inputs: step.inputs.map {
                    CoreMLStepInputReference(
                        $0.stepID,
                        type: CoreMLArtifactTypeID(rawValue: $0.type)
                    )
                },
                outputRole: mapRole(step.outputRole)
            )
        }

        return CoreMLStepSequence(
            steps: steps,
            artifactTypes: Set(manifest.artifactTypes.map { CoreMLArtifactTypeID(rawValue: $0) }),
            whenIncomplete: incomplete
        )
    }

    private static func requireSupportedSchemaVersion(_ version: Int) throws {
        guard supportedSchemaVersions.contains(version) else {
            throw CoreMLSharedRecipeSchemaError.unsupportedSchemaVersion(version)
        }
    }

    private static func requireKnownKind(
        _ raw: String,
        modelAdapters: CoreMLStepModelAdapterRegistry
    ) throws {
        let kind = CoreMLStepKindID(rawValue: raw)
        if CoreMLStepModelAdapterRegistry.reservedBuiltInKinds.contains(kind) {
            return
        }
        if modelAdapters.isRegistered(kind) {
            return
        }
        throw CoreMLSharedRecipeSchemaError.unknownKind(raw)
    }

    private static func requireKnownArtifactType(_ raw: String, known: Set<String>) throws {
        guard known.contains(raw) else {
            throw CoreMLSharedRecipeSchemaError.unknownArtifactType(raw)
        }
    }

    private static func mapIncomplete(
        _ action: CoreMLSharedRecipeIncompleteAction
    ) throws -> CoreMLStepIncompleteAction {
        switch action {
        case .fail:
            return .fail
        case .none:
            return .none
        case .fillFromMode(let raw):
            guard let mode = OCRProcessingMode(rawValue: raw), mode != .step else {
                throw CoreMLSharedRecipeSchemaError.invalidFillMode(raw)
            }
            return .fillFromMode(mode)
        }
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

extension CoreMLSharedRecipeSchemaError {
    /// Bridge path errors thrown by ``CoreMLSharedRecipeSchemaEvaluation.resolveModelURL``.
    public static func wrappingModelPath(
        _ body: () throws -> URL
    ) throws -> URL {
        do {
            return try body()
        } catch let error as CoreMLSharedRecipeSchemaEvaluation.ModelPathError {
            throw CoreMLSharedRecipeSchemaError.modelPath(error)
        }
    }
}
