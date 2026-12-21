//
//  OCRService.swift
//  SixLayerFramework
//
//  OCR Service - Business Logic Layer
//  Proper separation of concerns with async/await patterns
//

import Foundation
import SwiftUI

#if canImport(Vision) && !os(watchOS)
import Vision
#endif

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - OCR Error Types

/// OCR-specific error types
public enum OCRError: Error, LocalizedError {
    case visionUnavailable
    case invalidImage
    case noTextFound
    case processingFailed
    case unsupportedPlatform
    
    public var errorDescription: String? {
        let i18n = InternationalizationService()
        switch self {
        case .visionUnavailable:
            return i18n.localizedString(for: "SixLayerFramework.ocr.visionUnavailable")
        case .invalidImage:
            return i18n.localizedString(for: "SixLayerFramework.ocr.invalidImage")
        case .noTextFound:
            return i18n.localizedString(for: "SixLayerFramework.ocr.noTextFound")
        case .processingFailed:
            return i18n.localizedString(for: "SixLayerFramework.ocr.processingFailed")
        case .unsupportedPlatform:
            return i18n.localizedString(for: "SixLayerFramework.ocr.unsupportedPlatform")
        }
    }
}

// MARK: - OCR Service Protocol

/// Protocol defining OCR service capabilities
public protocol OCRServiceProtocol: Sendable {
    /// Process an image for text recognition
    func processImage(
        _ image: PlatformImage,
        context: OCRContext,
        strategy: OCRStrategy
    ) async throws -> OCRResult
    
    /// Check if OCR is available on current platform
    var isAvailable: Bool { get }
    
    /// Get platform-specific OCR capabilities
    var capabilities: OCRCapabilities { get }
}

// MARK: - OCR Capabilities

/// Platform-specific OCR capabilities
public struct OCRCapabilities {
    public let supportsVision: Bool
    public let supportedLanguages: [OCRLanguage]
    public let supportedTextTypes: [TextType]
    public let maxImageSize: CGSize
    public let processingTimeEstimate: TimeInterval
    
    public init(
        supportsVision: Bool,
        supportedLanguages: [OCRLanguage],
        supportedTextTypes: [TextType],
        maxImageSize: CGSize,
        processingTimeEstimate: TimeInterval
    ) {
        self.supportsVision = supportsVision
        self.supportedLanguages = supportedLanguages
        self.supportedTextTypes = supportedTextTypes
        self.maxImageSize = maxImageSize
        self.processingTimeEstimate = processingTimeEstimate
    }
}

/// Single-resume claim for a Vision `CheckedContinuation`.
///
/// `VNImageRequestHandler.perform` can invoke the request completion and then throw.
/// Resuming the same continuation from both paths traps the process.
/// The first claim wins. A later claim is ignored.
final class VisionContinuationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}

/// Runs a Vision `perform` whose completion and thrown error both try to resume.
///
/// The first claim wins. A later claim does not call `onResume` (#574).
func runVisionRequest<T>(
    onResume: @escaping (Result<T, Error>) -> Void,
    perform: (_ resume: @escaping (Result<T, Error>) -> Void) throws -> Void
) {
    let gate = VisionContinuationGate()
    let resume: (Result<T, Error>) -> Void = { result in
        guard gate.claim() else { return }
        onResume(result)
    }
    do {
        try perform(resume)
    } catch {
        guard gate.claim() else { return }
        onResume(.failure(error))
    }
}

// MARK: - OCR Service Implementation

/// Vision read substituted for `VNRecognizeTextRequest` while testing structured extraction (#800).
protocol StructuredVisionReading: Sendable {
    func read(context: OCRContext) async throws -> (result: OCRResult, recognizedLineTexts: [String])
}

/// Main OCR service implementation
public class OCRService: OCRServiceProtocol, @unchecked Sendable {
    
    // MARK: - Properties
    
    public var isAvailable: Bool {
        return isVisionOCRAvailable()
    }
    
    public var capabilities: OCRCapabilities {
        return getOCRCapabilities()
    }
    
    // MARK: - Initialization
    
    /// Hints source for `.hints`-driven extraction (#714). Default matches pre-injection behavior.
    private let hintsLoader: DataHintsLoader

    public init(hintsLoader: DataHintsLoader = FileBasedDataHintsLoader.standard) {
        self.hintsLoader = hintsLoader
    }

    /// Counts `VNRecognizeTextRequest` values created by this instance.
    private(set) var visionTextRecognitionRequestCount = 0

    /// Reverse-geocode for optional capture-region guidance (#631). Tests inject a Fixed resolver.
    var captureRegionResolver: OCRCaptureRegionResolving = CLGeocoderOCRCaptureRegionResolver()

    /// When set, Vision structured extraction uses this read instead of `VNRecognizeTextRequest`.
    /// Production leaves it nil. Tests use it to observe ``processStructuredExtraction`` (#800).
    var structuredVisionReader: (any StructuredVisionReading)?

    /// Optional EXIF GPS → capture region via `image.exif.gpsLocation` (#631). Never required.
    func contextEnrichedFromCaptureGPS(
        _ context: OCRContext,
        image: PlatformImage
    ) async -> OCRContext {
        await OCRDecimalLocale.contextByApplyingCaptureGPS(
            context,
            location: image.exif.gpsLocation,
            resolver: captureRegionResolver
        )
    }
    
    
    // MARK: - Public Methods
    
    /// Process an image for text recognition
    public func processImage(
        _ image: PlatformImage,
        context: OCRContext,
        strategy: OCRStrategy
    ) async throws -> OCRResult {
        if strategy.processingMode == .step {
            return try await processStepSequence(image, context: context)
        }
        if strategy.processingMode == .ssocr {
            guard let cgImage = getCGImage(from: image) else {
                throw OCRError.invalidImage
            }
            // Localize the digit panel so production full/resized pump frames
            // can feed .ssocr without a hand-tuned crop (#596).
            return await SevenSegmentOCR.decode(
                cgImage: cgImage,
                deskewMaximumDegrees: context.segmentDeskewMaximumDegrees,
                localizeDigitPanel: true,
                concurrencyLimit: context.concurrencyLimit,
                attemptDetail: context.attemptDetail
            )
        }
        return try await performVisionOCRIfAvailable(
            image: image,
            context: context,
            strategy: strategy
        ).result
    }
    
