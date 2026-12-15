//
//  CoreMLStepSequence797Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Structured fill provenance + deterministic multi-panel model crop (#797).
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("CoreML step sequence fill provenance and panel crop (#797)")
struct CoreMLStepSequence797Tests {

    @Test func fillMissingRecordsStructuredFieldsProvenance() async throws {
        let panel = DisplayOCRNormalizedBox(x: 0.1, y: 0.2, width: 0.7, height: 0.4)
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "panel",
                    name: "Panel",
                    supply: .runner { _ in .panelRect(panel) },
                    outputType: .panelRect,
                    outputRole: .decodeSlot(.panelRegion)
                )
            ],
            whenIncomplete: .fillFromMode(.ssocr)
        )

        let result = try await sequence.execute(image: testImage()) { _, _ in
            OCRResult(
                extractedText: "",
                confidence: 0.8,
                structuredData: ["total": "34.99", "quantity": "10.000"]
            )
        }

        #expect(result.chosenPanelRect == panel)
        #expect(
            result.structuredData == [
                "total": "34.99",
                "quantity": "10.000"
            ]
        )
        #expect(result.stepSlotProvenance[.panelRegion] == "step:panel")
        #expect(result.stepSlotProvenance[.structuredFields] == "fill:ssocr")
        #expect(result.attempts.map(\.id).contains("fill:ssocr"))
    }

    @Test func modelImagePrefersPanelInputIdAmongMultiplePanelRects() throws {
        let preferred = DisplayOCRNormalizedBox(x: 0.1, y: 0.1, width: 0.4, height: 0.4)
        let distractor = DisplayOCRNormalizedBox(x: 0.5, y: 0.5, width: 0.2, height: 0.2)
        let image = try testImage(width: 100, height: 100)
        // Insert distractors before `"panel"` so unordered/first-value walks pick wrong.
        let input = CoreMLStepInput(
            image: image,
            artifacts: [
                "zzz": .panelRect(distractor),
                "panel": .panelRect(preferred),
                "aaa": .panelRect(distractor)
            ]
        )

        #expect(input.preferredPanelInputID == "panel")
        let cropped = input.modelImage
        #expect(cropped.width == 40)
        #expect(cropped.height == 40)
    }

    @Test func modelImageFallsBackToLexicographicallyFirstPanelInputId() throws {
        let preferred = DisplayOCRNormalizedBox(x: 0.0, y: 0.0, width: 0.5, height: 0.5)
        let distractor = DisplayOCRNormalizedBox(x: 0.5, y: 0.5, width: 0.25, height: 0.25)
        let image = try testImage(width: 100, height: 100)
        let input = CoreMLStepInput(
            image: image,
            artifacts: [
                "zeta": .panelRect(distractor),
                "alpha": .panelRect(preferred)
            ]
        )

        #expect(input.preferredPanelInputID == "alpha")
        let cropped = input.modelImage
        #expect(cropped.width == 50)
        #expect(cropped.height == 50)
    }

    private func testImage(width: Int = 2, height: Int = 2) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        return try #require(context.makeImage())
    }
}
