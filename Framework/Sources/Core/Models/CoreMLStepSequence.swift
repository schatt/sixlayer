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
import CoreVideo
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

/// A typed edge from one prior step's output to a consuming step.
public struct CoreMLStepInputReference: Hashable, Sendable {
    public let stepID: String
    public let type: CoreMLArtifactTypeID

    public init(_ stepID: String, type: CoreMLArtifactTypeID) {
        self.stepID = stepID
        self.type = type
    }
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
    public static let structuredFields = Self(rawValue: "structuredFields")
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

/// Identifier for a model-to-artifact adapter (built-in or client-registered).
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
    public let inputs: [CoreMLStepInputReference]
    public let outputRole: CoreMLStepOutputRole

    public init(
        id: String,
        name: String,
        supply: CoreMLStepSupply,
        kind: CoreMLStepKindID? = nil,
        outputType: CoreMLArtifactTypeID,
        inputs: [CoreMLStepInputReference] = [],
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
    case missingSequence
    case emptySequence
    case emptyStepID
    case emptyStepName(stepID: String)
    case duplicateStepID(String)
    case duplicateInputID(stepID: String, inputID: String)
    case inputNotAvailable(stepID: String, inputID: String)
    case unknownArtifactType(CoreMLArtifactTypeID)
    case inputTypeMismatch(
        stepID: String,
        inputID: String,
        expected: CoreMLArtifactTypeID,
        actual: CoreMLArtifactTypeID
    )
    case outputTypeMismatch(stepID: String, expected: CoreMLArtifactTypeID, actual: CoreMLArtifactTypeID)
    case modelKindRequired(stepID: String)
    case unsupportedModelKind(CoreMLStepKindID)
    case modelKindOutputTypeMismatch(
        stepID: String,
        kind: CoreMLStepKindID,
        expected: CoreMLArtifactTypeID,
        actual: CoreMLArtifactTypeID
    )
    case modelLoadFailed(stepID: String)
    /// Model or URL supply cannot run because Core ML is unavailable on this host.
    case coreMLUnavailable(stepID: String)
    case incomplete
    case invalidFillMode
}

/// Whether the current host can execute Core ML model/URL step supplies (#793).
public enum CoreMLStepHostCapability: Sendable {
    @TaskLocal static var supportsModelExecutionOverride: Bool?

    /// `true` when Core ML model execution is available (or forced true in tests).
    public static var supportsModelExecution: Bool {
        if let override = supportsModelExecutionOverride {
            return override
        }
        #if canImport(CoreML)
        return true
        #else
        return false
        #endif
    }

    /// Overrides ``supportsModelExecution`` for the current task (parallel-safe stub-host tests).
    public static func withSupportsModelExecution<T: Sendable>(
        _ value: Bool,
        operation: @Sendable () async throws -> T
    ) async rethrows -> T {
        try await $supportsModelExecutionOverride.withValue(value, operation: operation)
    }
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

    /// `true` when any step uses a Core ML URL or in-memory model supply.
    public var requiresModelExecution: Bool {
        steps.contains { step in
            switch step.supply {
            case .url:
                return true
            #if canImport(CoreML)
            case .model:
                return true
            #endif
            case .runner:
                return false
            }
        }
    }

    /// Execute after normalizing every model or client supply to a runner.
    public func execute(
        image: CGImage,
        fillFromMode: CoreMLStepFillRunner? = nil,
        attemptDetail: OCRAttemptDetail = .summary,
        modelAdapters: CoreMLStepModelAdapterRegistry = .shared
    ) async throws -> OCRResult {
        try await execute(
            image: image,
            fillFromMode: fillFromMode,
            attemptDetail: attemptDetail,
            modelAdapters: modelAdapters,
            resolveModel: nil
        )
    }

