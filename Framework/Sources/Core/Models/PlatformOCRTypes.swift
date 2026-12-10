//
//  PlatformOCRTypes.swift
//  SixLayerFramework
//
//  OCR-related types and enums for cross-platform text recognition functionality
//

import Foundation
import SwiftUI

#if canImport(Vision)
import Vision
#endif

// MARK: - Text Types

/// Types of text that can be recognized by OCR
public enum TextType: String, CaseIterable, Sendable {
    case price = "price"
    case number = "number"
    case date = "date"
    case address = "address"
    case email = "email"
    case phone = "phone"
    case url = "url"
    case general = "general"
    
    // New structured text types for enhanced extraction
    case name = "name"
    case idNumber = "id_number"
    case stationName = "station_name"
    case total = "total"
    case vendor = "vendor"
    case expiryDate = "expiry_date"
    case quantity = "quantity"
    case unit = "unit"
    case currency = "currency"
    case percentage = "percentage"
    case postalCode = "postal_code"
    case state = "state"
    case country = "country"
    
    public var displayName: String {
        switch self {
        case .price: return "Price"
        case .number: return "Number"
        case .date: return "Date"
        case .address: return "Address"
        case .email: return "Email"
        case .phone: return "Phone"
        case .url: return "URL"
        case .general: return "General Text"
        case .name: return "Name"
        case .idNumber: return "ID Number"
        case .stationName: return "Station Name"
        case .total: return "Total"
        case .vendor: return "Vendor"
        case .expiryDate: return "Expiry Date"
        case .quantity: return "Quantity"
        case .unit: return "Unit"
        case .currency: return "Currency"
        case .percentage: return "Percentage"
        case .postalCode: return "Postal Code"
        case .state: return "State"
        case .country: return "Country"
        }
    }
}

// MARK: - Document Types

/// Types of documents that can be analyzed
public enum DocumentType: String, CaseIterable, Sendable {
    case receipt = "receipt"
    case invoice = "invoice"
    case businessCard = "business_card"
    case form = "form"
    case license = "license"
    case passport = "passport"
    case general = "general"
    
    // New document types for structured extraction
    case fuelReceipt = "fuel_receipt"
    case idDocument = "id_document"
    case medicalRecord = "medical_record"
    case legalDocument = "legal_document"
    
    public var displayName: String {
        switch self {
        case .receipt: return "Receipt"
        case .invoice: return "Invoice"
        case .businessCard: return "Business Card"
        case .form: return "Form"
        case .license: return "License"
        case .passport: return "Passport"
        case .general: return "General Document"
        case .fuelReceipt: return "Fuel Receipt"
        case .idDocument: return "ID Document"
        case .medicalRecord: return "Medical Record"
        case .legalDocument: return "Legal Document"
        }
    }
}

// MARK: - Extraction Mode

/// Modes for structured data extraction
public enum ExtractionMode: String, CaseIterable, Sendable {
    case automatic = "automatic"    // Use built-in patterns
    case custom = "custom"         // Use provided hints
    case hybrid = "hybrid"         // Combine automatic + custom
    
    public var displayName: String {
        switch self {
        case .automatic: return "Automatic"
        case .custom: return "Custom"
        case .hybrid: return "Hybrid"
        }
    }
}

// MARK: - OCR text inference & uncategorized extractions

/// A typed text fragment recognized by Vision that was **not** promoted into ``OCRResult/structuredData``
/// (e.g. pump readouts without a matching hint field). Ordered in reading order; labels are stable per run.
public struct UncategorizedOCRExtraction: Sendable, Equatable {
    public let label: String
    public let inferredTextType: TextType
    public let value: String
    
    public init(label: String, inferredTextType: TextType, value: String) {
        self.label = label
        self.inferredTextType = inferredTextType
        self.value = value
    }
}

/// Coarse classification for a single OCR text fragment (Vision line or substring).
public enum OCRTextTypeInference: Sendable {
    public static func inferredType(for text: String) -> TextType {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return .general }
        if t.contains("$") || t.contains("€") || t.contains("£") || t.contains("¥") {
            return .price
        }
        if t.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }) {
            return .number
        }
        if t.contains("@") {
            return .email
        }
        if t.hasPrefix("http") || t.hasPrefix("www") {
            return .url
        }
        if t.range(of: #"\d{1,2}[/-]\d{1,2}[/-]\d{2,4}"#, options: .regularExpression) != nil {
            return .date
        }
        return .general
    }
}

public enum OCRUncategorizedExtractionBuilder: Sendable {
    /// Builds ordered ``UncategorizedOCRExtraction`` values from Vision lines (reading order).
    /// Skips trimmed lines that exactly match a structured field value.
    /// By default only includes ``TextType/number``, ``TextType/date``, and ``TextType/price`` clusters.
    public static func build(
        recognizedLines: [String],
        structuredValues: Set<String>,
        includeEmailAndURL: Bool = false
    ) -> [UncategorizedOCRExtraction] {
        var out: [UncategorizedOCRExtraction] = []
        var counts: [TextType: Int] = [:]
        for line in recognizedLines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            let inferred = OCRTextTypeInference.inferredType(for: trimmed)
            guard isUncategorizedCandidate(inferred, includeEmailAndURL: includeEmailAndURL) else { continue }
            if structuredValues.contains(trimmed) { continue }
            let nextIndex = (counts[inferred] ?? 0) + 1
            counts[inferred] = nextIndex
            let label = "\(inferred.rawValue)[\(nextIndex)]"
            out.append(UncategorizedOCRExtraction(label: label, inferredTextType: inferred, value: trimmed))
        }
        return out
    }
    
    private static func isUncategorizedCandidate(_ t: TextType, includeEmailAndURL: Bool) -> Bool {
        switch t {
        case .number, .date, .price:
            return true
        case .email, .url:
            return includeEmailAndURL
        default:
            return false
        }
    }
}

// MARK: - Vision OCR defaults

/// Shared defaults for Vision text recognition requests.
public enum OCRVisionDefaults: Sendable {
    /// Minimum text height as a fraction of image height.
    /// `0.01` drops pump LCD digits on full-resolution photos; `0.003` retains them (#288).
    public static let minimumTextHeight: Float = 0.003
}