    /// Process an image for structured data extraction
    public func processStructuredExtraction(
        _ image: PlatformImage,
        context: OCRContext
    ) async throws -> OCRResult {
        // Optional EXIF GPS → capture region for decimal locale (#631). Never required.
        let context = await contextEnrichedFromCaptureGPS(context, image: image)
        if context.processingMode == .step {
            return try await processStepSequence(image, context: context)
        }
        if context.processingMode == .ssocr {
            return try await processSevenSegmentStructured(image, context: context)
        }
        let visionOutcome: (result: OCRResult, recognizedLineTexts: [String])
        if let structuredVisionReader {
            visionOutcome = try await structuredVisionReader.read(context: context)
        } else {
            let structuredStrategy = OCRStrategy(
                supportedTextTypes: context.visionStrategySupportedTextTypes,
                supportedLanguages: [context.language],
                processingMode: context.processingMode
            )
            visionOutcome = try await performVisionOCRIfAvailable(
                image: image,
                context: context,
                strategy: structuredStrategy
            )
        }
        let baseResult = visionOutcome.result
        let recognitionLines = recognitionLines(
            texts: visionOutcome.recognizedLineTexts,
            boundingBoxes: baseResult.boundingBoxes
        )
        let pipeline = structuredExtractionOutcome(
            from: baseResult,
            context: context,
            recognitionLines: recognitionLines
        )
        let structuredValues = Set(
            pipeline.structuredData.values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        )
        let uncategorized = OCRUncategorizedExtractionBuilder.build(
            recognizedLines: visionOutcome.recognizedLineTexts,
            structuredValues: structuredValues
        )
        
        return OCRResult(
            extractedText: baseResult.extractedText,
            confidence: baseResult.confidence,
            boundingBoxes: baseResult.boundingBoxes,
            textTypes: baseResult.textTypes,
            processingTime: baseResult.processingTime,
            language: baseResult.language,
            structuredData: pipeline.structuredData,
            extractionConfidence: pipeline.extractionConfidence,
            missingRequiredFields: pipeline.missingRequiredFields,
            adjustedFields: pipeline.adjustedFields,
            uncategorizedExtractions: uncategorized,
            recognizedTexts: baseResult.recognizedTexts,
            chosenPanelRect: baseResult.chosenPanelRect,
            deskewDegrees: baseResult.deskewDegrees,
            fieldSegments: pipeline.fieldSegments,
            outcome: baseResult.outcome,
            attempts: baseResult.attempts,
            stepArtifacts: baseResult.stepArtifacts,
            stepSlotProvenance: baseResult.stepSlotProvenance
        )
    }

    private func processStepSequence(
        _ image: PlatformImage,
        context: OCRContext
    ) async throws -> OCRResult {
        guard let sequence = context.stepSequence else {
            throw CoreMLStepSequenceError.missingSequence
        }
        guard let cgImage = getCGImage(from: image) else {
            throw OCRError.invalidImage
        }
        return try await sequence.execute(
            image: cgImage,
            fillFromMode: { [self] mode, _ in
                guard mode != .step else {
                    throw CoreMLStepSequenceError.invalidFillMode
                }
                return try await processImage(
                    image,
                    context: context,
                    strategy: OCRStrategy(
                        supportedTextTypes: context.visionStrategySupportedTextTypes,
                        supportedLanguages: [context.language],
                        processingMode: mode
                    )
                )
            },
            attemptDetail: context.attemptDetail
        )
    }