    /// Internal overload allowing tests to inject a resolved model handle (#789).
    func execute(
        image: CGImage,
        fillFromMode: CoreMLStepFillRunner? = nil,
        attemptDetail: OCRAttemptDetail = .summary,
        modelAdapters: CoreMLStepModelAdapterRegistry,
        resolveModel: (@Sendable (CoreMLStep) throws -> CoreMLStepLoadedModel)?
    ) async throws -> OCRResult {
        try validate(modelAdapters: modelAdapters)
        let runners = try normalizeRunners(
            modelAdapters: modelAdapters,
            resolveModel: resolveModel
        )
        var artifacts: [String: CoreMLStepArtifact] = [:]
        var accumulator = CoreMLStepAccumulator()
        var attempts: [OCRAttemptRecord] = []

        // Ordered-linear schedule (#794): array order is execution order even when
        // steps declare no mutual inputs. DAG / parallel / mid-graph branching stay
        // out of V1; see CoreMLStepSequenceGuide.md “Execution model”.
        for (step, runner) in zip(steps, runners) {
            if Task.isCancelled {
                return accumulator.result(outcome: .cancelled, attempts: attempts)
            }

            let started = ContinuousClock.now
            do {
                let declaredInputs = step.inputs.reduce(
                    into: [String: CoreMLStepArtifact]()
                ) { inputs, reference in
                    inputs[reference.stepID] = artifacts[reference.stepID]
                }
                let artifact = try await runner(
                    CoreMLStepInput(image: image, artifacts: declaredInputs)
                )
                let duration = started.duration(to: .now).timeInterval
                if Task.isCancelled {
                    attempts.append(
                        artifact.attempt(
                            id: "step:\(step.id)",
                            duration: duration,
                            outcome: .cancelled,
                            chosen: false,
                            attemptDetail: attemptDetail
                        )
                    )
                    return accumulator.result(outcome: .cancelled, attempts: attempts)
                }
                guard artifact.type == step.outputType else {
                    throw CoreMLStepSequenceError.outputTypeMismatch(
                        stepID: step.id,
                        expected: step.outputType,
                        actual: artifact.type
                    )
                }

                artifacts[step.id] = artifact
                let chosen = step.outputRole != .feedForward
                accumulator.apply(artifact, role: step.outputRole, contributor: "step:\(step.id)")
                attempts.append(
                    artifact.attempt(
                        id: "step:\(step.id)",
                        duration: duration,
                        outcome: artifact.attemptOutcome,
                        chosen: chosen,
                        attemptDetail: attemptDetail
                    )
                )
            } catch is CancellationError {
                attempts.append(
                    OCRAttemptRecord(
                        id: "step:\(step.id)",
                        text: nil,
                        confidence: 0,
                        duration: started.duration(to: .now).timeInterval,
                        outcome: .cancelled
                    )
                )
                return accumulator.result(outcome: .cancelled, attempts: attempts)
            } catch {
                attempts.append(
                    OCRAttemptRecord(
                        id: "step:\(step.id)",
                        text: nil,
                        confidence: 0,
                        duration: started.duration(to: .now).timeInterval,
                        outcome: .failed(reason: String(describing: error)),
                        decisionNote: "Required step failed"
                    )
                )
                return accumulator.result(outcome: .inputFailed, attempts: attempts)
            }
        }

        switch whenIncomplete {
        case .fail:
            if accumulator.isIncomplete {
                throw CoreMLStepSequenceError.incomplete
            }
        case .none:
            break
        case .fillFromMode(let mode):
            guard mode != .step, let fillFromMode else {
                throw CoreMLStepSequenceError.invalidFillMode
            }
            if Task.isCancelled {
                return accumulator.result(outcome: .cancelled, attempts: attempts)
            }
            let fillResult = try await fillFromMode(mode, image)
            let fillID = "fill:\(mode.rawValue)"
            let fillCancelled = Task.isCancelled || fillResult.outcome == .cancelled
            let contributed: Bool
            if fillCancelled {
                contributed = false
            } else {
                contributed = accumulator.fillMissing(from: fillResult, contributor: fillID)
            }
            attempts.append(
                Self.attemptRecord(
                    id: fillID,
                    text: fillResult.extractedText.nilIfEmpty,
                    confidence: fillResult.confidence,
                    outcome: fillCancelled ? .cancelled : fillResult.outcome.attemptOutcome,
                    chosen: contributed,
                    decisionNote: fillCancelled
                        ? "Fill cancelled"
                        : (contributed
                            ? "Filled slots not produced by Core ML steps"
                            : "Peer mode had no unfilled slot to contribute"),
                    boundingBoxes: fillResult.boundingBoxes,
                    structuredData: fillResult.structuredData,
                    panelRect: fillResult.chosenPanelRect,
                    deskewDegrees: fillResult.deskewDegrees,
                    fieldSegments: fillResult.fieldSegments,
                    recognizedTexts: fillResult.recognizedTexts,
                    attemptDetail: attemptDetail
                )
            )
            if fillCancelled {
                return accumulator.result(outcome: .cancelled, attempts: attempts)
            }
        }

        return accumulator.result(attempts: attempts)
    }

