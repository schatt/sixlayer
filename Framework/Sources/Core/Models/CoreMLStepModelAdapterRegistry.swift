//
//  CoreMLStepModelAdapterRegistry.swift
//  SixLayerFramework
//
//  Client-registered CoreML step model adapters (#789).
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
///
/// Collision rules:
/// - Built-in kinds (``.text``, ``.fullOCR``) are reserved and cannot be registered or unregistered.
/// - A client kind may be registered at most once until ``unregister(kind:)``.
/// - Concurrent registers of the same kind: exactly one succeeds; others throw ``kindAlreadyRegistered``.
public final class CoreMLStepModelAdapterRegistry: @unchecked Sendable {
    public static let shared = CoreMLStepModelAdapterRegistry()

    private struct Entry: @unchecked Sendable {
        let outputType: CoreMLArtifactTypeID
        let adapt: CoreMLStepModelAdapter
    }

    private let lock = NSLock()
    private var entries: [CoreMLStepKindID: Entry] = [:]

    public init() {}

    /// Built-in kinds owned by the framework adapters — not overridable by clients.
    public static let reservedBuiltInKinds: Set<CoreMLStepKindID> = [.text, .fullOCR]

    /// Register a client adapter for `kind`. Built-in kinds are reserved.
    public func register(
        kind: CoreMLStepKindID,
        outputType: CoreMLArtifactTypeID,
        adapt: @escaping CoreMLStepModelAdapter
    ) throws {
        if Self.reservedBuiltInKinds.contains(kind) {
            throw CoreMLStepModelAdapterRegistryError.reservedBuiltInKind(kind)
        }
        lock.lock()
        defer { lock.unlock() }
        guard entries[kind] == nil else {
            throw CoreMLStepModelAdapterRegistryError.kindAlreadyRegistered(kind)
        }
        entries[kind] = Entry(outputType: outputType, adapt: adapt)
    }

    /// Remove a previously registered client adapter.
    public func unregister(kind: CoreMLStepKindID) throws {
        if Self.reservedBuiltInKinds.contains(kind) {
            throw CoreMLStepModelAdapterRegistryError.reservedBuiltInKind(kind)
        }
        lock.lock()
        defer { lock.unlock() }
        guard entries.removeValue(forKey: kind) != nil else {
            throw CoreMLStepModelAdapterRegistryError.kindNotRegistered(kind)
        }
    }

    public func isRegistered(_ kind: CoreMLStepKindID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return entries[kind] != nil
    }

    public func outputType(for kind: CoreMLStepKindID) -> CoreMLArtifactTypeID? {
        lock.lock()
        defer { lock.unlock() }
        return entries[kind]?.outputType
    }

    /// Snapshot of a registered adapter, if any.
    func adapter(for kind: CoreMLStepKindID) -> (outputType: CoreMLArtifactTypeID, adapt: CoreMLStepModelAdapter)? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[kind] else { return nil }
        return (entry.outputType, entry.adapt)
    }

    /// Clear all client registrations (tests).
    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
    }
}