// MARK: - Recognized fragment

/// One recognized fragment and the box it occupied.
///
/// ``Role/segment`` is a seven-segment group. ``Role/label`` is printed text from Vision or the caller.
/// The box is Vision-normalized with its origin at the bottom left.
public struct OCRRecognizedText: Sendable, Equatable {
    public enum Role: String, Sendable, Equatable {
        case segment
        case label
    }

    public let text: String
    public let boundingBox: CGRect
    public let confidence: Float
    public let role: Role

    public init(
        text: String,
        boundingBox: CGRect,
        confidence: Float = 1,
        role: Role = .label
    ) {
        self.text = text
        self.boundingBox = boundingBox
        self.confidence = confidence
        self.role = role
    }
}

// MARK: - OCR Context

/// Context information for OCR operations
public struct OCRContext: Sendable {
    public let textTypes: [TextType]
    public let language: OCRLanguage
    public let confidenceThreshold: Float
    public let allowsEditing: Bool
    public let maxImageSize: CGSize?
    
    // New structured extraction properties
    public let extractionHints: [String: String] // field name -> regex pattern
    public let requiredFields: [String]
    public let extractionMode: ExtractionMode
    
    /// Entity/model name for hints file loading
    /// Specifies which .hints file to load (e.g., "FuelPurchase", "Expense", "Address", etc.)
    /// The framework will automatically load "{entityName}.hints" from the Hints/ folder
    /// This is the primary way to specify which data model's hints to use for OCR extraction
    /// 
    /// If nil, no hints file will be loaded automatically. The framework will:
    /// - Use custom extractionHints (if provided)
    /// - Skip automatic ocrHints conversion and calculation groups
    /// 
    /// This allows developers to opt out of hints-based extraction if they don't need it.
    public let entityName: String?
    
    /// Runtime override for field value ranges
    /// Maps field names to value ranges that override hints file values
    /// This allows app-level logic to dynamically adjust expected ranges based on context
    /// (e.g., different ranges for trucks vs motorcycles, even though hints file is static)
    /// 
    /// Example: ["gallons": ValueRange(min: 20, max: 100)] to override hints file range
    /// If a field is not in this dictionary, the hints file range (if any) will be used
    public let fieldRanges: [String: ValueRange]?
    
    /// Typical/average values for fields (provided by application)
    /// Used to identify values that are within expected range but unusual compared to typical usage
    /// Helps flag values for verification even when they're technically within range
    /// 
    /// Example: If average gas price is 4.34, a value of 9.99 (within range 2.0-10.0) is unusual
    /// and should be flagged for verification, even though it's within the expected range
    /// 
    /// This is particularly useful when expected ranges are broad but typical values are narrower
    public let fieldAverages: [String: Double]?

    /// Maximum percent deviation from ``fieldAverages`` before a within-range value is flagged
    /// as unusual (#679). `nil` means ``defaultFieldAverageMaxPercentDeviation`` (50).
    /// This is not the average magnitude itself, and not an absolute ``fieldRanges`` bound.
    public let fieldAverageMaxPercentDeviation: Double?

    /// Legacy / default gate when ``fieldAverageMaxPercentDeviation`` is nil (#679).
    public static let defaultFieldAverageMaxPercentDeviation: Double = 50

    /// Percent gate used by average-distance warnings: explicit value, or ``defaultFieldAverageMaxPercentDeviation``.
    public var resolvedFieldAverageMaxPercentDeviation: Double {
        fieldAverageMaxPercentDeviation ?? Self.defaultFieldAverageMaxPercentDeviation
    }

    /// Preferred fraction-digit counts per field for OCR decimal placement (#678).
    /// Runtime / fixture override over hints-file ``FieldDisplayHints/fractionDigits``.
    /// Distinct from ``fieldAverages`` (magnitude) and ``fieldRanges`` (absolute bounds).
    public let fieldFractionDigits: [String: Int]?
    
    /// When `true`, Vision observations are filtered by ``textTypes`` using coarse ``OCRTextTypeInference``.
    /// When `false` (default), no per-line type filtering is applied so numeric and label text is not dropped
    /// solely because the app requested semantic types like ``TextType/quantity`` (GitHub #279).
    public let strictVisionTextTypeFiltering: Bool
    
    /// Vision `VNRecognizeTextRequest.minimumTextHeight` (fraction of image height).
    /// Lower values retain small pump LCD digits on full-resolution photos (#288).
    public let visionMinimumTextHeight: Float

    /// Recognizer used by ``OCRService/processStructuredExtraction(_:_:)``.
    /// Defaults to ``OCRProcessingMode/accurate``, which is the 8.6.7 structured path.
    public let processingMode: OCRProcessingMode

    /// Vision level for the printed-label pass that runs beside ``OCRProcessingMode/ssocr``.
    public let labelProcessingMode: OCRProcessingMode

    /// Largest deskew angle, in degrees, the segment decoder may search. The default is 3.
    public let segmentDeskewMaximumDegrees: Double

    /// Printed-word fragments already in hand. When this is non-empty, the segment path
    /// does not run a Vision label pass.
    public let suppliedLabelFragments: [OCRRecognizedText]

    /// Trained panel localizer for ``OCRProcessingMode/ssocr``. Nil keeps the
    /// classical finder (#609). Framework wiring reads ``ssocrPanelLocator`` so
    /// the deprecated public surface does not warn inside SixLayer (#791).
    let ssocrPanelLocator: DisplayOCRPanelLocator?

    /// Deprecated (#791): prefer ``OCRProcessingMode/step`` with
    /// ``DisplayOCRPanelLocator/panelRegionStepSequence(id:name:whenIncomplete:)``
    /// (or ``DisplayOCRPanelLocator/coreMLStep(id:name:)``) so panel localization
    /// is an ordinary decode-slot contribution with honest provenance.
    @available(*, deprecated, message: "Use OCRProcessingMode.step with DisplayOCRPanelLocator.panelRegionStepSequence (or coreMLStep). GitHub #791.")
    public var panelLocator: DisplayOCRPanelLocator? { ssocrPanelLocator }

    /// Client-defined steps for ``OCRProcessingMode/step``. Required for that mode
    /// and ignored by every other processing mode.
    public let stepSequence: CoreMLStepSequence?