    private static func attemptRecord(
        id: String,
        text: String?,
        confidence: Float,
        duration: TimeInterval? = nil,
        outcome: OCRAttemptOutcome,
        chosen: Bool,
        decisionNote: String?,
        boundingBoxes: [CGRect],
        structuredData: [String: String],
        panelRect: DisplayOCRNormalizedBox?,
        deskewDegrees: Int?,
        fieldSegments: [String: OCRFieldSegment],
        recognizedTexts: [OCRRecognizedText],
        attemptDetail: OCRAttemptDetail
    ) -> OCRAttemptRecord {
        switch attemptDetail {
        case .summary:
            return OCRAttemptRecord(
                id: id,
                text: text,
                confidence: confidence,
                duration: duration,
                outcome: outcome,
                chosen: chosen,
                decisionNote: decisionNote
            )
        case .detailed:
            return OCRAttemptRecord(
                id: id,
                text: text,
                confidence: confidence,
                duration: duration,
                outcome: outcome,
                chosen: chosen,
                decisionNote: decisionNote,
                boundingBoxes: boundingBoxes,
                structuredData: structuredData,
                panelRect: panelRect,
                deskewDegrees: deskewDegrees,
                fieldSegments: fieldSegments,
                recognizedTexts: recognizedTexts
            )
        }
    }

