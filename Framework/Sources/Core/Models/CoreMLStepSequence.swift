//
//  CoreMLStepSequence.swift
//  SixLayerFramework
//
//  Client-defined OCR step sequences (#773).
//

import CoreGraphics
import Foundation

#if canImport(CoreML)
import CoreML
#endif

/// Stable identifier for an artifact shape shared by sequence steps.
public struct CoreMLArtifactTypeID: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let panelRect = Self(rawValue: "panelRect")
    public static let ocrText = Self(rawValue: "ocrText")
    public static let recognizedTexts = Self(rawValue: "recognizedTexts")
    public static let structuredData = Self(rawValue: "structuredData")
    public static let ocrResult = Self(rawValue: "ocrResult")
}

/// Named destination in the accumulating OCR result.
public struct CoreMLDecodeSlotID: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let panelRegion = Self(rawValue: "panelRegion")
    public static let segmentText = Self(rawValue: "segmentText")
    public static let printedLabels = Self(rawValue: "printedLabels")
    public static let barcodes = Self(rawValue: "barcodes")
    public static let color = Self(rawValue: "color")
    public static let fullResult = Self(rawValue: "fullResult")
}

/// Where a step's declared output contributes.
public enum CoreMLStepOutputRole: Hashable, Sendable {
    case feedForward
    case decodeSlot(CoreMLDecodeSlotID)
    case ocrResultMerge
}

/// What to do when a sequence does not produce an OCR result contribution.
public enum CoreMLStepIncompleteAction: Sendable, Equatable {
    case fail
    case none
    case fillFromMode(OCRProcessingMode)
}

/// A typed value produced by one step and available to later steps.
public enum CoreMLStepArtifact: @unchecked Sendable {
    case panelRect(DisplayOCRNormalizedBox)
    case text(String, confidence: Float)
    case recognizedTexts([OCRRecognizedText])
    case structuredData([String: String], confidence: Float)
    case ocrResult(OCRResult)
    case custom(type: CoreMLArtifactTypeID, value: any Sendable)

    public var type: CoreMLArtifactTypeID {
        switch self {
        case .panelRect:
            return .panelRect
        case .text:
            return .ocrText
        case .recognizedTexts:
            return .recognizedTexts
        case .structuredData:
            return .structuredData
        case .ocrResult:
            return .ocrResult
        case .custom(let type, _):
            return type
        }
    }
}

/// Input passed to every normalized runner.
public struct CoreMLStepInput: @unchecked Sendable {
    public let image: CGImage
    public let artifacts: [String: CoreMLStepArtifact]

    public init(image: CGImage, artifacts: [String: CoreMLStepArtifact]) {
        self.image = image
        self.artifacts = artifacts
    }

    /// Long-running client runners should call this cooperatively.
    public func checkCancellation() throws {
        try Task.checkCancellation()
    }
}

public typealias CoreMLStepRunner = @Sendable (CoreMLStepInput) async throws -> CoreMLStepArtifact
public typealias CoreMLStepFillRunner = @Sendable (OCRProcessingMode, CGImage) async throws -> OCRResult

/// Exactly one execution supply for a step.
public enum CoreMLStepSupply: @unchecked Sendable {
    case url(URL)
    #if canImport(CoreML)
    case model(MLModel)
    #endif
    case runner(CoreMLStepRunner)
}

/// Identifier for a built-in model-to-artifact adapter.
public struct CoreMLStepKindID: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let text = Self(rawValue: "text")
    public static let fullOCR = Self(rawValue: "fullOCR")
}

/// One ordered unit in a client-defined OCR sequence.
public struct CoreMLStep: @unchecked Sendable {
    public let id: String
    public let name: String
    public let supply: CoreMLStepSupply
    public let kind: CoreMLStepKindID?
    public let outputType: CoreMLArtifactTypeID
    public let inputs: [String]
    public let outputRole: CoreMLStepOutputRole

    public init(
        id: String,
        name: String,
        supply: CoreMLStepSupply,
        kind: CoreMLStepKindID? = nil,
        outputType: CoreMLArtifactTypeID,
        inputs: [String] = [],
        outputRole: CoreMLStepOutputRole
    ) {
        self.id = id
        self.name = name
        self.supply = supply
        self.kind = kind
        self.outputType = outputType
        self.inputs = inputs
        self.outputRole = outputRole
    }
}

/// Invalid build/run state for a step sequence.
public enum CoreMLStepSequenceError: Error, Equatable, Sendable {
    case emptySequence
    case emptyStepID
    case emptyStepName(stepID: String)
    case duplicateStepID(String)
    case inputNotAvailable(stepID: String, inputID: String)
    case unknownArtifactType(CoreMLArtifactTypeID)
    case outputTypeMismatch(stepID: String, expected: CoreMLArtifactTypeID, actual: CoreMLArtifactTypeID)
    case modelKindRequired(stepID: String)
    case unsupportedModelKind(CoreMLStepKindID)
    case modelLoadFailed(stepID: String)
    case incomplete
    case invalidFillMode
}