    /// Explicit locale for OCR decimal / grouping parse (#631). Wins over capture region.
    public let decimalLocale: Locale?

    /// Optional ISO 3166-1 alpha-2 region from capture place (e.g. EXIF GPS).
    /// Guide only — nil must not block OCR (#631).
    public let captureRegionCode: String?

    /// How rich each ``OCRResult/attempts`` row should be (#771).
    /// Rows are always emitted; this only gates heavy graph copies on full-read rows.
    public let attemptDetail: OCRAttemptDetail

    /// Fan-out worker budget for OCR attempt runners (#771). Budget only — not QoS/affinity.
    public let concurrencyLimit: OCRConcurrencyLimit
    
    public init(
        textTypes: [TextType] = [.general],
        language: OCRLanguage = .english,
        confidenceThreshold: Float = 0.35,
        allowsEditing: Bool = true,
        maxImageSize: CGSize? = nil,
        extractionHints: [String: String] = [:],
        requiredFields: [String] = [],
        extractionMode: ExtractionMode = .automatic,
        entityName: String? = nil,
        fieldRanges: [String: ValueRange]? = nil,
        fieldAverages: [String: Double]? = nil,
        fieldAverageMaxPercentDeviation: Double? = nil,
        fieldFractionDigits: [String: Int]? = nil,
        strictVisionTextTypeFiltering: Bool = false,
        visionMinimumTextHeight: Float = OCRVisionDefaults.minimumTextHeight,
        processingMode: OCRProcessingMode = .accurate,
        labelProcessingMode: OCRProcessingMode = .accurate,
        segmentDeskewMaximumDegrees: Double = 3,
        suppliedLabelFragments: [OCRRecognizedText] = [],
        panelLocator: DisplayOCRPanelLocator? = nil,
        stepSequence: CoreMLStepSequence? = nil,
        decimalLocale: Locale? = nil,
        captureRegionCode: String? = nil,
        attemptDetail: OCRAttemptDetail = .summary,
        concurrencyLimit: OCRConcurrencyLimit = .allCores
    ) {
        self.textTypes = textTypes
        self.language = language
        self.confidenceThreshold = confidenceThreshold
        self.allowsEditing = allowsEditing
        self.maxImageSize = maxImageSize
        self.extractionHints = extractionHints
        self.requiredFields = requiredFields
        self.extractionMode = extractionMode
        self.entityName = entityName
        self.fieldRanges = fieldRanges
        self.fieldAverages = fieldAverages
        self.fieldAverageMaxPercentDeviation = fieldAverageMaxPercentDeviation
        self.fieldFractionDigits = fieldFractionDigits
        self.strictVisionTextTypeFiltering = strictVisionTextTypeFiltering
        self.visionMinimumTextHeight = visionMinimumTextHeight
        self.processingMode = processingMode
        self.labelProcessingMode = labelProcessingMode
        self.segmentDeskewMaximumDegrees = segmentDeskewMaximumDegrees
        self.suppliedLabelFragments = suppliedLabelFragments
        self.ssocrPanelLocator = panelLocator
        self.stepSequence = stepSequence
        self.decimalLocale = decimalLocale
        self.captureRegionCode = captureRegionCode
        self.attemptDetail = attemptDetail
        self.concurrencyLimit = concurrencyLimit
    }
    
    /// Text types supplied to Vision for observation filtering. Empty means **no** per-line type filter.
    public var visionStrategySupportedTextTypes: [TextType] {
        strictVisionTextTypeFiltering ? textTypes : []
    }

    /// Returns a copy with `captureRegionCode` set. Other fields are unchanged (#631).
    public func with(captureRegionCode: String?) -> OCRContext {
        OCRContext(
            textTypes: textTypes,
            language: language,
            confidenceThreshold: confidenceThreshold,
            allowsEditing: allowsEditing,
            maxImageSize: maxImageSize,
            extractionHints: extractionHints,
            requiredFields: requiredFields,
            extractionMode: extractionMode,
            entityName: entityName,
            fieldRanges: fieldRanges,
            fieldAverages: fieldAverages,
            fieldAverageMaxPercentDeviation: fieldAverageMaxPercentDeviation,
            fieldFractionDigits: fieldFractionDigits,
            strictVisionTextTypeFiltering: strictVisionTextTypeFiltering,
            visionMinimumTextHeight: visionMinimumTextHeight,
            processingMode: processingMode,
            labelProcessingMode: labelProcessingMode,
            segmentDeskewMaximumDegrees: segmentDeskewMaximumDegrees,
            suppliedLabelFragments: suppliedLabelFragments,
            panelLocator: ssocrPanelLocator,
            stepSequence: stepSequence,
            decimalLocale: decimalLocale,
            captureRegionCode: captureRegionCode,
            attemptDetail: attemptDetail,
            concurrencyLimit: concurrencyLimit
        )
    }
}

// MARK: - OCR attempt ledger (#771)

/// How much detail each ``OCRAttemptRecord`` carries (#771).
public enum OCRAttemptDetail: Sendable, Equatable {
    /// Ids, outcomes, chosen, duration, confidence, decisionNote, metrics.
    case summary
    /// Also structuredData, boundingBoxes, panelRect, deskewDegrees, fieldSegments, recognizedTexts when produced.
    case detailed
}

/// Fan-out worker budget for OCR attempt runners (#771).
/// Resolves to an Int worker count. Not QoS, affinity, or core reservation.
public enum OCRConcurrencyLimit: Sendable, Equatable {
    case cores(Int)
    case allCores
    case performanceCores
    case efficiencyCores

    /// Resolved worker count for bounded TaskGroup fan-out.
    public var resolvedWorkerCount: Int {
        switch self {
        case .cores(let n):
            return max(1, n)
        case .allCores:
            return max(1, ProcessInfo.processInfo.activeProcessorCount)
        case .performanceCores:
            return max(1, Self.processorCount(perfLevel: 0) ?? ProcessInfo.processInfo.activeProcessorCount)
        case .efficiencyCores:
            return max(1, Self.processorCount(perfLevel: 1) ?? ProcessInfo.processInfo.activeProcessorCount)
        }
    }