    private func validate(modelAdapters: CoreMLStepModelAdapterRegistry) throws {
        guard !steps.isEmpty else {
            throw CoreMLStepSequenceError.emptySequence
        }
        let knownTypes = Self.builtInArtifactTypes.union(artifactTypes)
        var availableTypes: [String: CoreMLArtifactTypeID] = [:]
        for step in steps {
            guard !step.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw CoreMLStepSequenceError.emptyStepID
            }
            guard !step.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw CoreMLStepSequenceError.emptyStepName(stepID: step.id)
            }
            guard availableTypes[step.id] == nil else {
                throw CoreMLStepSequenceError.duplicateStepID(step.id)
            }
            guard knownTypes.contains(step.outputType) else {
                throw CoreMLStepSequenceError.unknownArtifactType(step.outputType)
            }
            var declaredInputIDs: Set<String> = []
            for input in step.inputs {
                guard declaredInputIDs.insert(input.stepID).inserted else {
                    throw CoreMLStepSequenceError.duplicateInputID(
                        stepID: step.id,
                        inputID: input.stepID
                    )
                }
                guard knownTypes.contains(input.type) else {
                    throw CoreMLStepSequenceError.unknownArtifactType(input.type)
                }
                guard let actualType = availableTypes[input.stepID] else {
                    throw CoreMLStepSequenceError.inputNotAvailable(
                        stepID: step.id,
                        inputID: input.stepID
                    )
                }
                guard input.type == actualType else {
                    throw CoreMLStepSequenceError.inputTypeMismatch(
                        stepID: step.id,
                        inputID: input.stepID,
                        expected: input.type,
                        actual: actualType
                    )
                }
            }
            availableTypes[step.id] = step.outputType
            switch step.supply {
            case .runner:
                break
            case .url:
                guard let kind = step.kind else {
                    throw CoreMLStepSequenceError.modelKindRequired(stepID: step.id)
                }
                try Self.validateModelKind(
                    kind,
                    outputType: step.outputType,
                    stepID: step.id,
                    modelAdapters: modelAdapters
                )
            #if canImport(CoreML)
            case .model:
                guard let kind = step.kind else {
                    throw CoreMLStepSequenceError.modelKindRequired(stepID: step.id)
                }
                try Self.validateModelKind(
                    kind,
                    outputType: step.outputType,
                    stepID: step.id,
                    modelAdapters: modelAdapters
                )
            #endif
            }
        }
    }

    private func normalizeRunners(
        modelAdapters: CoreMLStepModelAdapterRegistry,
        resolveModel: (@Sendable (CoreMLStep) throws -> CoreMLStepLoadedModel)?
    ) throws -> [CoreMLStepRunner] {
        try steps.map { step in
            switch step.supply {
            case .runner(let runner):
                return runner
            case .url(let url):
                try Self.requireModelExecution(stepID: step.id)
                if let resolveModel {
                    let loaded = try resolveModel(step)
                    return try Self.modelRunner(
                        for: step,
                        loaded: loaded,
                        modelAdapters: modelAdapters
                    )
                }
                #if canImport(CoreML)
                guard url.isFileURL, let model = Self.loadModel(at: url) else {
                    throw CoreMLStepSequenceError.modelLoadFailed(stepID: step.id)
                }
                return try Self.modelRunner(
                    for: step,
                    loaded: CoreMLStepLoadedModel(model),
                    modelAdapters: modelAdapters
                )
                #else
                // Hosts without Core ML report supportsModelExecution == false, so
                // requireModelExecution already threw; keep fail-closed if that drifts.
                _ = url
                throw CoreMLStepSequenceError.coreMLUnavailable(stepID: step.id)
                #endif
            #if canImport(CoreML)
            case .model(let model):
                try Self.requireModelExecution(stepID: step.id)
                if let resolveModel {
                    let loaded = try resolveModel(step)
                    return try Self.modelRunner(
                        for: step,
                        loaded: loaded,
                        modelAdapters: modelAdapters
                    )
                }
                return try Self.modelRunner(
                    for: step,
                    loaded: CoreMLStepLoadedModel(model),
                    modelAdapters: modelAdapters
                )
            #endif
            }
        }
    }

    private static func requireModelExecution(stepID: String) throws {
        guard CoreMLStepHostCapability.supportsModelExecution else {
            throw CoreMLStepSequenceError.coreMLUnavailable(stepID: stepID)
        }
    }

    private static let builtInArtifactTypes: Set<CoreMLArtifactTypeID> = [
        .panelRect,
        .ocrText,
        .recognizedTexts,
        .structuredData,
        .ocrResult
    ]

    private static func expectedOutputType(
        for kind: CoreMLStepKindID,
        modelAdapters: CoreMLStepModelAdapterRegistry
    ) throws -> CoreMLArtifactTypeID {
        switch kind {
        case .text:
            return .ocrText
        case .fullOCR:
            return .ocrResult
        default:
            guard let registered = modelAdapters.outputType(for: kind) else {
                throw CoreMLStepSequenceError.unsupportedModelKind(kind)
            }
            return registered
        }
    }

    private static func validateModelKind(
        _ kind: CoreMLStepKindID,
        outputType: CoreMLArtifactTypeID,
        stepID: String,
        modelAdapters: CoreMLStepModelAdapterRegistry
    ) throws {
        let expectedType = try expectedOutputType(for: kind, modelAdapters: modelAdapters)
        guard outputType == expectedType else {
            throw CoreMLStepSequenceError.modelKindOutputTypeMismatch(
                stepID: stepID,
                kind: kind,
                expected: expectedType,
                actual: outputType
            )
        }
    }

    private static func modelRunner(
        for step: CoreMLStep,
        loaded: CoreMLStepLoadedModel,
        modelAdapters: CoreMLStepModelAdapterRegistry
    ) throws -> CoreMLStepRunner {
        guard let kind = step.kind else {
            throw CoreMLStepSequenceError.modelKindRequired(stepID: step.id)
        }
        try validateModelKind(
            kind,
            outputType: step.outputType,
            stepID: step.id,
            modelAdapters: modelAdapters
        )
        let outputType = step.outputType

        if let registered = modelAdapters.adapter(for: kind) {
            let adapt = registered.adapt
            return { input in
                try input.checkCancellation()
                return try await adapt(loaded, input)
            }
        }

        #if canImport(CoreML)
        let model = SendableMLModel(loaded.model)
        return { input in
            try input.checkCancellation()
            let prediction = try prediction(model: model.value, image: input.modelImage)
            let text = prediction.stringValue(
                preferredNames: ["extractedText", "text", "recognizedText"]
            )
            let confidence = prediction.floatValue(
                preferredNames: ["confidence", "score", "probability"]
            ) ?? 0

            switch kind {
            case .text:
                guard outputType == .ocrText, let text else {
                    throw CoreMLStepSequenceError.outputTypeMismatch(
                        stepID: step.id,
                        expected: outputType,
                        actual: text == nil ? .ocrResult : .ocrText
                    )
                }
                return .text(text, confidence: confidence)
            case .fullOCR:
                guard outputType == .ocrResult, let text else {
                    throw CoreMLStepSequenceError.outputTypeMismatch(
                        stepID: step.id,
                        expected: outputType,
                        actual: text == nil ? .ocrText : .ocrResult
                    )
                }
                return .ocrResult(OCRResult(extractedText: text, confidence: confidence))
            default:
                throw CoreMLStepSequenceError.unsupportedModelKind(kind)
            }
        }
        #else
        throw CoreMLStepSequenceError.unsupportedModelKind(kind)
        #endif
    }

    #if canImport(CoreML)
    private static func loadModel(at url: URL) -> MLModel? {
        if url.pathExtension == "mlmodelc" {
            return try? MLModel(contentsOf: url)
        }
        guard let compiledURL = try? MLModel.compileModel(at: url) else {
            return nil
        }
        return try? MLModel(contentsOf: compiledURL)
    }

    private static func prediction(
        model: MLModel,
        image: CGImage
    ) throws -> MLFeatureProvider {
        guard let imageInput = model.modelDescription.inputDescriptionsByName.first(
            where: { $0.value.type == .image }
        ) else {
            throw CoreMLStepSequenceError.modelLoadFailed(stepID: "image-input")
        }
        let constraint = imageInput.value.imageConstraint
        let width = constraint?.pixelsWide ?? image.width
        let height = constraint?.pixelsHigh ?? image.height
        guard let pixelBuffer = image.pixelBuffer(width: width, height: height) else {
            throw CoreMLStepSequenceError.modelLoadFailed(stepID: "image-input")
        }
        let provider = try MLDictionaryFeatureProvider(
            dictionary: [imageInput.key: MLFeatureValue(pixelBuffer: pixelBuffer)]
        )
        return try model.prediction(from: provider)
    }
    #endif
}