    private func processSevenSegmentStructured(
        _ image: PlatformImage,
        context: OCRContext
    ) async throws -> OCRResult {
        guard let cgImage = getCGImage(from: image) else {
            throw OCRError.invalidImage
        }
        let decoded = await SevenSegmentOCR.decode(
            cgImage: cgImage,
            deskewMaximumDegrees: context.segmentDeskewMaximumDegrees,
            localizeDigitPanel: true,
            concurrencyLimit: context.concurrencyLimit,
            attemptDetail: context.attemptDetail
        )
        var labels = context.suppliedLabelFragments
        if labels.isEmpty {
            labels = await recognizeLabelFragments(cgImage: cgImage, context: context)
        }
        let segments = decoded.recognizedTexts.filter { $0.role == .segment }
        let merged = OCRSegmentLabelBinding.merge(segments: segments, labels: labels)
        let base = OCRResult(
            extractedText: decoded.extractedText,
            confidence: decoded.confidence,
            boundingBoxes: segments.map(\.boundingBox),
            textTypes: decoded.textTypes,
            language: context.language,
            recognizedTexts: merged,
            chosenPanelRect: decoded.chosenPanelRect,
            deskewDegrees: decoded.deskewDegrees,
            outcome: decoded.outcome,
            attempts: decoded.attempts
        )
        let pipeline = structuredExtractionOutcome(
            from: base,
            context: context,
            recognitionLines: merged
        )
        let structuredValues = Set(
            pipeline.structuredData.values
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        let uncategorized = OCRUncategorizedExtractionBuilder.build(
            recognizedLines: merged.map(\.text),
            structuredValues: structuredValues
        )
        return OCRResult(
            extractedText: base.extractedText,
            confidence: base.confidence,
            boundingBoxes: base.boundingBoxes,
            textTypes: base.textTypes,
            language: context.language,
            structuredData: pipeline.structuredData,
            extractionConfidence: pipeline.extractionConfidence,
            missingRequiredFields: pipeline.missingRequiredFields,
            adjustedFields: pipeline.adjustedFields,
            uncategorizedExtractions: uncategorized,
            recognizedTexts: merged,
            chosenPanelRect: decoded.chosenPanelRect,
            deskewDegrees: decoded.deskewDegrees,
            fieldSegments: pipeline.fieldSegments,
            outcome: decoded.outcome,
            attempts: decoded.attempts
        )
    }
    
    private func performVisionOCRIfAvailable(
        image: PlatformImage,
        context: OCRContext,
        strategy: OCRStrategy
    ) async throws -> (result: OCRResult, recognizedLineTexts: [String]) {
        guard isAvailable else {
            throw OCRError.visionUnavailable
        }
        guard let cgImage = getCGImage(from: image) else {
            throw OCRError.invalidImage
        }
        #if canImport(Vision) && !os(watchOS)
        return try await performVisionOCR(
            cgImage: cgImage,
            context: context,
            strategy: strategy
        )
        #else
        throw OCRError.unsupportedPlatform
        #endif
    }
    
    // MARK: - Structured Extraction
    
    /// Pipeline result plus the segment each hints field was bound to (#720).
    internal struct StructuredExtractionOutcome {
        let structuredData: [String: String]
        let adjustedFields: [String: String]
        let extractionConfidence: Float
        let missingRequiredFields: [String]
        let fieldSegments: [String: OCRFieldSegment]
    }

    /// Applies hints-based structured extraction to existing OCR text (unit tests and pipeline reuse).
    internal func applyStructuredExtraction(
        from baseResult: OCRResult,
        context: OCRContext,
        recognitionLines: [OCRRecognitionLine]? = nil
    ) -> (
        structuredData: [String: String],
        adjustedFields: [String: String],
        extractionConfidence: Float,
        missingRequiredFields: [String]
    ) {
        let outcome = structuredExtractionOutcome(
            from: baseResult,
            context: context,
            recognitionLines: recognitionLines
        )
        return (outcome.structuredData, outcome.adjustedFields, outcome.extractionConfidence, outcome.missingRequiredFields)
    }

    /// Full structured extraction outcome, including segment boxes for bound fields (#720).
    internal func structuredExtractionOutcome(
        from baseResult: OCRResult,
        context: OCRContext,
        recognitionLines: [OCRRecognitionLine]? = nil
    ) -> StructuredExtractionOutcome {
        let extracted = extractStructuredData(
            from: baseResult,
            context: context,
            recognitionLines: recognitionLines
        )
        var structuredData = extracted.data
        var fieldSegments = extracted.segments
        var adjustedFields: [String: String] = [:]
        
        let (correctedData, decimalAdjustments) = correctDecimalPlacement(in: structuredData, context: context)
        structuredData = correctedData
        adjustedFields.merge(decimalAdjustments) { _, new in new }
        applyAdjustmentDiscount(to: &fieldSegments, adjustedFieldIds: decimalAdjustments.keys)
        
        let (validatedData, rangeWarnings) = validateFieldRanges(in: structuredData, context: context)
        structuredData = validatedData
        adjustedFields.merge(rangeWarnings) { existing, new in
            "\(existing). \(new)"
        }
        
        if context.extractionMode == .automatic || context.extractionMode == .hybrid {
            let (calculatedData, calculatedAdjustments) = applyCalculationGroups(
                to: structuredData,
                context: context,
                fieldSegments: &fieldSegments,
                fallbackConfidence: baseResult.confidence
            )
            structuredData = calculatedData
            adjustedFields.merge(calculatedAdjustments) { _, new in new }
        }
        
        var extractionConfidence = calculateExtractionConfidence(structuredData, context: context)
        if adjustedFields.values.contains(where: { $0.contains("no retail-plausible pair") }) {
            extractionConfidence = min(extractionConfidence, 0.5)
        }
        let missingFields = findMissingRequiredFields(structuredData, context: context)
        return StructuredExtractionOutcome(
            structuredData: structuredData,
            adjustedFields: adjustedFields,
            extractionConfidence: extractionConfidence,
            missingRequiredFields: missingFields,
            fieldSegments: fieldSegments
        )
    }
    
    private func recognitionLines(texts: [String], boundingBoxes: [CGRect]) -> [OCRRecognitionLine]? {
        guard !texts.isEmpty, texts.count == boundingBoxes.count else { return nil }
        return zip(texts, boundingBoxes).map { OCRRecognitionLine(text: $0.0, boundingBox: $0.1) }
    }
    
    // MARK: - Structured Extraction Helper Methods
    
    private func extractStructuredData(
        from result: OCRResult,
        context: OCRContext,
        recognitionLines: [OCRRecognitionLine]? = nil
    ) -> (data: [String: String], segments: [String: OCRFieldSegment]) {
        let patterns = getPatterns(for: context)
        if let recognitionLines, recognitionLines.contains(where: { $0.role == .segment }) {
            let segments = OCRSegmentLabelBinding.assignSegments(fragments: recognitionLines, patterns: patterns)
            return (segments.mapValues(\.text), segments)
        }
        let data = OCRLabelAnchoredExtraction.extract(
            from: result.extractedText,
            patterns: patterns,
            recognitionLines: recognitionLines
        )
        return (data, [:])
    }
    
    private func getPatterns(for context: OCRContext) -> [String: String] {
        var patterns: [String: String] = [:]
        
        // Automatically load hints file if extractionMode is automatic or hybrid
        if context.extractionMode == .automatic || context.extractionMode == .hybrid {
            let hintsPatterns = loadHintsPatterns(for: context)
            // Hints file patterns are the base patterns
            for (key, value) in hintsPatterns {
                patterns[key] = value
            }
        }
        
        // Override with custom hints if provided (highest priority)
        for (key, value) in context.extractionHints {
            patterns[key] = value
        }
        
        // Only extract fields that are explicitly requested via extractionHints
        // This prevents extracting unwanted fields and makes intent clear
        // With calculation groups, fields can't be "required" since any subset can calculate the rest
        if !context.extractionHints.isEmpty {
            var filteredPatterns: [String: String] = [:]
            for (key, value) in patterns {
                if context.extractionHints.keys.contains(key) {
                    filteredPatterns[key] = value
                }
            }
            return filteredPatterns
        }
        
        return patterns
    }
    
    /// Load hints file and convert ocrHints to regex patterns.
    /// Internal so unit tests can observe hint→regex conversion (#382).
    func loadHintsPatterns(for context: OCRContext) -> [String: String] {
        // Use entityName from context - projects specify which data model's hints to use
        // If nil, return empty patterns (developer opted out of hints-based extraction)
        guard let entityName = context.entityName else {
            return [:] // No hints file loading - developer doesn't need/want hints
        }
        
        let hintsResult = hintsLoader.loadHintsResult(for: entityName, locale: OCRDecimalLocale.resolve(context: context))
        
        var patterns: [String: String] = [:]
        
        // Convert ocrHints to regex patterns
        for (fieldId, fieldHints) in hintsResult.fieldHints {
            if let ocrHints = fieldHints.ocrHints, !ocrHints.isEmpty {
                patterns[fieldId] = regexPattern(fromOCRHints: ocrHints)
            }
        }
        
        return patterns
    }

    /// Word hints use optional colon/equals; currency symbols allow optional space and words (#420 / #430).
    /// Each alternative is `(hint)(?:separator)(number)` so extraction can read adjacent capture groups.
    private func regexPattern(fromOCRHints ocrHints: [String]) -> String {
        let currencySymbols: Set<String> = ["$", "€", "£", "¥"]
        let hints = ocrHints
            .sorted { $0.count > $1.count }
            .map { (raw: $0, escaped: NSRegularExpression.escapedPattern(for: $0)) }
        func separator(for raw: String) -> String {
            currencySymbols.contains(raw)
                ? "\\s*(?:[A-Za-z]+\\s+)*"
                : "\\s*[:=]?\\s*"
        }
        let hintThenNumber = hints
            .map { "(\($0.escaped))(?:\(separator(for: $0.raw)))([\\d.,]+)" }
            .joined(separator: "|")
        let numberThenHint = hints
            .map { "([\\d.,]+)(?:\(separator(for: $0.raw)))(\($0.escaped))" }
            .joined(separator: "|")
        return "(?i)(?:\(hintThenNumber))|(?:\(numberThenHint))"
    }
    
    private func calculateExtractionConfidence(_ structuredData: [String: String], context: OCRContext) -> Float {
        guard !context.requiredFields.isEmpty else {
            return structuredData.isEmpty ? 0.0 : 1.0
        }
        
        let foundFields = context.requiredFields.filter { structuredData.keys.contains($0) }
        return Float(foundFields.count) / Float(context.requiredFields.count)
    }
    
    private func findMissingRequiredFields(_ structuredData: [String: String], context: OCRContext) -> [String] {
        return context.requiredFields.filter { !structuredData.keys.contains($0) }
    }
    
    /// Correct decimal placement in extracted values using expected ranges and calculation groups as heuristics
    /// If a value is outside its expected range and has no decimal point, try inserting decimals
    /// at various positions. Validate corrections using:
    /// 1. Direct range check (if expectedRange is defined)
    /// 2. Inferred range from calculation groups (if field has no explicit range but related fields do)
    /// 3. Calculation group validation (if related fields exist and have ranges)
    /// Returns: (corrected data, adjustments map: fieldId -> description)
    private func correctDecimalPlacement(in structuredData: [String: String], context: OCRContext) -> ([String: String], [String: String]) {
        var correctedData = structuredData
        var adjustments: [String: String] = [:]
        let locale = OCRDecimalLocale.resolve(context: context)
        
        // Get hints file data if entityName is provided
        var hintsRanges: [String: ValueRange] = [:]
        var hintsCalculationGroups: [String: [CalculationGroup]] = [:]
        var hintsFractionDigits: [String: Int] = [:]
        if let entityName = context.entityName {
            let hintsResult = hintsLoader.loadHintsResult(for: entityName, locale: locale)
            for (fieldId, fieldHints) in hintsResult.fieldHints {
                if let range = fieldHints.expectedRange {
                    hintsRanges[fieldId] = range
                }
                if let groups = fieldHints.calculationGroups {
                    hintsCalculationGroups[fieldId] = groups
                }
                if let count = fieldHints.fractionDigits {
                    hintsFractionDigits[fieldId] = count
                }
            }
        }
        // Runtime override wins over hints-file fraction digits (#678).
        if let overrides = context.fieldFractionDigits {
            for (fieldId, count) in overrides {
                hintsFractionDigits[fieldId] = count
            }
        }
        
        let jointResult = OCRJointDecimalCorrection.apply(
            to: correctedData,
            hintsRanges: hintsRanges,
            hintsCalculationGroups: hintsCalculationGroups,
            context: context
        )
        correctedData = jointResult.structuredData
        adjustments.merge(jointResult.adjustments) { _, new in new }
        let jointBlockedFields = jointResult.fieldsBlockedFromPerFieldCorrection
        
        // Infer ranges for fields that don't have explicit ranges but have calculation groups
        // Example: totalCost = pricePerGallon * gallons
        // If pricePerGallon has range 0-10 and gallons has range 0-32, then totalCost inferred range is 0-320
        let inferredRanges = inferRangesFromCalculationGroups(
            hintsRanges: hintsRanges,
            hintsCalculationGroups: hintsCalculationGroups,
            context: context
        )
        
        // Merge explicit and inferred ranges (explicit takes precedence)
        var allRanges = inferredRanges
        for (fieldId, range) in hintsRanges {
            allRanges[fieldId] = range // Explicit ranges override inferred
        }
        // Runtime overrides take highest precedence
        if let overrideRanges = context.fieldRanges {
            for (fieldId, range) in overrideRanges {
                allRanges[fieldId] = range
            }
        }
        
        // Try to correct each extracted value
        for (fieldId, valueString) in correctedData {
            if adjustments[fieldId] != nil || jointBlockedFields.contains(fieldId) {
                continue
            }
            guard OCRJointDecimalCorrection.valueNeedsDecimalPlacement(valueString, language: context.language) else {
                continue
            }
            
            // Try to parse as integer (no decimals)
            guard let intValue = Int(valueString) else {
                continue // Not a numeric value
            }
            
            // Get range: override first, then hints file
            let range: ValueRange?
            if let overrideRange = context.fieldRanges?[fieldId] {
                range = overrideRange
            } else {
                range = hintsRanges[fieldId]
            }
            
            let doubleValue = Double(intValue)
            
            // If value is already in range, no correction needed
            if let range = range, range.contains(doubleValue) {
                continue
            }
            
            // Try inserting decimal point at various positions
            // For "3288", try: "32.88", "3.288", "328.8", "3288.0"
            let valueChars = Array(valueString)
            var candidateCorrections: [(value: String, score: Double)] = []
            
            // Try decimal positions from right to left (most common: 2 decimal places)
            for decimalPos in 1..<valueChars.count {
                var correctedChars = valueChars
                correctedChars.insert(".", at: valueChars.count - decimalPos)
                let correctedString = String(correctedChars)
                
                guard let correctedValue = Double(correctedString) else {
                    continue
                }
                
                var score: Double = 0.0
                var isValid = false
                
                // Check 1: Direct range validation (if range is defined)
                if let range = range {
                    if range.contains(correctedValue) {
                        isValid = true
                        // Prefer values closer to average (if provided) or middle of range
                        let preferredValue: Double
                        if let average = context.fieldAverages?[fieldId] {
                            preferredValue = average
                        } else {
                            preferredValue = (range.min + range.max) / 2.0
                        }
                        let distance = abs(correctedValue - preferredValue)
                        let rangeSize = range.max - range.min
                        score += (1.0 - (distance / rangeSize)) * 10.0 // Up to 10 points
                    }
                } else {
                    // No direct range, but we can still try calculation validation
                    isValid = true // Allow it if calculation validation passes
                }

                // Check 1b: Prefer the configured fraction-digit shape (#678).
                if isValid, let preferredDigits = hintsFractionDigits[fieldId], decimalPos == preferredDigits {
                    score += Self.fractionDigitMatchScoreBonus
                }
                
                // Check 2: Calculation group validation
                // If this field is part of calculation groups, validate by calculating related fields
                if let groups = hintsCalculationGroups[fieldId] {
                    for group in groups {
                        // Check if we can calculate a related field using this correction
                        let testData = correctedData.merging([fieldId: correctedString]) { _, new in new }
                        
                        // Try to calculate each dependent field and check if result is in range
                        for dependentField in group.dependentFields {
                            if dependentField != fieldId, let dependentRange = allRanges[dependentField] {
                                // Try to calculate this dependent field using the corrected value
                                if let calculatedValue = evaluateCalculationGroupForField(
                                    fieldId: dependentField,
                                    group: group,
                                    fieldValues: testData,
                                    locale: locale
                                ) {
                                    if dependentRange.contains(calculatedValue) {
                                        isValid = true
                                        score += 5.0 // Bonus points for calculation validation
                                    }
                                }
                            }
                        }
                        
                        // Also check if other fields can calculate this corrected value
                        // (reverse calculation: if totalCost = pricePerGallon * gallons, and we have gallons and pricePerGallon,
                        //  we can verify the corrected totalCost matches)
                        if let calculatedValue = evaluateCalculationGroupForField(
                            fieldId: fieldId,
                            group: group,
                            fieldValues: testData,
                            locale: locale
                        ) {
                            // If calculation matches our corrected value (within tolerance), it's valid
                            if abs(calculatedValue - correctedValue) < 0.01 {
                                isValid = true
                                score += 5.0
                            }
                        }
                    }
                }
                
                if isValid {
                    candidateCorrections.append((correctedString, score))
                }
            }
            
            // Apply the best correction (highest score)
            if let bestCorrection = candidateCorrections.max(by: { $0.score < $1.score }) {
                let originalValue = valueString
                let correctedValue = bestCorrection.value
                correctedData[fieldId] = correctedValue
                adjustments[fieldId] = "Decimal point corrected: '\(originalValue)' → '\(correctedValue)' (inferred from expected range)"
            }
        }
        
        return (correctedData, adjustments)
    }

    /// Score bonus when a decimal-placement candidate matches preferred fraction digits (#678).
    fileprivate static let fractionDigitMatchScoreBonus: Double = 20
    
    /// Infer expected ranges for fields that don't have explicit ranges but have calculation groups
    /// Example: If totalCost = pricePerGallon * gallons, and we know:
    ///   - pricePerGallon range: 0-10
    ///   - gallons range: 0-32
    /// Then totalCost inferred range: 0-320 (10 * 32)
    private func inferRangesFromCalculationGroups(
        hintsRanges: [String: ValueRange],
        hintsCalculationGroups: [String: [CalculationGroup]],
        context: OCRContext
    ) -> [String: ValueRange] {
        var inferredRanges: [String: ValueRange] = [:]
        
        // Collect all calculation groups
        var allGroups: [(targetField: String, group: CalculationGroup)] = []
        for (_, groups) in hintsCalculationGroups {
            for group in groups {
                // Parse target field from formula: "target = expression"
                let parts = group.formula.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2 {
                    let targetField = parts[0]
                    allGroups.append((targetField: targetField, group: group))
                }
            }
        }
        
        // For each field that doesn't have an explicit range, try to infer from calculation groups
        for (targetField, group) in allGroups {
            // Skip if field already has explicit range
            if hintsRanges[targetField] != nil || context.fieldRanges?[targetField] != nil {
                continue
            }
            
            // Check if all dependent fields have ranges
            var dependentRanges: [String: ValueRange] = [:]
            for dependentField in group.dependentFields {
                if let range = hintsRanges[dependentField] ?? context.fieldRanges?[dependentField] {
                    dependentRanges[dependentField] = range
                } else {
                    // Missing range for a dependent field, can't infer
                    break
                }
            }
            
            // If we have ranges for all dependent fields, infer the target field's range
            if dependentRanges.count == group.dependentFields.count {
                if let inferredRange = calculateRangeFromFormula(
                    formula: group.formula,
                    targetField: targetField,
                    dependentRanges: dependentRanges
                ) {
                    inferredRanges[targetField] = inferredRange
                }
            }
        }
        
        return inferredRanges
    }
    
    /// Calculate the range for a target field based on a formula and dependent field ranges
    /// Supports basic operations: +, -, *, /
    /// Example: totalCost = pricePerGallon * gallons
    ///   If pricePerGallon: 0-10, gallons: 0-32
    ///   Then totalCost: 0-320 (min: 0*0, max: 10*32)
    private func calculateRangeFromFormula(
        formula: String,
        targetField: String,
        dependentRanges: [String: ValueRange]
    ) -> ValueRange? {
        // Parse the formula: "target = expression"
        let parts = formula.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, parts[0] == targetField else { return nil }
        
        let expression = parts[1]
        
        // Simple range calculation for basic operations
        // For multiplication: min = min1 * min2, max = max1 * max2 (if all positive)
        // For addition: min = min1 + min2, max = max1 + max2
        // For subtraction: min = min1 - max2, max = max1 - min2
        // For division: min = min1 / max2, max = max1 / min2 (if all positive)
        
        // Try to identify the operation and operands
        if expression.contains("*") {
            let operands = expression.split(separator: "*").map { $0.trimmingCharacters(in: .whitespaces) }
            if operands.count == 2,
               let range1 = dependentRanges[operands[0]],
               let range2 = dependentRanges[operands[1]] {
                // Multiplication: consider all combinations
                let combinations = [
                    range1.min * range2.min,
                    range1.min * range2.max,
                    range1.max * range2.min,
                    range1.max * range2.max
                ]
                return ValueRange(min: combinations.min()!, max: combinations.max()!)
            }
        } else if expression.contains("+") {
            let operands = expression.split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
            if operands.count == 2,
               let range1 = dependentRanges[operands[0]],
               let range2 = dependentRanges[operands[1]] {
                return ValueRange(min: range1.min + range2.min, max: range1.max + range2.max)
            }
        } else if expression.contains("-") {
            let operands = expression.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
            if operands.count == 2,
               let range1 = dependentRanges[operands[0]],
               let range2 = dependentRanges[operands[1]] {
                return ValueRange(min: range1.min - range2.max, max: range1.max - range2.min)
            }
        } else if expression.contains("/") {
            let operands = expression.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
            if operands.count == 2,
               let range1 = dependentRanges[operands[0]],
               let range2 = dependentRanges[operands[1]],
               range2.min > 0, range2.max > 0 { // Avoid division by zero
                // Division: consider all combinations
                let combinations = [
                    range1.min / range2.max,
                    range1.min / range2.min,
                    range1.max / range2.max,
                    range1.max / range2.min
                ]
                return ValueRange(min: combinations.min()!, max: combinations.max()!)
            }
        }
        
        return nil // Unsupported formula format
    }
    
    /// Evaluate a calculation group only when its formula target is `fieldId`.
    /// Uses the same locale decimal parse as `evaluateCalculationGroup` (#629, #630).
    private func evaluateCalculationGroupForField(
        fieldId: String,
        group: CalculationGroup,
        fieldValues: [String: String],
        locale: Locale
    ) -> Double? {
        let parts = group.formula.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, parts[0] == fieldId else { return nil }
        return evaluateCalculationGroup(group, fieldValues: fieldValues, locale: locale)
    }
    
    /// Validate extracted field values against expected ranges
    /// Expected ranges are GUIDELINES, not hard requirements
    /// Out-of-range values are kept but flagged as questionable
    /// Priority: context.fieldRanges (override) > hints file expectedRange
    /// Returns: (validated data, range warnings: fieldId -> description)
    private func validateFieldRanges(in structuredData: [String: String], context: OCRContext) -> ([String: String], [String: String]) {
        let validatedData = structuredData
        var rangeWarnings: [String: String] = [:]
        let locale = OCRDecimalLocale.resolve(context: context)
        
        // Get hints file ranges if entityName is provided
        var hintsRanges: [String: ValueRange] = [:]
        if let entityName = context.entityName {
            let hintsResult = hintsLoader.loadHintsResult(for: entityName, locale: locale)
            for (fieldId, fieldHints) in hintsResult.fieldHints {
                if let range = fieldHints.expectedRange {
                    hintsRanges[fieldId] = range
                }
            }
        }

        // Validate each extracted value
        for (fieldId, valueString) in structuredData {
            guard let numericValue = recognizedDecimal(valueString, locale: locale) else {
                continue // Not a numeric value, skip range validation
            }
            
            // Get range: override first, then hints file
            let range: ValueRange?
            if let overrideRange = context.fieldRanges?[fieldId] {
                range = overrideRange
            } else {
                range = hintsRanges[fieldId]
            }
            
            // Check if value is outside range or far from average (if provided)
            var shouldFlag = false
            var flagReason = ""
            
            if let range = range, !range.contains(numericValue) {
                // Outside expected range
                shouldFlag = true
                let rangeDescription = "\(range.min) - \(range.max)"
                
                // Check if calculation groups confirm this value (makes it less questionable)
                var confirmedByCalculation = false
                if let entityName = context.entityName {
                    let hintsResult = hintsLoader.loadHintsResult(for: entityName, locale: locale)
                    if let fieldHints = hintsResult.fieldHints[fieldId],
                       let calculationGroups = fieldHints.calculationGroups {
                        // Try to calculate this field from related fields
                        for group in calculationGroups {
                            if let calculatedValue = evaluateCalculationGroupForField(
                                fieldId: fieldId,
                                group: group,
                                fieldValues: structuredData,
                                locale: locale
                            ) {
                                // If calculated value matches extracted value (within tolerance), it's confirmed
                                if abs(calculatedValue - numericValue) < 0.01 {
                                    confirmedByCalculation = true
                                    break
                                }
                            }
                        }
                    }
                }
                
                if confirmedByCalculation {
                    flagReason = "Value '\(valueString)' is outside expected range (\(rangeDescription)), but confirmed by calculation. Please verify."
                } else {
                    flagReason = "Value '\(valueString)' is outside expected range (\(rangeDescription)). Please verify."
                }
            } else if let average = context.fieldAverages?[fieldId], average != 0 {
                // Within range, but check if far from average
                let deviation = abs(numericValue - average)
                let percentDeviation = (deviation / abs(average)) * 100.0
                // Flag when farther from the average than the configured percent gate (#679).
                if percentDeviation > context.resolvedFieldAverageMaxPercentDeviation {
                    shouldFlag = true
                    flagReason = "Value '\(valueString)' is within expected range but significantly different from typical value (\(String(format: "%.2f", average))). Deviation: \(String(format: "%.1f", percentDeviation))%. Please verify."
                }
            }
            
            if shouldFlag {
                rangeWarnings[fieldId] = flagReason
                // Note: We keep flagged values because:
                // 1. Expected ranges are guidelines, not absolute limits
                // 2. Calculation groups may confirm the value is correct
                // 3. Real-world scenarios may legitimately fall outside typical ranges
                // 4. Values far from average may still be correct (e.g., expensive gas in remote locations)
            }
        }
        
        return (validatedData, rangeWarnings)
    }
    
    /// Apply calculation groups to derive missing field values.
    /// Created fields get ``OCRFieldSegment/confidence`` = product of dependency
    /// confidences (#756); missing segment confidences fall back to `fallbackConfidence`.
    /// Returns: (calculated data, adjustments map: fieldId -> description)
    private func applyCalculationGroups(
        to structuredData: [String: String],
        context: OCRContext,
        fieldSegments: inout [String: OCRFieldSegment],
        fallbackConfidence: Float
    ) -> ([String: String], [String: String]) {
        var result = structuredData
        var adjustments: [String: String] = [:]
        
        // Use entityName from context - projects specify which data model's hints to use
        // If nil, return data unchanged (developer opted out of hints-based extraction)
        guard let entityName = context.entityName else {
            return (result, [:]) // No calculation groups - developer doesn't need/want hints
        }
        
        let locale = OCRDecimalLocale.resolve(context: context)
        let hintsResult = hintsLoader.loadHintsResult(for: entityName, locale: locale)
        
        // Collect all calculation groups, sorted by priority
        var allGroups: [(fieldId: String, group: CalculationGroup)] = []
        for (fieldId, fieldHints) in hintsResult.fieldHints {
            if let calculationGroups = fieldHints.calculationGroups {
                for group in calculationGroups {
                    allGroups.append((fieldId: fieldId, group: group))
                }
            }
        }
        
        // Sort by priority (lower number = higher priority)
        allGroups.sort { $0.group.priority < $1.group.priority }
        
        // Apply calculation groups in priority order
        // Only calculate fields that are explicitly requested via extractionHints
        // This prevents calculating unwanted fields when using hints files with many fields
        let requestedFields = Set(context.extractionHints.keys)
        let shouldFilterCalculations = !requestedFields.isEmpty
        
        for (_, group) in allGroups {
            let parts = group.formula.split(separator: "=", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard parts.count == 2 else { continue }
            let targetField = parts[0]
            
            if result[targetField] != nil {
                continue
            }
            
            if shouldFilterCalculations && !requestedFields.contains(targetField) {
                continue
            }
            
            let allDependenciesAvailable = group.dependentFields.allSatisfy { fieldId in
                result[fieldId] != nil
            }
            
            if allDependenciesAvailable {
                if let calculatedValue = evaluateCalculationGroup(
                    group,
                    fieldValues: result,
                    locale: locale
                ) {
                    let text = String(calculatedValue)
                    result[targetField] = text
                    let formula = group.formula
                    adjustments[targetField] = "Calculated from formula: \(formula) = \(String(format: "%.2f", calculatedValue))"
                    fieldSegments[targetField] = calculatedFieldSegment(
                        text: text,
                        dependentFields: group.dependentFields,
                        fieldSegments: fieldSegments,
                        fallbackConfidence: fallbackConfidence
                    )
                }
            }
        }
        
        return (result, adjustments)
    }

    /// Created-field confidence = product of dependency field confidences (#756).
    /// Uses `fallbackConfidence` when a dependency has no bound ``OCRFieldSegment``.
    private func calculatedFieldSegment(
        text: String,
        dependentFields: [String],
        fieldSegments: [String: OCRFieldSegment],
        fallbackConfidence: Float
    ) -> OCRFieldSegment {
        let inputConfidences = dependentFields.map { dep in
            fieldSegments[dep]?.confidence ?? fallbackConfidence
        }
        return OCRFieldSegment(
            text: text,
            boundingBox: .zero,
            confidence: OCRConfidenceComposition.product(of: inputConfidences)
        )
    }

    /// Discount bound field confidence after a value-changing adjustment (#756).
    private func applyAdjustmentDiscount(
        to fieldSegments: inout [String: OCRFieldSegment],
        adjustedFieldIds: Dictionary<String, String>.Keys
    ) {
        for fieldId in adjustedFieldIds {
            guard let segment = fieldSegments[fieldId] else { continue }
            fieldSegments[fieldId] = OCRFieldSegment(
                text: segment.text,
                boundingBox: segment.boundingBox,
                confidence: OCRConfidenceComposition.afterAdjustment(segment.confidence)
            )
        }
    }
    
    /// Evaluate a calculation group formula.
    /// A locale decimal such as `4,5` matches POSIX `4.5`. A grouping separator is removed
    /// only when it is not the decimal separator, so `1.234,5` stays one thousand (#629).
    func evaluateCalculationGroup(
        _ group: CalculationGroup,
        fieldValues: [String: String],
        locale: Locale
    ) -> Double? {
        let parts = group.formula.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }

        guard parts.count == 2 else { return nil }
        var processedExpression = parts[1]

        for fieldId in group.dependentFields {
            guard let valueString = fieldValues[fieldId],
                  let value = recognizedDecimal(valueString, locale: locale) else {
                return nil
            }
            // `String(Double)` is a POSIX literal, so the comma is not written back into the formula.
            processedExpression = processedExpression.replacingOccurrences(of: fieldId, with: String(value))
        }

        return evaluateMathExpression(processedExpression)
    }

    /// Finite number for recognized text. Shared with joint correction (#624 / #630 / #632).
    private func recognizedDecimal(_ text: String, locale: Locale) -> Double? {
        OCRDecimalLocale.parseRecognized(text, locale: locale)
    }
    
    /// Evaluate a simple mathematical expression (supports +, -, *, /, parentheses).
    /// Internal so unit tests can show a malformed formula returns nil instead of aborting.
    ///
    /// `NSExpression(format:)` throws an uncaught ObjC exception on invalid syntax
    /// (`2.0%3.0`, `*3.25`, `""`). Only arithmetic text is passed through.
    func evaluateMathExpression(_ expression: String) -> Double? {
        let cleanedExpression = expression.replacingOccurrences(of: " ", with: "")
        guard !cleanedExpression.isEmpty, SafeArithmeticExpression.isSafe(cleanedExpression) else { return nil }
        let expr = NSExpression(format: cleanedExpression)
        if let result = expr.expressionValue(with: nil, context: nil) as? Double {
            return result
        } else if let result = expr.expressionValue(with: nil, context: nil) as? Int {
            return Double(result)
        }
        return nil
    }

    private func getFieldName(for textType: TextType) -> String {
        switch textType {
        case .price:
            return "price"
        case .date:
            return "date"
        case .number:
            return "number"
        case .name:
            return "name"
        case .idNumber:
            return "idNumber"
        case .stationName:
            return "stationName"
        case .total:
            return "total"
        case .vendor:
            return "vendor"
        case .expiryDate:
            return "expiryDate"
        case .quantity:
            return "quantity"
        case .unit:
            return "unit"
        case .currency:
            return "currency"
        case .percentage:
            return "percentage"
        case .postalCode:
            return "postalCode"
        case .state:
            return "state"
        case .country:
            return "country"
        case .general:
            return "general"
        case .address:
            return "address"
        case .email:
            return "email"
        case .phone:
            return "phone"
        case .url:
            return "url"
        }
    }
    
    // MARK: - Private Methods
    
    #if canImport(Vision) && !os(watchOS)
    private func performVisionOCR(
        cgImage: CGImage,
        context: OCRContext,
        strategy: OCRStrategy
    ) async throws -> (result: OCRResult, recognizedLineTexts: [String]) {
        let started = ContinuousClock.now
        return try await withCheckedThrowingContinuation { continuation in
            runVisionRequest(onResume: { continuation.resume(with: $0) }) { resume in
                self.visionTextRecognitionRequestCount += 1
                let request = VNRecognizeTextRequest { request, error in
                    if let error = error {
                        resume(.failure(error))
                        return
                    }

                    guard let observations = request.results as? [VNRecognizedTextObservation] else {
                        resume(.failure(OCRError.noTextFound))
                        return
                    }

                    let duration = OCRVisionAttemptLedger.timeInterval(started.duration(to: .now))
                    let outcome = self.processVisionResults(
                        observations: observations,
                        context: context,
                        strategy: strategy,
                        duration: duration
                    )
                    resume(.success(outcome))
                }

                configureVisionRequest(request, context: context, strategy: strategy)

                let handler = VNImageRequestHandler(cgImage: cgImage)
                try handler.perform([request])
            }
        }
    }
    
    private func configureVisionRequest(
        _ request: VNRecognizeTextRequest,
        context: OCRContext,
        strategy: OCRStrategy
    ) {
        // Configure recognition level
        switch strategy.processingMode {
        case .fast, .standard, .accurate, .neural, .ssocr, .step:
            switch strategy.processingMode.serviceVisionRecognition {
            case .fast:
                request.recognitionLevel = .fast
            case .accurate:
                request.recognitionLevel = .accurate
            case nil:
                break
            }
        }
        
        // Configure language
        request.recognitionLanguages = [context.language.rawValue]
        
        // Configure text types
        if !strategy.supportedTextTypes.isEmpty {
            // Vision framework automatically detects text types
            // We'll filter results based on our text types
        }
        
        request.minimumTextHeight = context.visionMinimumTextHeight
    }
    
    private func processVisionResults(
        observations: [VNRecognizedTextObservation],
        context: OCRContext,
        strategy: OCRStrategy,
        duration: TimeInterval? = nil
    ) -> (result: OCRResult, recognizedLineTexts: [String]) {
        
        // Sort observations by position (top to bottom, left to right) for proper reading order
        // Vision returns observations in arbitrary order, not reading order
        // Vision uses normalized coordinates where (0,0) is bottom-left, Y increases upward
        // So higher Y = higher on screen = should come first in reading order
        let sortedObservations = observations.sorted { obs1, obs2 in
            let box1 = obs1.boundingBox
            let box2 = obs2.boundingBox
            // First sort by Y coordinate (top to bottom) - higher Y = higher on screen
            if abs(box1.origin.y - box2.origin.y) > 0.05 { // Different rows (5% threshold)
                return box1.origin.y > box2.origin.y // Higher Y = higher on screen = comes first
            }
            // Same row: sort by X coordinate (left to right)
            return box1.origin.x < box2.origin.x
        }
        
        var extractedText = ""
        var recognizedLineTexts: [String] = []
        var boundingBoxes: [CGRect] = []
        var textTypes: [TextType: String] = [:]
        var totalConfidence: Float = 0.0
        var validObservations = 0
        
        for observation in sortedObservations {
            // Get top candidate, but also check multiple candidates for better accuracy
            // Sometimes the top candidate misses decimal points or labels
            let candidates = observation.topCandidates(3) // Get top 3 candidates
            
            guard let topCandidate = candidates.first else { continue }
            
            // Try to find a candidate with decimal points if available
            var bestCandidate = topCandidate
            for candidate in candidates {
                // Prefer candidates that have decimal points or more complete text
                if candidate.string.contains(".") || candidate.string.count > bestCandidate.string.count {
                    if candidate.confidence >= context.confidenceThreshold {
                        bestCandidate = candidate
                        break
                    }
                }
            }
            
            let text = bestCandidate.string
            let confidence = bestCandidate.confidence
            
            // Check confidence threshold
            guard confidence >= context.confidenceThreshold else { continue }
            
            // Filter by text types if specified
            if !strategy.supportedTextTypes.isEmpty {
                let detectedType = OCRTextTypeInference.inferredType(for: text)
                guard strategy.supportedTextTypes.contains(detectedType) else { continue }
            }
            
            extractedText += text + " "
            recognizedLineTexts.append(text)
            boundingBoxes.append(observation.boundingBox)
            textTypes[OCRTextTypeInference.inferredType(for: text)] = text
            
            totalConfidence += confidence
            validObservations += 1
        }
        
        // Calculate average confidence
        let averageConfidence = validObservations > 0 ? totalConfidence / Float(validObservations) : 0.0
        
        let result = OCRResult(
            extractedText: extractedText.trimmingCharacters(in: .whitespacesAndNewlines),
            confidence: averageConfidence,
            boundingBoxes: boundingBoxes,
            textTypes: textTypes,
            processingTime: duration ?? 0.0,
            language: context.language,
            uncategorizedExtractions: []
        ).attachingVisionAttempt(
            mode: strategy.processingMode,
            duration: duration,
            attemptDetail: context.attemptDetail
        )
        return (result, recognizedLineTexts)
    }
    #endif
    
    private func recognizeLabelFragments(cgImage: CGImage, context: OCRContext) async -> [OCRRecognizedText] {
        #if canImport(Vision) && !os(watchOS)
        do {
            return try await withCheckedThrowingContinuation { continuation in
                runVisionRequest(onResume: { continuation.resume(with: $0) }) { resume in
                    self.visionTextRecognitionRequestCount += 1
                    let request = VNRecognizeTextRequest { request, error in
                        if error != nil {
                            resume(.success([]))
                            return
                        }
                        let observations = request.results as? [VNRecognizedTextObservation] ?? []
                        let labels = observations.compactMap { observation -> OCRRecognizedText? in
                            guard let candidate = observation.topCandidates(1).first else { return nil }
                            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !text.isEmpty else { return nil }
                            return OCRRecognizedText(
                                text: text,
                                boundingBox: observation.boundingBox,
                                confidence: candidate.confidence,
                                role: .label
                            )
                        }
                        resume(.success(labels))
                    }
                    switch context.labelProcessingMode.labelPassVisionRecognition {
                    case .fast:
                        request.recognitionLevel = .fast
                    case .accurate:
                        request.recognitionLevel = .accurate
                    }
                    request.usesLanguageCorrection = false
                    request.recognitionLanguages = [context.language.rawValue]
                    request.minimumTextHeight = context.visionMinimumTextHeight
                    let handler = VNImageRequestHandler(cgImage: cgImage)
                    try handler.perform([request])
                }
            }
        } catch {
            return []
        }
        #else
        return []
        #endif
    }

    private func getCGImage(from image: PlatformImage) -> CGImage? {
        image.orientedCGImage()
    }
    
    private func getOCRCapabilities() -> OCRCapabilities {
        #if canImport(Vision)
        #if os(iOS)
        if #available(iOS 11.0, *) {
            return OCRCapabilities(
                supportsVision: true,
                supportedLanguages: [.english, .spanish, .french, .german, .italian, .portuguese, .chinese, .japanese, .korean, .arabic, .russian],
                supportedTextTypes: TextType.allCases,
                maxImageSize: CGSize(width: 4096, height: 4096),
                processingTimeEstimate: 2.0
            )
        }
        #elseif os(macOS)
        if #available(macOS 10.15, *) {
            return OCRCapabilities(
                supportsVision: true,
                supportedLanguages: [.english, .spanish, .french, .german, .italian, .portuguese, .chinese, .japanese, .korean, .arabic, .russian],
                supportedTextTypes: TextType.allCases,
                maxImageSize: CGSize(width: 8192, height: 8192),
                processingTimeEstimate: 1.5
            )
        }
        #endif
        #endif
        