/// Ordered, non-empty-at-execution collection of client-defined OCR steps.
public struct CoreMLStepSequence: @unchecked Sendable {
    public let steps: [CoreMLStep]
    public let artifactTypes: Set<CoreMLArtifactTypeID>
    public let whenIncomplete: CoreMLStepIncompleteAction

    public init(
        steps: [CoreMLStep],
        artifactTypes: Set<CoreMLArtifactTypeID> = [],
        whenIncomplete: CoreMLStepIncompleteAction = .fail
    ) {
        self.steps = steps
        self.artifactTypes = artifactTypes
        self.whenIncomplete = whenIncomplete
    }

    /// Execute after normalizing every model or client supply to a runner.
    public func execute(
        image: CGImage,
        fillFromMode: CoreMLStepFillRunner? = nil
    ) async throws -> OCRResult {
        _ = image
        _ = fillFromMode
        return OCRResult(extractedText: "", confidence: 0)
    }
}
//
//  CoreMLStepSequence.swift
//  SixLayerFramework
//
//  Client-defined sequential OCR steps (#785).
//

import CoreGraphics
import Foundation

/// Stable identifier for an artifact's runtime contract.
public enum CoreMLStepArtifactType: String, Sendable {
    case panelRect
    case ocrText
    case ocrResult
}

/// A value emitted by a step and made available to later steps.
public enum CoreMLStepArtifact: Sendable {
    case panelRect(DisplayOCRNormalizedBox)
    case text(String, confidence: Float)
    case ocrResult(OCRResult)

    public var type: CoreMLStepArtifactType {
        switch self {
        case .panelRect:
            return .panelRect
        case .text:
            return .ocrText
        case .ocrResult:
            return .ocrResult
        }
    }
}

/// Input visible to a client runner.
public struct CoreMLStepInput: Sendable {
    public let image: CGImage
    public let artifacts: [String: CoreMLStepArtifact]

    public init(image: CGImage, artifacts: [String: CoreMLStepArtifact]) {
        self.image = image
        self.artifacts = artifacts
    }
}

public typealias CoreMLStepRunner = @Sendable (CoreMLStepInput) async throws -> CoreMLStepArtifact

/// Exactly one execution source for a step.
public enum CoreMLStepSupply: Sendable {
    case runner(CoreMLStepRunner)
}

/// Named slot in the accumulating OCR result.
public enum CoreMLStepDecodeSlot: String, Sendable {
    case segmentText
}

/// Where a step's artifact contributes.
public enum CoreMLStepOutputRole: Sendable {
    case feedForward
    case decodeSlot(CoreMLStepDecodeSlot)
    case ocrResultMerge
}

/// What to do when no step has produced a complete result.
public enum CoreMLStepIncompleteAction: Sendable {
    case fail
    case none
    case fillFromMode(OCRProcessingMode)
}

/// One client-defined unit in a sequence.
public struct CoreMLStep: Sendable {
    public let id: String
    public let name: String
    public let supply: CoreMLStepSupply
    public let outputType: CoreMLStepArtifactType
    public let inputs: [String]
    public let outputRole: CoreMLStepOutputRole

    public init(
        id: String,
        name: String,
        supply: CoreMLStepSupply,
        outputType: CoreMLStepArtifactType,
        inputs: [String] = [],
        outputRole: CoreMLStepOutputRole
    ) {
        self.id = id
        self.name = name
        self.supply = supply
        self.outputType = outputType
        self.inputs = inputs
        self.outputRole = outputRole
    }
}

public enum CoreMLStepSequenceError: Error, Equatable, Sendable {
    case emptySequence
    case duplicateStepID(String)
    case inputNotAvailable(stepID: String, inputID: String)
    case incomplete
}

/// Ordered client-defined OCR steps. Array order is execution order.
public struct CoreMLStepSequence: Sendable {
    public let steps: [CoreMLStep]
    public let whenIncomplete: CoreMLStepIncompleteAction

    public init(
        steps: [CoreMLStep],
        whenIncomplete: CoreMLStepIncompleteAction = .fail
    ) {
        self.steps = steps
        self.whenIncomplete = whenIncomplete
    }

    public func execute(
        image: CGImage,
        fill: (@Sendable (OCRProcessingMode, CGImage) async throws -> OCRResult)? = nil
    ) async throws -> OCRResult {
        try validate()
        _ = image
        _ = fill
        return OCRResult(extractedText: "", confidence: 0)
    }

    private func validate() throws {
        guard !steps.isEmpty else {
            throw CoreMLStepSequenceError.emptySequence
        }

        var available: Set<String> = []
        for step in steps {
            guard !available.contains(step.id) else {
                throw CoreMLStepSequenceError.duplicateStepID(step.id)
            }
            for input in step.inputs where !available.contains(input) {
                throw CoreMLStepSequenceError.inputNotAvailable(
                    stepID: step.id,
                    inputID: input
                )
            }
            available.insert(step.id)
        }
    }
}