private struct CoreMLStepAccumulator {
    private var mergedResult: OCRResult?
    private var slots: [CoreMLDecodeSlotID: CoreMLStepArtifact] = [:]
    private var slotOrder: [CoreMLDecodeSlotID] = []
    private var slotProvenance: [CoreMLDecodeSlotID: String] = [:]

    var isIncomplete: Bool {
        mergedResult == nil && slots.isEmpty
    }

    mutating func apply(
        _ artifact: CoreMLStepArtifact,
        role: CoreMLStepOutputRole,
        contributor: String
    ) {
        switch role {
        case .feedForward:
            break
        case .decodeSlot(let slot):
            slotOrder.removeAll { $0 == slot }
            slotOrder.append(slot)
            slots[slot] = artifact
            slotProvenance[slot] = contributor
        case .ocrResultMerge:
            if case .ocrResult(let result) = artifact {
                mergedResult = mergedResult.map { $0.merging(result) } ?? result
            }
        }
    }

    mutating func fillMissing(from fill: OCRResult, contributor: String) -> Bool {
        var contributed = false
        let current = materializedResult()
        var overlay = fill

        if !current.extractedText.isEmpty {
            // Keep step text and its geometry; do not adopt peer boxes for other slots.
            overlay = overlay.replacing(
                extractedText: "",
                boundingBoxes: [],
                fieldSegments: [:]
            )
        } else if !fill.extractedText.isEmpty {
            slotProvenance[.segmentText] = contributor
            contributed = true
        }
        if current.chosenPanelRect != nil {
            overlay = overlay.replacing(chosenPanelRect: nil, replacePanelRect: true)
        } else if fill.chosenPanelRect != nil {
            slotProvenance[.panelRegion] = contributor
            contributed = true
        }
        if !current.structuredData.isEmpty {
            overlay = overlay.replacing(structuredData: [:])
        } else if !fill.structuredData.isEmpty {
            slotProvenance[.structuredFields] = contributor
            contributed = true
        }
        if !current.recognizedTexts.isEmpty {
            overlay = overlay.replacing(recognizedTexts: [])
        } else if !fill.recognizedTexts.isEmpty {
            slotProvenance[.printedLabels] = contributor
            contributed = true
        }
        if contributed {
            mergedResult = current.merging(overlay)
        }
        return contributed
    }