        return OCRCapabilities(
            supportsVision: false,
            supportedLanguages: [],
            supportedTextTypes: [],
            maxImageSize: .zero,
            processingTimeEstimate: 0.0
        )
    }
}

/// OCR service capabilities for `platform`.
///
/// Stub for #816: still reports Vision only on iOS and macOS.
func ocrServiceCapabilities(on platform: SixLayerPlatform) -> OCRCapabilities {
    switch platform {
    case .iOS:
        return OCRCapabilities(
            supportsVision: true,
            supportedLanguages: [.english, .spanish, .french, .german, .italian, .portuguese, .chinese, .japanese, .korean, .arabic, .russian],
            supportedTextTypes: TextType.allCases,
            maxImageSize: CGSize(width: 4096, height: 4096),
            processingTimeEstimate: 2.0
        )
    case .macOS:
        return OCRCapabilities(
            supportsVision: true,
            supportedLanguages: [.english, .spanish, .french, .german, .italian, .portuguese, .chinese, .japanese, .korean, .arabic, .russian],
            supportedTextTypes: TextType.allCases,
            maxImageSize: CGSize(width: 8192, height: 8192),
            processingTimeEstimate: 1.5
        )
    case .tvOS, .visionOS, .watchOS:
        return OCRCapabilities(
            supportsVision: false,
            supportedLanguages: [],
            supportedTextTypes: [],
            maxImageSize: .zero,
            processingTimeEstimate: 0.0
        )
    }
}