    /// Apple `hw.perflevelN.logicalcpu` count, or nil when unavailable (fallback → allCores).
    private static func processorCount(perfLevel: Int) -> Int? {
        var count: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let name = "hw.perflevel\(perfLevel).logicalcpu"
        let result = name.withCString { sysctlbyname($0, &count, &size, nil, 0) }
        guard result == 0, count > 0 else { return nil }
        return Int(count)
    }
}

// MARK: - OCR Language

/// Supported languages for OCR
public enum OCRLanguage: String, CaseIterable, Sendable {
    case english = "en"
    case spanish = "es"
    case french = "fr"
    case german = "de"
    case italian = "it"
    case portuguese = "pt"
    case chinese = "zh"
    case japanese = "ja"
    case korean = "ko"
    case arabic = "ar"
    case russian = "ru"
    
    public var displayName: String {
        switch self {
        case .english: return "English"
        case .spanish: return "Spanish"
        case .french: return "French"
        case .german: return "German"
        case .italian: return "Italian"
        case .portuguese: return "Portuguese"
        case .chinese: return "Chinese"
        case .japanese: return "Japanese"
        case .korean: return "Korean"
        case .arabic: return "Arabic"
        case .russian: return "Russian"
        }
    }
}

// MARK: - OCR Result (#756 confidence / outcome; #771 attempt ledger)

/// Top-level result outcome. Orthogonal to confidence floats (#756).
/// Cancel identity for cooperative cancel remains on `Task`; `.cancelled` is only for
/// hosts that materialize an empty result shape (same empty/`0` text contract as #748).
public enum OCRResultOutcome: String, Sendable, Equatable {
    case success
    case noText
    case inputFailed
    case cancelled

    /// Default when callers omit ``OCRResult/outcome``: empty text → `.noText`, else `.success`.
    public static func inferred(fromExtractedText text: String) -> OCRResultOutcome {
        text.isEmpty ? .noText : .success
    }
}

/// Within-call attempt row outcome (#771). Prefer an explicit skip/fail over empty text + `0`.
public enum OCRAttemptOutcome: Sendable, Equatable {
    case success
    case noText
    case inputFailed
    case skipped(reason: String)
    case failed(reason: String)
    case cancelled
}

/// One within-call attempt row on ``OCRResult/attempts`` (#771).
public struct OCRAttemptRecord: Sendable, Equatable {
    public let id: String
    public let text: String?
    public let confidence: Float
    public let duration: TimeInterval?
    public let outcome: OCRAttemptOutcome
    public let chosen: Bool
    public let decisionNote: String?
    public let metrics: [String: Double]
    public let boundingBoxes: [CGRect]
    public let structuredData: [String: String]
    public let panelRect: DisplayOCRNormalizedBox?
    public let deskewDegrees: Int?
    public let fieldSegments: [String: OCRFieldSegment]
    public let recognizedTexts: [OCRRecognizedText]

    public init(
        id: String,
        text: String?,
        confidence: Float,
        duration: TimeInterval? = nil,
        outcome: OCRAttemptOutcome,
        chosen: Bool = false,
        decisionNote: String? = nil,
        metrics: [String: Double] = [:],
        boundingBoxes: [CGRect] = [],
        structuredData: [String: String] = [:],
        panelRect: DisplayOCRNormalizedBox? = nil,
        deskewDegrees: Int? = nil,
        fieldSegments: [String: OCRFieldSegment] = [:],
        recognizedTexts: [OCRRecognizedText] = []
    ) {
        self.id = id
        self.text = text
        self.confidence = confidence
        self.duration = duration
        self.outcome = outcome
        self.chosen = chosen
        self.decisionNote = decisionNote
        self.metrics = metrics
        self.boundingBoxes = boundingBoxes
        self.structuredData = structuredData
        self.panelRect = panelRect
        self.deskewDegrees = deskewDegrees
        self.fieldSegments = fieldSegments
        self.recognizedTexts = recognizedTexts
    }
}

/// Composes field / derived confidences (#756).
public enum OCRConfidenceComposition: Sendable {
    /// Multiplier when a bound field's value was adjusted (e.g. decimal correction).
    /// Soft certainty must not climb toward `1.0` via adjustment alone.
    public static let adjustedFieldMultiplier: Float = 0.85

    /// Product of input confidences (e.g. created Y from X·Z → conf(X) * conf(Z)).
    /// Empty input list returns `0` (no evidence to multiply).
    public static func product(of confidences: [Float]) -> Float {
        guard !confidences.isEmpty else { return 0 }
        return confidences.reduce(1, *)
    }

    /// Apply ``adjustedFieldMultiplier`` after a value-changing adjustment.
    public static func afterAdjustment(_ confidence: Float) -> Float {
        confidence * adjustedFieldMultiplier
    }
}

/// The recognized segment a hints field was bound to (#720), or a created
/// calculated field entry (#756).
///
/// For label-bound fields, `text` and `boundingBox` are the raw segment as
/// recognized, before decimal correction, range validation, or calculation
/// groups. Created fields use the calculated text and a zero `boundingBox`.
public struct OCRFieldSegment: Sendable, Equatable {
    public let text: String
    /// Same normalized, bottom-left-origin space as ``OCRRecognizedText/boundingBox`` for this decode.
    /// On the localized digit-panel path that space is the panel crop, not the full frame.
    /// Mapping to frame coordinates is tracked in #735.
    /// Zero for calculation-created fields (no physical segment).
    public let boundingBox: CGRect
    /// Host decision score for this field (#756). Must be passed explicitly —
    /// there is no default `1.0` (soft certainty is not earned certainty).
    public let confidence: Float

    public init(text: String, boundingBox: CGRect, confidence: Float) {
        self.text = text
        self.boundingBox = boundingBox
        self.confidence = confidence
    }
}