    func result(
        outcome: OCRResultOutcome? = nil,
        attempts: [OCRAttemptRecord]
    ) -> OCRResult {
        let materialized = materializedResult()
        // Sequence attempt rows replace any attempts carried on merged
        // `.ocrResult` artifacts, so N=1 recipes (including
        // `ssocrSingleStep`) report `step:<id>` rather than the inner ladder.
        return materialized.replacing(
            outcome: outcome ?? materialized.sequenceOutcome,
            attempts: attempts,
            stepArtifacts: slots,
            stepSlotProvenance: slotProvenance
        )
    }

    private func materializedResult() -> OCRResult {
        var result = mergedResult ?? OCRResult(extractedText: "", confidence: 0)
        for slot in slotOrder {
            guard let artifact = slots[slot] else { continue }
            switch (slot, artifact) {
            case (.segmentText, .text(let text, let confidence)):
                result = result.replacing(extractedText: text, confidence: confidence)
            case (.panelRegion, .panelRect(let rect)):
                result = result.replacing(chosenPanelRect: rect, replacePanelRect: true)
            case (.printedLabels, .recognizedTexts(let texts)):
                result = result.replacing(recognizedTexts: texts)
            case (.fullResult, .ocrResult(let fullResult)):
                result = result.merging(fullResult)
            case (_, .structuredData(let data, _)):
                result = result.replacing(
                    structuredData: result.structuredData.merging(data) { _, newer in newer }
                )
            default:
                break
            }
        }
        return result
    }
}

private extension CoreMLStepArtifact {
    var attemptOutcome: OCRAttemptOutcome {
        switch self {
        case .text(let text, _):
            return text.isEmpty ? .noText : .success
        case .recognizedTexts(let values):
            return values.isEmpty ? .noText : .success
        case .ocrResult(let result):
            return result.outcome.attemptOutcome
        case .panelRect, .structuredData, .custom:
            return .success
        }
    }

    func attempt(
        id: String,
        duration: TimeInterval,
        outcome: OCRAttemptOutcome,
        chosen: Bool,
        attemptDetail: OCRAttemptDetail
    ) -> OCRAttemptRecord {
        let detailed: OCRAttemptRecord
        switch self {
        case .panelRect(let rect):
            detailed = OCRAttemptRecord(
                id: id,
                text: nil,
                confidence: 1,
                duration: duration,
                outcome: outcome,
                chosen: chosen,
                panelRect: rect
            )
        case .text(let text, let confidence):
            detailed = OCRAttemptRecord(
                id: id,
                text: text.nilIfEmpty,
                confidence: confidence,
                duration: duration,
                outcome: outcome,
                chosen: chosen
            )
        case .recognizedTexts(let texts):
            detailed = OCRAttemptRecord(
                id: id,
                text: texts.map(\.text).joined(separator: "\n").nilIfEmpty,
                confidence: texts.map(\.confidence).average,
                duration: duration,
                outcome: outcome,
                chosen: chosen,
                recognizedTexts: texts
            )
        case .structuredData(let data, let confidence):
            detailed = OCRAttemptRecord(
                id: id,
                text: nil,
                confidence: confidence,
                duration: duration,
                outcome: outcome,
                chosen: chosen,
                structuredData: data
            )
        case .ocrResult(let result):
            detailed = OCRAttemptRecord(
                id: id,
                text: result.extractedText.nilIfEmpty,
                confidence: result.confidence,
                duration: duration,
                outcome: outcome,
                chosen: chosen,
                boundingBoxes: result.boundingBoxes,
                structuredData: result.structuredData,
                panelRect: result.chosenPanelRect,
                deskewDegrees: result.deskewDegrees,
                fieldSegments: result.fieldSegments,
                recognizedTexts: result.recognizedTexts
            )
        case .custom:
            detailed = OCRAttemptRecord(
                id: id,
                text: nil,
                confidence: 0,
                duration: duration,
                outcome: outcome,
                chosen: chosen
            )
        }
        switch attemptDetail {
        case .detailed:
            return detailed
        case .summary:
            return OCRAttemptRecord(
                id: detailed.id,
                text: detailed.text,
                confidence: detailed.confidence,
                duration: detailed.duration,
                outcome: detailed.outcome,
                chosen: detailed.chosen,
                decisionNote: detailed.decisionNote,
                metrics: detailed.metrics
            )
        }
    }
}

