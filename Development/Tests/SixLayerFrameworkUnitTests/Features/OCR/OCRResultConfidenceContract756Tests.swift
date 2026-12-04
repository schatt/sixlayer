//
//  OCRResultConfidenceContract756Tests.swift
//  SixLayerFrameworkUnitTests
//
//  OCRResult confidence / outcome / breakdown contract (#756).
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("OCRResult confidence contract (#756)")
struct OCRResultConfidenceContract756Tests {

    // MARK: - Outcome distinguishes empty shapes

    @Test func emptyResults_exposeDistinctOutcomes_notOnlyConfidenceZero() {
        let noText = OCRResult(extractedText: "", confidence: 0, outcome: .noText)
        let inputFailed = OCRResult(extractedText: "", confidence: 0, outcome: .inputFailed)
        let cancelledShape = OCRResult(extractedText: "", confidence: 0, outcome: .cancelled)

        #expect(noText.outcome == .noText)
        #expect(inputFailed.outcome == .inputFailed)
        #expect(cancelledShape.outcome == .cancelled)
        #expect(noText.outcome != inputFailed.outcome)
        #expect(inputFailed.outcome != cancelledShape.outcome)
    }

    @Test func successfulRead_defaultsOutcomeToSuccess() {
        let result = OCRResult(extractedText: "32.88", confidence: 1)

        #expect(result.outcome == .success)
    }

    @Test func emptyText_withoutExplicitOutcome_isNoText_notSuccess() {
        let result = OCRResult(extractedText: "", confidence: 0)

        #expect(result.outcome == .noText)
    }

    // MARK: - Field segment confidence

    @Test func fieldSegment_carriesConfidence() {
        let segment = OCRFieldSegment(
            text: "8.022",
            boundingBox: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.1),
            confidence: 0.8
        )