/// Result of OCR text recognition.
///
/// Confidence layers and bands (#756; **thresholds are host-owned**):
/// - ``confidence`` — raw recognition quality for this extract
/// - ``fieldSegments`` / ``OCRFieldSegment/confidence`` — per-field read quality
///   (created fields use product of dependency confidences)
/// - ``extractionConfidence`` — meta: right field set + trustworthy values
/// - ``attempts`` — within-call attempt ledger (#771; ids, chosen, outcomes, metrics, …)
/// - ``outcome`` — success / noText / inputFailed / cancelled (not encoded in the float)
///
/// Band *meaning* (hosts choose cutoffs):
/// - `1.0` — earned strong agreement (not minted by soft priors alone)
/// - `0.6…0.99` — usable but uncertain; verify as needed
/// - `≤0.6` — low; double-check
public struct OCRResult: Sendable {
    public let extractedText: String
    public let confidence: Float
    public let boundingBoxes: [CGRect]
    public let textTypes: [TextType: String]
    public let processingTime: TimeInterval
    public let language: OCRLanguage?
    
    // New structured extraction properties
    public let structuredData: [String: String]
    public let extractionConfidence: Float
    public let missingRequiredFields: [String]
    
    // Field adjustment tracking
    /// Fields that were adjusted during extraction (e.g., decimal correction, range inference)
    /// Maps field ID to a description of what was adjusted
    public let adjustedFields: [String: String]
    
    // Validation properties
    public let isValid: Bool
    public let validationReason: String?
    
    /// Typed fragments that did not become ``structuredData`` entries (reading order; GitHub #279).
    public let uncategorizedExtractions: [UncategorizedOCRExtraction]

    /// Segment groups and printed labels. Empty for ``OCRProcessingMode/fast`` and ``OCRProcessingMode/accurate``.
    public let recognizedTexts: [OCRRecognizedText]

    /// Panel actually used for decode, in original-image normalized top-left coords (#677).
    public let chosenPanelRect: DisplayOCRNormalizedBox?

    /// Tilt in whole degrees that deskew chose for the fragment reader (#600). Nil when no
    /// seven-segment deskew ran. The lattice reader works on the un-deskewed crop.
    public let deskewDegrees: Int?

    /// Hints field name to the recognized segment that produced it (#720).
    /// Only fields bound to a printed label appear. Empty when the path has no segment rows.
    /// May contain a field that range validation later removed from ``structuredData``;
    /// each entry's text is the raw recognition, before decimal correction.
    public let fieldSegments: [String: OCRFieldSegment]

    /// Distinct empty/success/cancel shape (#756). Orthogonal to ``confidence``.
    public let outcome: OCRResultOutcome

    /// Within-call attempt ledger for lab/host observability (#771).
    public let attempts: [OCRAttemptRecord]

    /// Final artifacts assigned to named ``CoreMLStepOutputRole/decodeSlot(_:)`` destinations.
    /// Unknown/custom slots remain available here even when ``OCRResult`` has no dedicated field.
    public let stepArtifacts: [CoreMLDecodeSlotID: CoreMLStepArtifact]

    /// Contributor id for every final step slot, such as `step:read` or `fill:ssocr`.
    public let stepSlotProvenance: [CoreMLDecodeSlotID: String]
    
    public init(
        extractedText: String,
        confidence: Float,
        boundingBoxes: [CGRect] = [],
        textTypes: [TextType: String] = [:],
        processingTime: TimeInterval = 0.0,
        language: OCRLanguage? = nil,
        structuredData: [String: String] = [:],
        extractionConfidence: Float = 0.0,
        missingRequiredFields: [String] = [],
        adjustedFields: [String: String] = [:],
        uncategorizedExtractions: [UncategorizedOCRExtraction] = [],
        recognizedTexts: [OCRRecognizedText] = [],
        isValid: Bool? = nil,
        validationReason: String? = nil,
        chosenPanelRect: DisplayOCRNormalizedBox? = nil,
        deskewDegrees: Int? = nil,
        fieldSegments: [String: OCRFieldSegment] = [:],
        outcome: OCRResultOutcome? = nil,
        attempts: [OCRAttemptRecord] = [],
        stepArtifacts: [CoreMLDecodeSlotID: CoreMLStepArtifact] = [:],
        stepSlotProvenance: [CoreMLDecodeSlotID: String] = [:]
    ) {
        self.extractedText = extractedText
        self.confidence = confidence
        self.boundingBoxes = boundingBoxes
        self.textTypes = textTypes
        self.processingTime = processingTime
        self.language = language
        self.structuredData = structuredData
        self.extractionConfidence = extractionConfidence
        self.missingRequiredFields = missingRequiredFields
        self.adjustedFields = adjustedFields
        self.uncategorizedExtractions = uncategorizedExtractions
        self.recognizedTexts = recognizedTexts
        self.chosenPanelRect = chosenPanelRect
        self.deskewDegrees = deskewDegrees
        self.fieldSegments = fieldSegments
        self.outcome = outcome ?? .inferred(fromExtractedText: extractedText)
        self.attempts = attempts
        self.stepArtifacts = stepArtifacts
        self.stepSlotProvenance = stepSlotProvenance
        
        // Set validation properties - use provided value or compute from confidence
        self.isValid = isValid ?? (confidence >= 0.5)
        self.validationReason = validationReason
    }
    
    /// Get text for a specific type
    public func text(for type: TextType) -> String? {
        return textTypes[type]
    }
    
    /// Get all recognized text types
    public var recognizedTextTypes: [TextType] {
        return Array(textTypes.keys)
    }
    
    /// Whether the structured extraction is complete (no missing required fields)
    public var isStructuredExtractionComplete: Bool {
        return missingRequiredFields.isEmpty
    }
    
    /// Get the structured extraction confidence
    public var structuredExtractionConfidence: Float {
        return extractionConfidence
    }

    /// Attach a single Vision / non-ssocr attempt row (#769).
    public func attachingVisionAttempt(
        mode: OCRProcessingMode,
        duration: TimeInterval? = nil,
        attemptDetail: OCRAttemptDetail = .summary
    ) -> OCRResult {
        OCRResult(
            extractedText: extractedText,
            confidence: confidence,
            boundingBoxes: boundingBoxes,
            textTypes: textTypes,
            processingTime: processingTime,
            language: language,
            structuredData: structuredData,
            extractionConfidence: extractionConfidence,
            missingRequiredFields: missingRequiredFields,
            adjustedFields: adjustedFields,
            uncategorizedExtractions: uncategorizedExtractions,
            recognizedTexts: recognizedTexts,
            isValid: isValid,
            validationReason: validationReason,
            chosenPanelRect: chosenPanelRect,
            deskewDegrees: deskewDegrees,
            fieldSegments: fieldSegments,
            outcome: outcome,
            attempts: [
                OCRVisionAttemptLedger.record(
                    mode: mode,
                    result: self,
                    duration: duration,
                    attemptDetail: attemptDetail
                )
            ],
            stepArtifacts: stepArtifacts,
            stepSlotProvenance: stepSlotProvenance
        )
    }
}