private extension OCRResultOutcome {
    var attemptOutcome: OCRAttemptOutcome {
        switch self {
        case .success:
            return .success
        case .noText:
            return .noText
        case .inputFailed:
            return .inputFailed
        case .cancelled:
            return .cancelled
        }
    }
}

private extension OCRResult {
    var sequenceOutcome: OCRResultOutcome {
        switch outcome {
        case .inputFailed, .cancelled:
            return outcome
        case .success, .noText:
            let hasContent = !extractedText.isEmpty
                || !structuredData.isEmpty
                || !recognizedTexts.isEmpty
                || !fieldSegments.isEmpty
            return hasContent ? .success : .noText
        }
    }

    func merging(_ newer: OCRResult) -> OCRResult {
        OCRResult(
            extractedText: newer.extractedText.nilIfEmpty ?? extractedText,
            confidence: newer.extractedText.isEmpty ? confidence : newer.confidence,
            boundingBoxes: newer.boundingBoxes.isEmpty ? boundingBoxes : newer.boundingBoxes,
            textTypes: textTypes.merging(newer.textTypes) { _, value in value },
            processingTime: processingTime + newer.processingTime,
            language: newer.language ?? language,
            structuredData: structuredData.merging(newer.structuredData) { _, value in value },
            extractionConfidence: max(extractionConfidence, newer.extractionConfidence),
            missingRequiredFields: newer.missingRequiredFields.isEmpty
                ? missingRequiredFields
                : newer.missingRequiredFields,
            adjustedFields: adjustedFields.merging(newer.adjustedFields) { _, value in value },
            uncategorizedExtractions: uncategorizedExtractions + newer.uncategorizedExtractions,
            recognizedTexts: recognizedTexts + newer.recognizedTexts,
            isValid: isValid || newer.isValid,
            validationReason: newer.validationReason ?? validationReason,
            chosenPanelRect: newer.chosenPanelRect ?? chosenPanelRect,
            deskewDegrees: newer.deskewDegrees ?? deskewDegrees,
            fieldSegments: fieldSegments.merging(newer.fieldSegments) { _, value in value },
            outcome: Self.mergedOutcome(outcome, newer.outcome),
            attempts: attempts + newer.attempts,
            stepArtifacts: stepArtifacts.merging(newer.stepArtifacts) { _, value in value },
            stepSlotProvenance: stepSlotProvenance.merging(newer.stepSlotProvenance) { _, value in value }
        )
    }

    private static func mergedOutcome(
        _ older: OCRResultOutcome,
        _ newer: OCRResultOutcome
    ) -> OCRResultOutcome {
        switch (older, newer) {
        case (.cancelled, _), (_, .cancelled):
            return .cancelled
        case (.inputFailed, _), (_, .inputFailed):
            return .inputFailed
        case (.success, _), (_, .success):
            return .success
        default:
            return .noText
        }
    }

