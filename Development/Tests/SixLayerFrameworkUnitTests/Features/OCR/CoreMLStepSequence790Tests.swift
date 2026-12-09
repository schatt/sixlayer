//
//  CoreMLStepSequence790Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Deliberate-red coverage for thin CoreML recipe builder factories (#790).
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("CoreML recipe builder factories (#790)")
struct CoreMLStepSequence790Tests {

    @Test func singleStepReturnsInspectableN1FullOCRRecipeWithoutHardcodedFilenames() async throws {
        let supply = CoreMLStepSupply.runner { _ in
            .ocrResult(
                OCRResult(
                    extractedText: "12.34",
                    confidence: 0.95,
                    boundingBoxes: [],
                    structuredData: [:]
                )
            )
        }

        let sequence = CoreMLStepSequence.singleStep(
            id: "full-read",
            name: "Full OCR",
            supply: supply,
            kind: .fullOCR,
            whenIncomplete: .fail
        )

        #expect(sequence.steps.count == 1)
        #expect(sequence.whenIncomplete == .fail)

        let step = try #require(sequence.steps.first)
        #expect(step.id == "full-read")
        #expect(step.name == "Full OCR")
        #expect(step.kind == .fullOCR)
        #expect(step.outputType == .ocrResult)
        #expect(step.outputRole == .ocrResultMerge)
        #expect(step.inputs.isEmpty)
        #expect(Self.supplyIsRunner(step.supply))

        let result = try await sequence.execute(image: testImage())
        #expect(result.extractedText == "12.34")
        #expect(result.attempts.map(\.id) == ["step:full-read"])
    }

    @Test func displayOCRBuildsEditablePanelThenReadRecipeFromClientSupplies() async throws {
        let panel = CoreMLStep(
            id: "panel",
            name: "Locate digit panel",
            supply: .runner { input in
                .panelRect(
                    DisplayOCRNormalizedBox(
                        pixelRect: CGRect(x: 0, y: 0, width: input.image.width, height: input.image.height),
                        imageWidth: input.image.width,
                        imageHeight: input.image.height
                    )
                )
            },
            outputType: .panelRect,
            outputRole: .decodeSlot(.panelRegion)
        )
        let readSupply = CoreMLStepSupply.runner { input in
            guard case .panelRect? = input.artifacts["panel"] else {
                throw DisplayOCRPanelStepError.panelNotFound
            }
            return .text("56.78", confidence: 0.88)
        }

        let sequence = CoreMLStepSequence.displayOCR(
            panel: panel,
            readID: "read",
            readName: "Read panel",
            readSupply: readSupply,
            readKind: nil,
            additionalSteps: [
                CoreMLStep(
                    id: "labels",
                    name: "Printed labels",
                    supply: .runner { _ in
                        .recognizedTexts([
                            OCRRecognizedText(
                                text: "TOTAL",
                                boundingBox: CGRect(x: 0, y: 0, width: 0.1, height: 0.1),
                                confidence: 0.7
                            )
                        ])
                    },
                    outputType: .recognizedTexts,
                    outputRole: .decodeSlot(.printedLabels)
                )
            ],
            whenIncomplete: .fail
        )

        #expect(sequence.steps.map(\.id) == ["panel", "read", "labels"])
        let read = try #require(sequence.steps[1])
        #expect(read.name == "Read panel")
        #expect(read.kind == nil)
        #expect(read.outputType == .ocrText)
        #expect(read.outputRole == .decodeSlot(.segmentText))
        #expect(read.inputs == [CoreMLStepInputReference("panel", type: .panelRect)])
        #expect(Self.supplyIsRunner(read.supply))

        // Structure stays editable: clients can rebuild from public steps.
        let rebuilt = CoreMLStepSequence(
            steps: Array(sequence.steps.dropLast()),
            whenIncomplete: sequence.whenIncomplete
        )
        #expect(rebuilt.steps.map(\.id) == ["panel", "read"])

        let result = try await sequence.execute(image: testImage())
        #expect(result.extractedText == "56.78")
        #expect(result.stepSlotProvenance[.segmentText] == "step:read")
        #expect(result.stepSlotProvenance[.printedLabels] == "step:labels")
        #expect(result.stepArtifacts[.panelRegion] != nil)
    }

    @Test func ssocrAsStepsReturnsVisibleTwoStepRecipeClientsCanInspect() async throws {
        let locator = DisplayOCRPanelLocator { image in
            CGRect(x: 0, y: 0, width: image.width, height: image.height)
        }

        let sequence = CoreMLStepSequence.ssocrAsSteps(
            panelID: "panel",
            panelName: "Locate digit panel",
            readID: "read",
            readName: "Read seven-segment digits",
            panelLocator: locator,
            decode: { image in
                OCRResult(
                    extractedText: "9.99",
                    confidence: 0.91,
                    boundingBoxes: [],
                    structuredData: ["price": "9.99"]
                )
            },
            whenIncomplete: .fail
        )

        #expect(sequence.steps.count == 2)
        #expect(sequence.steps.map(\.id) == ["panel", "read"])
        #expect(sequence.steps[0].outputType == .panelRect)
        #expect(sequence.steps[0].outputRole == .decodeSlot(.panelRegion))
        #expect(sequence.steps[1].outputType == .ocrResult)
        #expect(sequence.steps[1].outputRole == .ocrResultMerge)
        #expect(sequence.steps[1].inputs == [CoreMLStepInputReference("panel", type: .panelRect)])
        #expect(sequence.steps[0].kind == nil)
        #expect(sequence.steps[1].kind == nil)

        let result = try await sequence.execute(image: testImage())
        #expect(result.extractedText == "9.99")
        #expect(result.structuredData["price"] == "9.99")
        #expect(result.attempts.map(\.id) == ["step:panel", "step:read"])
        #expect(result.stepSlotProvenance[.panelRegion] == "step:panel")
    }

    @Test func singleStepPassesThroughClientOwnedURLSupplyUnchanged() throws {
        let clientURL = URL(fileURLWithPath: "/tmp/client-owned-full-ocr.mlmodel")
        let sequence = CoreMLStepSequence.singleStep(
            supply: .url(clientURL),
            kind: .fullOCR
        )
        let step = try #require(sequence.steps.first)
        guard case .url(let passed) = step.supply else {
            Issue.record("singleStep must preserve client .url supply")
            return
        }
        #expect(passed == clientURL)
        #expect(passed.lastPathComponent == "client-owned-full-ocr.mlmodel")
    }

    private static func supplyIsRunner(_ supply: CoreMLStepSupply) -> Bool {
        if case .runner = supply { return true }
        return false
    }

    private func testImage() throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(
            CGContext(
                data: nil,
                width: 8,
                height: 8,
                bitsPerComponent: 8,
                bytesPerRow: 32,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        return try #require(context.makeImage())
    }
}