// MARK: - Vision attempt ledger (#769)

/// Builds the single within-call attempt row for Vision / non-ssocr producers (#769).
public enum OCRVisionAttemptLedger {
    public static func attemptID(for mode: OCRProcessingMode) -> String {
        "vision:\(mode.rawValue)"
    }

    /// Seconds for an attempt-row duration. Same conversion as the step and seven-segment ledgers.
    public static func timeInterval(_ elapsed: Duration) -> TimeInterval {
        let parts = elapsed.components
        return TimeInterval(parts.seconds)
            + TimeInterval(parts.attoseconds) / 1_000_000_000_000_000_000
    }

    public static func record(
        mode: OCRProcessingMode,
        result: OCRResult,
        duration: TimeInterval? = nil,
        chosen: Bool = true,
        attemptDetail: OCRAttemptDetail = .summary
    ) -> OCRAttemptRecord {
        let text = result.extractedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let attemptOutcome: OCRAttemptOutcome
        switch result.outcome {
        case .success:
            attemptOutcome = text.isEmpty ? .noText : .success
        case .noText:
            attemptOutcome = .noText
        case .inputFailed:
            attemptOutcome = .inputFailed
        case .cancelled:
            attemptOutcome = .cancelled
        }
        let detailed = OCRAttemptRecord(
            id: attemptID(for: mode),
            text: text.isEmpty ? nil : text,
            confidence: result.confidence,
            duration: duration,
            outcome: attemptOutcome,
            chosen: chosen,
            boundingBoxes: result.boundingBoxes,
            structuredData: result.structuredData,
            panelRect: result.chosenPanelRect,
            deskewDegrees: result.deskewDegrees,
            fieldSegments: result.fieldSegments,
            recognizedTexts: result.recognizedTexts
        )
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
                chosen: detailed.chosen
            )
        }
    }
}

// MARK: - OCR Configuration

/// Configuration for OCR operations
public struct OCRConfiguration {
    public let textTypes: [TextType]
    public let language: OCRLanguage
    public let confidenceThreshold: Float
    public let allowsEditing: Bool
    public let maxImageSize: CGSize?
    public let processingOptions: OCRProcessingOptions
    
    public init(
        textTypes: [TextType] = [.general],
        language: OCRLanguage = .english,
        confidenceThreshold: Float = 0.35,
        allowsEditing: Bool = true,
        maxImageSize: CGSize? = nil,
        processingOptions: OCRProcessingOptions = OCRProcessingOptions()
    ) {
        self.textTypes = textTypes
        self.language = language
        self.confidenceThreshold = confidenceThreshold
        self.allowsEditing = allowsEditing
        self.maxImageSize = maxImageSize
        self.processingOptions = processingOptions
    }
}

// MARK: - OCR Processing Options

/// Options for OCR processing
public struct OCRProcessingOptions {
    public let enableLanguageDetection: Bool
    public let enableTextCorrection: Bool
    public let enableBoundingBoxDetection: Bool
    public let enableTextTypeClassification: Bool
    public let maxProcessingTime: TimeInterval
    
    public init(
        enableLanguageDetection: Bool = true,
        enableTextCorrection: Bool = true,
        enableBoundingBoxDetection: Bool = true,
        enableTextTypeClassification: Bool = true,
        maxProcessingTime: TimeInterval = 30.0
    ) {
        self.enableLanguageDetection = enableLanguageDetection
        self.enableTextCorrection = enableTextCorrection
        self.enableBoundingBoxDetection = enableBoundingBoxDetection
        self.enableTextTypeClassification = enableTextTypeClassification
        self.maxProcessingTime = maxProcessingTime
    }
}

// MARK: - Text Recognition Options

/// Options for text recognition
public struct TextRecognitionOptions {
    public let textTypes: [TextType]
    public let language: OCRLanguage
    public let confidenceThreshold: Float
    public let enableBoundingBoxes: Bool
    public let enableTextCorrection: Bool
    
    public init(
        textTypes: [TextType] = [.general],
        language: OCRLanguage = .english,
        confidenceThreshold: Float = 0.8,
        enableBoundingBoxes: Bool = true,
        enableTextCorrection: Bool = true
    ) {
        self.textTypes = textTypes
        self.language = language
        self.confidenceThreshold = confidenceThreshold
        self.enableBoundingBoxes = enableBoundingBoxes
        self.enableTextCorrection = enableTextCorrection
    }
}

// MARK: - OCR Device Capabilities

/// Device capabilities for OCR operations
public struct OCRDeviceCapabilities {
    public let hasVisionFramework: Bool
    public let hasNeuralEngine: Bool
    public let maxImageSize: CGSize
    public let supportedLanguages: [OCRLanguage]
    public let processingPower: OCRProcessingPower
    
    public init(
        hasVisionFramework: Bool = true,
        hasNeuralEngine: Bool = false,
        maxImageSize: CGSize = CGSize(width: 4000, height: 4000),
        supportedLanguages: [OCRLanguage] = [.english],
        processingPower: OCRProcessingPower = .standard
    ) {
        self.hasVisionFramework = hasVisionFramework
        self.hasNeuralEngine = hasNeuralEngine
        self.maxImageSize = maxImageSize
        self.supportedLanguages = supportedLanguages
        self.processingPower = processingPower
    }
}

// MARK: - OCR Processing Power

/// Processing power levels for OCR
public enum OCRProcessingPower: String, CaseIterable {
    case low = "low"
    case standard = "standard"
    case high = "high"
    case neural = "neural"
    
    public var displayName: String {
        switch self {
        case .low: return "Low Power"
        case .standard: return "Standard"
        case .high: return "High Performance"
        case .neural: return "Neural Engine"
        }
    }
}