// MARK: - Mock OCR Service

/// Mock OCR service for testing
/// COMMENTED OUT: Force tests to use real Vision framework
/*
public class MockOCRService: OCRServiceProtocol {
    
    public var isAvailable: Bool = true
    
    public var capabilities: OCRCapabilities {
        return OCRCapabilities(
            supportsVision: true,
            supportedLanguages: [.english],
            supportedTextTypes: [.general],
            maxImageSize: CGSize(width: 1000, height: 1000),
            processingTimeEstimate: 0.1
        )
    }
    
    private let mockResult: OCRResult
    
    public init(mockResult: OCRResult? = nil) {
        self.mockResult = mockResult ?? OCRResult(
            extractedText: "Mock OCR Result",
            confidence: 0.95,
            boundingBoxes: [CGRect(x: 0, y: 0, width: 100, height: 20)],
            textTypes: [.general: "Mock OCR Result"],
            processingTime: 0.1,
            language: .english
        )
    }
    
    public func processImage(
        _ image: PlatformImage,
        context: OCRContext,
        strategy: OCRStrategy
    ) async throws -> OCRResult {
        // Simulate validation for testing
        guard let cgImage = getCGImage(from: image) else {
            throw OCRError.invalidImage
        }
        
        // Check if image is too small (simulate invalid image)
        if cgImage.width < 10 || cgImage.height < 10 {
            throw OCRError.invalidImage
        }
        
        // Return immediately for testing - no sleep needed
        // Create a new result with the language from the context
        let result = OCRResult(
            extractedText: mockResult.extractedText,
            confidence: mockResult.confidence,
            boundingBoxes: mockResult.boundingBoxes,
            textTypes: mockResult.textTypes,
            processingTime: 0.0, // No processing time for tests
            language: context.language
        )
        
        return result
    }
    
    // MARK: - Helper Methods
    
    private func getCGImage(from image: PlatformImage) -> CGImage? {
        image.orientedCGImage()
    }
    
    // MARK: - Structured Extraction Helper Methods
    
    private func extractStructuredData(from result: OCRResult, context: OCRContext) -> [String: String] {
        var structuredData: [String: String] = [:]
        let text = result.extractedText
        
        // Get patterns based on extraction mode
        let patterns = getPatterns(for: context)
        
        // Apply patterns to extract structured data
        for (fieldName, pattern) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
                let range = NSRange(text.startIndex..., in: text)
                if let match = regex.firstMatch(in: text, options: [], range: range) {
                    if let matchRange = Range(match.range(at: 1), in: text) {
                        let extractedValue = String(text[matchRange])
                        structuredData[fieldName] = extractedValue
                    }
                }
            }
        }
        
        return structuredData
    }
    
    private func getPatterns(for context: OCRContext) -> [String: String] {
        var patterns: [String: String] = [:]
        
        switch context.extractionMode {
        case .automatic:
            // Automatic mode uses hints file patterns (loaded via entityName) or custom hints
            patterns = context.extractionHints
        case .custom:
            // Use custom extraction hints
            patterns = context.extractionHints
        case .hybrid:
            // Hybrid mode uses hints file patterns with custom hints as overrides
            // Custom patterns override hints file patterns
            for (key, value) in context.extractionHints {
                patterns[key] = value
            }
        }
        
        return patterns
    }
    
    private func calculateExtractionConfidence(_ structuredData: [String: String], context: OCRContext) -> Float {
        let totalFields = context.requiredFields.count
        let extractedFields = context.requiredFields.filter { structuredData[$0] != nil }.count
        
        if totalFields == 0 {
            return 1.0 // No required fields, perfect confidence
        }
        
        return Float(extractedFields) / Float(totalFields)
    }
    
    private func findMissingRequiredFields(_ structuredData: [String: String], context: OCRContext) -> [String] {
        return context.requiredFields.filter { structuredData[$0] == nil }
    }
}
*/

