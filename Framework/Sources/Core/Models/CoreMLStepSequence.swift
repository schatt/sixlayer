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