// MARK: - OCR Layout

/// Layout information for OCR operations
public struct OCRLayout {
    public let maxImageSize: CGSize
    public let recommendedImageSize: CGSize
    public let processingMode: OCRProcessingMode
    public let uiConfiguration: OCRUIConfiguration
    
    public init(
        maxImageSize: CGSize,
        recommendedImageSize: CGSize,
        processingMode: OCRProcessingMode = .standard,
        uiConfiguration: OCRUIConfiguration = OCRUIConfiguration()
    ) {
        self.maxImageSize = maxImageSize
        self.recommendedImageSize = recommendedImageSize
        self.processingMode = processingMode
        self.uiConfiguration = uiConfiguration
    }
}

// MARK: - OCR Processing Mode

/// Processing modes for OCR
public enum OCRProcessingMode: String, CaseIterable, Sendable {
    case fast = "fast"
    case standard = "standard"
    case accurate = "accurate"
    case neural = "neural"
    case ssocr = "ssocr"
    case step = "step"
    
    public var displayName: String {
        switch self {
        case .fast: return "Fast"
        case .standard: return "Standard"
        case .accurate: return "Accurate"
        case .neural: return "Neural Engine"
        case .ssocr: return "Seven-segment"
        case .step: return "Core ML steps"
        }
    }

    /// Vision level selected by ``OCRService`` on 8.6.7. ``ssocr`` is not a Vision level.
    var serviceVisionRecognition: OCRVisionRecognitionChoice? {
        switch self {
        case .fast:
            return .fast
        case .standard, .accurate, .neural:
            return .accurate
        case .ssocr, .step:
            return nil
        }
    }

    /// Vision level selected by the safety wrapper on 8.6.7. ``ssocr`` is not a Vision level.
    var safetyVisionRecognition: OCRVisionRecognitionChoice? {
        switch self {
        case .neural:
            return .accurate
        case .fast, .standard, .accurate:
            return .fast
        case .ssocr, .step:
            return nil
        }
    }

    /// Printed-label pass beside a segment decode. Only ``fast`` selects the fast Vision level.
    var labelPassVisionRecognition: OCRVisionRecognitionChoice {
        switch self {
        case .fast:
            return .fast
        case .standard, .accurate, .neural, .ssocr, .step:
            return .accurate
        }
    }
}

enum OCRVisionRecognitionChoice: Equatable {
    case fast
    case accurate
}

// MARK: - OCR UI Configuration

/// UI configuration for OCR operations
public struct OCRUIConfiguration {
    public let showProgress: Bool
    public let showConfidence: Bool
    public let showBoundingBoxes: Bool
    public let allowEditing: Bool
    public let theme: OCRTheme
    
    public init(
        showProgress: Bool = true,
        showConfidence: Bool = false,
        showBoundingBoxes: Bool = true,
        allowEditing: Bool = true,
        theme: OCRTheme = .system
    ) {
        self.showProgress = showProgress
        self.showConfidence = showConfidence
        self.showBoundingBoxes = showBoundingBoxes
        self.allowEditing = allowEditing
        self.theme = theme
    }
}

// MARK: - OCR Theme

/// Themes for OCR UI
public enum OCRTheme: String, CaseIterable {
    case system = "system"
    case light = "light"
    case dark = "dark"
    case highContrast = "high_contrast"
    
    public var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        case .highContrast: return "High Contrast"
        }
    }
}

// MARK: - OCR Strategy

/// Strategy for OCR operations
public struct OCRStrategy: Sendable {
    public let supportedTextTypes: [TextType]
    public let supportedLanguages: [OCRLanguage]
    public let processingMode: OCRProcessingMode
    public let requiresNeuralEngine: Bool
    public let estimatedProcessingTime: TimeInterval
    
    public init(
        supportedTextTypes: [TextType],
        supportedLanguages: [OCRLanguage],
        processingMode: OCRProcessingMode,
        requiresNeuralEngine: Bool = false,
        estimatedProcessingTime: TimeInterval = 1.0
    ) {
        self.supportedTextTypes = supportedTextTypes
        self.supportedLanguages = supportedLanguages
        self.processingMode = processingMode
        self.requiresNeuralEngine = requiresNeuralEngine
        self.estimatedProcessingTime = estimatedProcessingTime
    }
}

// MARK: - Built-in Patterns

/// Library of built-in regex patterns for common document types
public struct BuiltInPatterns {
    public static let patterns: [DocumentType: [String: String]] = [
        .fuelReceipt: [
            "price": #"\$(\d+\.\d{2})"#,
            "gallons": #"(\d+\.\d{2})\s*gal"#,
            "station": #"Station:\s*([A-Za-z\s]+)"#
        ],
        .invoice: [
            "total": #"Total:\s*\$(\d+\.\d{2})"#,
            "date": #"Date:\s*(\d{2}/\d{2}/\d{4})"#,
            "vendor": #"From:\s*([A-Za-z\s]+)"#
        ],
        .businessCard: [
            "name": #"Name:\s*([A-Za-z\s]+)"#,
            "phone": #"(\d{3}-\d{3}-\d{4})"#,
            "email": #"([a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,})"#
        ],
        .idDocument: [
            "name": #"Name:\s*([A-Za-z\s]+)"#,
            "idNumber": #"ID#:\s*([A-Z0-9]+)"#,
            "expiry": #"Exp:\s*(\d{2}/\d{2}/\d{4})"#
        ]
    ]
}

// MARK: - Barcode Types

/// Types of barcodes that can be detected
public enum BarcodeType: String, CaseIterable, Sendable {
    // 1D Barcodes
    case ean8 = "ean8"
    case ean13 = "ean13"
    case upcA = "upcA"
    case upcE = "upcE"
    case code128 = "code128"
    case code39 = "code39"
    case code93 = "code93"
    case codabar = "codabar"
    case interleaved2of5 = "interleaved2of5"
    case itf14 = "itf14"
    case msiPlessey = "msiPlessey"
    
    // 2D Barcodes
    case qrCode = "qrCode"
    case dataMatrix = "dataMatrix"
    case pdf417 = "pdf417"
    case aztec = "aztec"
    