// MARK: - OCR Service Factory

/// Factory for creating OCR services
public class OCRServiceFactory {
    
    /// Per-task override so tests can inject a hanging or fake service without racing `.shared`.
    /// Production leaves this `nil`. Layer 1 OCR wrappers must call ``create()`` so cancellation tests can observe in-flight work.
    @TaskLocal public static var testOverride: (any OCRServiceProtocol)?
    
    /// Create an OCR service instance
    public static func create() -> OCRServiceProtocol {
        return testOverride ?? OCRService()
    }
    
    /// Prefer a SwiftUI-injected service, then the task-local override, then a real ``OCRService``.
    public static func resolve(injected: (any OCRServiceProtocol)?) -> any OCRServiceProtocol {
        injected ?? create()
    }
    
    /// Create a mock OCR service for testing
    /// COMMENTED OUT: Force tests to use real Vision framework
    /*
    public static func createMock(result: OCRResult? = nil) -> OCRServiceProtocol {
        return MockOCRService(mockResult: result)
    }
    */
}

private struct SixLayerOCRServiceEnvironmentKey: EnvironmentKey {
    static let defaultValue: (any OCRServiceProtocol)? = nil
}

extension EnvironmentValues {
    /// Optional OCR service for Layer 1 wrappers. Production leaves this unset so ``OCRServiceFactory/create()`` is used.
    public var sixLayerOCRService: (any OCRServiceProtocol)? {
        get { self[SixLayerOCRServiceEnvironmentKey.self] }
        set { self[SixLayerOCRServiceEnvironmentKey.self] = newValue }
    }
}
