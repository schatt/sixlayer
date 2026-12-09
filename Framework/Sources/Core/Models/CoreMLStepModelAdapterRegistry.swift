//
//  CoreMLStepModelAdapterRegistry.swift
//  SixLayerFramework
//
//  Client-registered CoreML step model adapters (#789).
//
//  Deliberate-red stub: API surface compiles; persistence and collision rules
//  are intentionally incomplete until the green implementation.
//

import Foundation

#if canImport(CoreML)
import CoreML
#endif

/// Bound model handle passed to registered adapters.
///
/// Production paths always box a live `MLModel` (via `init(_:)`).
/// `probe` exists so unit tests can exercise adapter wiring without on-disk fixtures.
public struct CoreMLStepLoadedModel: @unchecked Sendable {
    private let token: AnyObject
    #if canImport(CoreML)
    private let mlModel: MLModel?
    #endif

    /// Identity for equality of the underlying handle (model instance or probe token).
    public var identity: ObjectIdentifier {
        ObjectIdentifier(token)
    }

    /// Whether this handle wraps a real Core ML model.
    public var hasCoreMLModel: Bool {
        #if canImport(CoreML)
        return mlModel != nil
        #else
        return false
        #endif
    }

    #if canImport(CoreML)
    /// Live Core ML model. Traps on `probe` handles.
    public var model: MLModel {
        guard let mlModel else {
            preconditionFailure(
                "CoreMLStepLoadedModel.probe is test-only; production adapters receive a boxed MLModel"
            )
        }
        return mlModel
    }

    public init(_ model: MLModel) {
        self.token = model
        self.mlModel = model
    }
    #endif

    /// Test-only handle that never messages Core ML.
    public static let probe = CoreMLStepLoadedModel(probeToken: ProbeToken())

    private init(probeToken: AnyObject) {
        self.token = probeToken
        #if canImport(CoreML)
        self.mlModel = nil
        #endif
    }

    private final class ProbeToken: NSObject, @unchecked Sendable {}
}

/// Maps a loaded model plus step input (image + prior artifacts) to an artifact.
public typealias CoreMLStepModelAdapter = @Sendable (
    CoreMLStepLoadedModel,
    CoreMLStepInput
) async throws -> CoreMLStepArtifact

/// Registration / collision failures for ``CoreMLStepModelAdapterRegistry``.
public enum CoreMLStepModelAdapterRegistryError: Error, Equatable, Sendable {
    case reservedBuiltInKind(CoreMLStepKindID)
    case kindAlreadyRegistered(CoreMLStepKindID)
    case kindNotRegistered(CoreMLStepKindID)
}

/// Thread-safe registry mapping client kind IDs to model adapters.
public final class CoreMLStepModelAdapterRegistry: @unchecked Sendable {
    public static let shared = CoreMLStepModelAdapterRegistry()

    public init() {}

    /// Register a client adapter for `kind`. Built-in kinds are reserved.
    public func register(
        kind: CoreMLStepKindID,
        outputType: CoreMLArtifactTypeID,
        adapt: @escaping CoreMLStepModelAdapter
    ) throws {
        _ = kind
        _ = outputType
        _ = adapt
        // Deliberate red: no persistence / collision checks yet.
    }

    /// Remove a previously registered client adapter.
    public func unregister(kind: CoreMLStepKindID) throws {
        _ = kind
        // Deliberate red: no-op.
    }

    public func isRegistered(_ kind: CoreMLStepKindID) -> Bool {
        _ = kind
        return false
    }

    public func outputType(for kind: CoreMLStepKindID) -> CoreMLArtifactTypeID? {
        _ = kind
        return nil
    }

    public func reset() {
        // Deliberate red: no-op.
    }
}