    public var displayName: String {
        switch self {
        case .ean8: return "EAN-8"
        case .ean13: return "EAN-13"
        case .upcA: return "UPC-A"
        case .upcE: return "UPC-E"
        case .code128: return "Code 128"
        case .code39: return "Code 39"
        case .code93: return "Code 93"
        case .codabar: return "Codabar"
        case .interleaved2of5: return "Interleaved 2 of 5"
        case .itf14: return "ITF-14"
        case .msiPlessey: return "MSI Plessey"
        case .qrCode: return "QR Code"
        case .dataMatrix: return "Data Matrix"
        case .pdf417: return "PDF417"
        case .aztec: return "Aztec"
        }
    }
    
    /// Whether this is a 1D barcode type
    public var is1D: Bool {
        switch self {
        case .ean8, .ean13, .upcA, .upcE, .code128, .code39, .code93, .codabar, .interleaved2of5, .itf14, .msiPlessey:
            return true
        case .qrCode, .dataMatrix, .pdf417, .aztec:
            return false
        }
    }
    
    /// Whether this is a 2D barcode type
    public var is2D: Bool {
        return !is1D
    }
    
    /// Convert to VNBarcodeSymbology (for Vision framework)
    #if canImport(Vision) && !os(watchOS)
    @available(iOS 11.0, macOS 10.15, visionOS 1.0, *)
    public var vnSymbology: VNBarcodeSymbology? {
        switch self {
        case .ean8: return .ean8
        case .ean13: return .ean13
        case .upcE: return .upce
        case .code128: return .code128
        case .code39: return .code39
        case .code93: return .code93
        case .interleaved2of5: return .i2of5
        case .itf14: return .itf14
        case .qrCode: return .qr
        case .dataMatrix: return .dataMatrix
        case .pdf417: return .pdf417
        case .aztec: return .aztec
        // Note: UPC-A, Codabar, and MSI Plessey are not directly supported by Vision framework
        // UPC-A can be detected via EAN-13, but we'll return nil for unsupported types
        case .upcA, .codabar, .msiPlessey:
            return nil
        }
    }
    #endif
}

// MARK: - Barcode Context

/// Context information for barcode scanning operations
public struct BarcodeContext: Sendable {
    public let supportedBarcodeTypes: [BarcodeType]
    public let confidenceThreshold: Float
    public let allowsMultipleBarcodes: Bool
    public let maxImageSize: CGSize?
    
    public init(
        supportedBarcodeTypes: [BarcodeType] = BarcodeType.allCases,
        confidenceThreshold: Float = 0.8,
        allowsMultipleBarcodes: Bool = true,
        maxImageSize: CGSize? = nil
    ) {
        self.supportedBarcodeTypes = supportedBarcodeTypes
        self.confidenceThreshold = confidenceThreshold
        self.allowsMultipleBarcodes = allowsMultipleBarcodes
        self.maxImageSize = maxImageSize
    }
}

// MARK: - Barcode

/// Represents a detected barcode
public struct Barcode: Sendable {
    public let payload: String
    public let barcodeType: BarcodeType
    public let boundingBox: CGRect
    public let confidence: Float
    
    public init(
        payload: String,
        barcodeType: BarcodeType,
        boundingBox: CGRect,
        confidence: Float
    ) {
        self.payload = payload
        self.barcodeType = barcodeType
        self.boundingBox = boundingBox
        self.confidence = confidence
    }
}

// MARK: - Barcode Result

/// Result of barcode scanning operation
public struct BarcodeResult: Sendable {
    public let barcodes: [Barcode]
    public let confidence: Float
    public let processingTime: TimeInterval
    
    public init(
        barcodes: [Barcode],
        confidence: Float,
        processingTime: TimeInterval
    ) {
        self.barcodes = barcodes
        self.confidence = confidence
        self.processingTime = processingTime
    }
    
    /// Whether any barcodes were detected
    public var hasBarcodes: Bool {
        return !barcodes.isEmpty
    }
    
    /// Filter barcodes by type
    public func filtered(by type: BarcodeType) -> [Barcode] {
        return barcodes.filter { $0.barcodeType == type }
    }
    
    /// Filter barcodes by confidence threshold
    public func filtered(by threshold: Float) -> BarcodeResult {
        let filtered = barcodes.filter { $0.confidence >= threshold }
        let avgConfidence = filtered.isEmpty ? 0.0 : filtered.map { $0.confidence }.reduce(0, +) / Float(filtered.count)
        return BarcodeResult(
            barcodes: filtered,
            confidence: avgConfidence,
            processingTime: processingTime
        )
    }
}

// MARK: - Barcode Error Types

/// Barcode-specific error types
public enum BarcodeError: Error, LocalizedError {
    case visionUnavailable
    case invalidImage
    case noBarcodeFound
    case processingFailed
    case unsupportedPlatform
    
    public var errorDescription: String? {
        let i18n = InternationalizationService()
        switch self {
        case .visionUnavailable:
            return i18n.localizedString(for: "SixLayerFramework.barcode.visionUnavailable")
        case .invalidImage:
            return i18n.localizedString(for: "SixLayerFramework.barcode.invalidImage")
        case .noBarcodeFound:
            return i18n.localizedString(for: "SixLayerFramework.barcode.noBarcodeFound")
        case .processingFailed:
            return i18n.localizedString(for: "SixLayerFramework.barcode.processingFailed")
        case .unsupportedPlatform:
            return i18n.localizedString(for: "SixLayerFramework.barcode.unsupportedPlatform")
        }
    }
}

// MARK: - Barcode Capabilities

/// Platform-specific barcode scanning capabilities
public struct BarcodeCapabilities {
    public let supportsVision: Bool
    public let supportedBarcodeTypes: [BarcodeType]
    public let maxImageSize: CGSize
    public let processingTimeEstimate: TimeInterval
    
    public init(
        supportsVision: Bool,
        supportedBarcodeTypes: [BarcodeType],
        maxImageSize: CGSize,
        processingTimeEstimate: TimeInterval
    ) {
        self.supportsVision = supportsVision
        self.supportedBarcodeTypes = supportedBarcodeTypes
        self.maxImageSize = maxImageSize
        self.processingTimeEstimate = processingTimeEstimate
    }
}