    func replacing(
        extractedText: String? = nil,
        confidence: Float? = nil,
        boundingBoxes: [CGRect]? = nil,
        structuredData: [String: String]? = nil,
        recognizedTexts: [OCRRecognizedText]? = nil,
        chosenPanelRect: DisplayOCRNormalizedBox? = nil,
        replacePanelRect: Bool = false,
        fieldSegments: [String: OCRFieldSegment]? = nil,
        outcome: OCRResultOutcome? = nil,
        attempts: [OCRAttemptRecord]? = nil,
        stepArtifacts: [CoreMLDecodeSlotID: CoreMLStepArtifact]? = nil,
        stepSlotProvenance: [CoreMLDecodeSlotID: String]? = nil
    ) -> OCRResult {
        OCRResult(
            extractedText: extractedText ?? self.extractedText,
            confidence: confidence ?? self.confidence,
            boundingBoxes: boundingBoxes ?? self.boundingBoxes,
            textTypes: textTypes,
            processingTime: processingTime,
            language: language,
            structuredData: structuredData ?? self.structuredData,
            extractionConfidence: extractionConfidence,
            missingRequiredFields: missingRequiredFields,
            adjustedFields: adjustedFields,
            uncategorizedExtractions: uncategorizedExtractions,
            recognizedTexts: recognizedTexts ?? self.recognizedTexts,
            isValid: isValid,
            validationReason: validationReason,
            chosenPanelRect: replacePanelRect ? chosenPanelRect : (chosenPanelRect ?? self.chosenPanelRect),
            deskewDegrees: deskewDegrees,
            fieldSegments: fieldSegments ?? self.fieldSegments,
            outcome: outcome ?? self.outcome,
            attempts: attempts ?? self.attempts,
            stepArtifacts: stepArtifacts ?? self.stepArtifacts,
            stepSlotProvenance: stepSlotProvenance ?? self.stepSlotProvenance
        )
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

extension CoreMLStepInput {
    /// Preferred panel input id for built-in model crops (#797): `"panel"` when that
    /// artifact is a `.panelRect`; otherwise the lexicographically least key among
    /// `.panelRect` inputs.
    var preferredPanelInputID: String? {
        if case .panelRect = artifacts["panel"] {
            return "panel"
        }
        return artifacts.keys.sorted().first { key in
            if case .panelRect = artifacts[key] { return true }
            return false
        }
    }

    /// Crop for built-in model runners using ``preferredPanelInputID``.
    var modelImage: CGImage {
        guard
            let panelID = preferredPanelInputID,
            case .panelRect(let panel) = artifacts[panelID]
        else {
            return image
        }
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let rect = CGRect(
            x: CGFloat(panel.x) * width,
            y: CGFloat(panel.y) * height,
            width: CGFloat(panel.width) * width,
            height: CGFloat(panel.height) * height
        ).integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        return image.cropping(to: rect) ?? image
    }
}

private extension Array where Element == Float {
    var average: Float {
        isEmpty ? 0 : reduce(0, +) / Float(count)
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        let components = self.components
        return TimeInterval(components.seconds)
            + TimeInterval(components.attoseconds) / 1_000_000_000_000_000_000
    }
}

#if canImport(CoreML)
private extension MLFeatureProvider {
    func stringValue(preferredNames: [String]) -> String? {
        let names = preferredNames + featureNames.sorted()
        return names.lazy
            .compactMap { self.featureValue(for: $0) }
            .first(where: { $0.type == .string })?
            .stringValue
    }

    func floatValue(preferredNames: [String]) -> Float? {
        let names = preferredNames + featureNames.sorted()
        guard let value = names.lazy.compactMap({ self.featureValue(for: $0) }).first(
            where: { $0.type == .double || $0.type == .int64 }
        ) else {
            return nil
        }
        return value.type == .double ? Float(value.doubleValue) : Float(value.int64Value)
    }
}

private final class SendableMLModel: @unchecked Sendable {
    let value: MLModel

    init(_ value: MLModel) {
        self.value = value
    }
}

private extension CGImage {
    func pixelBuffer(width: Int, height: Int) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attributes: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]
        guard CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &buffer
        ) == kCVReturnSuccess, let buffer else {
            return nil
        }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
                | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return nil
        }
        context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }
}
#endif