        #expect(segment.confidence == 0.8)
        #expect(segment.text == "8.022")
    }

    @Test func createdFieldConfidence_isProductOfInputConfidences() {
        let product = OCRConfidenceComposition.product(of: [1.0, 0.8])

        #expect(abs(product - 0.8) < 0.0001)
    }

    @Test func createdFieldConfidence_threeInputs_multipliesAll() {
        let product = OCRConfidenceComposition.product(of: [0.9, 0.8, 0.5])

        #expect(abs(product - 0.36) < 0.0001)
    }

    @Test func adjustedFieldConfidence_appliesDocumentedMultiplier() {
        #expect(OCRConfidenceComposition.adjustedFieldMultiplier < 1)
        let adjusted = OCRConfidenceComposition.afterAdjustment(0.8)
        #expect(abs(adjusted - 0.8 * OCRConfidenceComposition.adjustedFieldMultiplier) < 0.0001)
    }

    // MARK: - Breakdown (within-call detail)

    @Test func breakdown_exposesPerStrategyRows() {
        let lattice = OCRDecodeBreakdown(
            id: "lattice",
            text: "32.88",
            confidence: 0.95,
            duration: 0.02,
            outcome: .success
        )
        let flat = OCRDecodeBreakdown(
            id: "flat",
            text: "32.88",
            confidence: 1.0,
            duration: 0.01,
            outcome: .success
        )
        let result = OCRResult(
            extractedText: "32.88",
            confidence: 1,
            breakdown: [lattice, flat]
        )

        #expect(result.breakdown.count == 2)
        #expect(result.breakdown.map(\.id) == ["lattice", "flat"])
        #expect(result.breakdown[0].duration == 0.02)
        #expect(result.breakdown[1].confidence == 1.0)
        #expect(result.breakdown[0].outcome == .success)
    }

    @Test func breakdown_allowsSkippedStrategyWithoutFakeEmptyText() {
        let skipped = OCRDecodeBreakdown(
            id: "trainedLocator",
            text: nil,
            confidence: 0,
            duration: nil,
            outcome: .skipped(reason: "modelMissing")
        )
        let result = OCRResult(
            extractedText: "32.88",
            confidence: 0.9,
            breakdown: [skipped]
        )

        #expect(result.breakdown[0].text == nil)
        #expect(result.breakdown[0].outcome == .skipped(reason: "modelMissing"))
        #expect(result.outcome == .success)
    }

    @Test func singleStrategyResult_stillHasOneBreakdownRow_whenProvided() {
        let only = OCRDecodeBreakdown(
            id: "lattice",
            text: "8.022",
            confidence: 0.85,
            duration: 0.03,
            outcome: .success
        )
        let result = OCRResult(
            extractedText: "8.022",
            confidence: 0.85,
            breakdown: [only]
        )

        #expect(result.breakdown.count == 1)
        #expect(result.breakdown[0].id == "lattice")
    }

    // MARK: - Created field confidence (product of inputs)

    @Test func calculatedField_getsProductOfDependencyFieldConfidences() throws {
        let (fileURL, entity) = try HintsTestFixtures.writeHintsFile(modelName: "OCR756CalcConf", json: [
            "pricePerGallon": ["ocrHints": ["price per gallon"]],
            "gallons": ["ocrHints": ["gallons"]],
            "totalCost": [
                "ocrHints": ["total"],
                "calculationGroups": [[
                    "id": "fuel_756",
                    "formula": "totalCost = pricePerGallon * gallons",
                    "dependentFields": ["pricePerGallon", "gallons"],
                    "priority": 1
                ]]
            ]
        ])
        defer { HintsTestFixtures.cleanup(fileURL) }

        let service = OCRService(hintsLoader: HintsTestFixtures.loader(for: fileURL))
        // Simple label patterns for segment binding (ocrHints regexes require a trailing number).
        // totalCost stays in extractionHints so calculation groups may create it.
        let context = OCRContext(
            textTypes: [.price, .number],
            language: .english,
            extractionHints: [
                "pricePerGallon": "Price per gallon",
                "gallons": "Gallons",
                "totalCost": "Total"
            ],
            extractionMode: .automatic,
            entityName: entity
        )
        let lines: [OCRRecognizedText] = [
            OCRRecognizedText(
                text: "Price per gallon",
                boundingBox: CGRect(x: 0.1, y: 0.8, width: 0.3, height: 0.05),
                confidence: 1,
                role: .label
            ),
            OCRRecognizedText(
                text: "3.50",
                boundingBox: CGRect(x: 0.1, y: 0.7, width: 0.2, height: 0.08),
                confidence: 0.8,
                role: .segment
            ),
            OCRRecognizedText(
                text: "Gallons",
                boundingBox: CGRect(x: 0.1, y: 0.5, width: 0.2, height: 0.05),
                confidence: 1,
                role: .label
            ),
            OCRRecognizedText(
                text: "10.00",
                boundingBox: CGRect(x: 0.1, y: 0.4, width: 0.2, height: 0.08),
                confidence: 0.7,
                role: .segment
            )
        ]
        let base = OCRResult(
            extractedText: "Price per gallon 3.50 Gallons 10.00",
            confidence: 0.9,
            recognizedTexts: lines
        )
        let outcome = service.structuredExtractionOutcome(
            from: base,
            context: context,
            recognitionLines: lines
        )

        #expect(outcome.structuredData["totalCost"] == "35.0")
        #expect(outcome.fieldSegments["pricePerGallon"]?.confidence == 0.8)
        #expect(outcome.fieldSegments["gallons"]?.confidence == 0.7)
        let expected = OCRConfidenceComposition.product(of: [0.8, 0.7])
        #expect(abs((outcome.fieldSegments["totalCost"]?.confidence ?? -1) - expected) < 0.0001)
        #expect(outcome.adjustedFields["totalCost"]?.contains("Calculated") == true)
    }

    @Test func decimalCorrectedField_discountsBoundFieldConfidence() {
        let service = OCRService()
        let lines: [OCRRecognizedText] = [
            OCRRecognizedText(
                text: "Gallons",
                boundingBox: CGRect(x: 0.1, y: 0.5, width: 0.2, height: 0.05),
                confidence: 1,
                role: .label
            ),
            OCRRecognizedText(
                text: "8022",
                boundingBox: CGRect(x: 0.1, y: 0.4, width: 0.2, height: 0.08),
                confidence: 0.8,
                role: .segment
            )
        ]
        let base = OCRResult(
            extractedText: "Gallons 8022",
            confidence: 0.9,
            recognizedTexts: lines
        )
        let context = OCRContext(
            textTypes: [.number],
            language: .english,
            extractionHints: ["gallons": "Gallons"],
            extractionMode: .custom,
            fieldRanges: ["gallons": ValueRange(min: 0, max: 100)],
            fieldFractionDigits: ["gallons": 3]
        )
        let outcome = service.structuredExtractionOutcome(
            from: base,
            context: context,
            recognitionLines: lines
        )

        #expect(outcome.structuredData["gallons"] == "8.022")
        #expect(outcome.adjustedFields["gallons"]?.contains("Decimal") == true)
        let expected = 0.8 * OCRConfidenceComposition.adjustedFieldMultiplier
        #expect(abs((outcome.fieldSegments["gallons"]?.confidence ?? -1) - expected) < 0.0001)
    }
}
