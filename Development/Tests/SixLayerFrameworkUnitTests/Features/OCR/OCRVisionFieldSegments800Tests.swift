//
//  OCRVisionFieldSegments800Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Vision structured extraction must return pipeline fieldSegments (#800).
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("Vision structured field segments (#800)")
struct OCRVisionFieldSegments800Tests {

    @Test func processStructuredExtraction_includesCalculatedFieldSegmentsFromPipeline() async throws {
        let (fileURL, entity) = try HintsTestFixtures.writeHintsFile(modelName: "OCR800VisionSegments", json: [
            "pricePerGallon": ["ocrHints": ["price per gallon"]],
            "gallons": ["ocrHints": ["gallons"]],
            "totalCost": [
                "ocrHints": ["total"],
                "calculationGroups": [[
                    "id": "fuel_800",
                    "formula": "totalCost = pricePerGallon * gallons",
                    "dependentFields": ["pricePerGallon", "gallons"],
                    "priority": 1
                ]]
            ]
        ])
        defer { HintsTestFixtures.cleanup(fileURL) }

        let lines = ["Price per gallon 3.50", "Gallons 10.00"]
        let stale = OCRFieldSegment(text: "not-from-pipeline", boundingBox: .zero, confidence: 0.1)
        let base = OCRResult(
            extractedText: lines.joined(separator: "\n"),
            confidence: 0.9,
            boundingBoxes: [
                CGRect(x: 0.1, y: 0.7, width: 0.4, height: 0.08),
                CGRect(x: 0.1, y: 0.4, width: 0.4, height: 0.08)
            ],
            processingTime: 0.02,
            language: .english,
            fieldSegments: ["staleField": stale],
            outcome: .success,
            attempts: [
                OCRAttemptRecord(
                    id: "vision:accurate",
                    text: lines.joined(separator: "\n"),
                    confidence: 0.9,
                    outcome: .success,
                    chosen: true
                )
            ]
        )

        let service = OCRService(hintsLoader: HintsTestFixtures.loader(for: fileURL))
        service.structuredVisionReader = FixedStructuredVisionRead(result: base, recognizedLineTexts: lines)

        let context = OCRContext(
            textTypes: [.price, .number],
            language: .english,
            extractionMode: .automatic,
            entityName: entity,
            processingMode: .accurate
        )

        let result = try await service.processStructuredExtraction(PlatformImage(), context: context)

        #expect(result.structuredData["pricePerGallon"] == "3.50")
        #expect(result.structuredData["gallons"] == "10.00")
        #expect(result.structuredData["totalCost"] == "35.0")
        #expect(result.fieldSegments["staleField"] == nil)
        let expected = OCRConfidenceComposition.product(of: [0.9, 0.9])
        #expect(result.fieldSegments["totalCost"]?.text == "35.0")
        #expect(abs((result.fieldSegments["totalCost"]?.confidence ?? -1) - expected) < 0.0001)
        #expect(result.attempts.map(\.id) == ["vision:accurate"])
    }
}

private struct FixedStructuredVisionRead: StructuredVisionReading {
    let result: OCRResult
    let recognizedLineTexts: [String]

    func read(context: OCRContext) async throws -> (result: OCRResult, recognizedLineTexts: [String]) {
        (result: result, recognizedLineTexts: recognizedLineTexts)
    }
}
