//
//  CoreMLStepSequence773Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Deliberate-red coverage for the #773 `.step` runtime shell.
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("CoreML step sequence shell (#773)")
struct CoreMLStepSequence773Tests {

    @Test func stepIsAFlatPeerModeAndContextCarriesItsSequence() throws {
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "read",
                    name: "Read",
                    supply: .runner { _ in
                        .text("12.34", confidence: 0.9)
                    },
                    outputType: .ocrText,
                    outputRole: .decodeSlot(.segmentText)
                )
            ]
        )

        #expect(OCRProcessingMode.step.rawValue == "step")
        #expect(OCRProcessingMode.step.displayName == "Core ML steps")
        #expect(OCRProcessingMode.allCases.contains(.step))
        #expect(OCRContext(processingMode: .step, stepSequence: sequence).stepSequence?.steps.count == 1)
    }

    @Test func invalidSequenceDefinitionsFailClosed() async throws {
        let image = try testImage()

        await #expect(throws: CoreMLStepSequenceError.emptySequence) {
            try await CoreMLStepSequence(steps: []).execute(image: image)
        }

        let duplicate = CoreMLStep(
            id: "same",
            name: "Same",
            supply: .runner { _ in .text("x", confidence: 1) },
            outputType: .ocrText,
            outputRole: .feedForward
        )
        await #expect(throws: CoreMLStepSequenceError.duplicateStepID("same")) {
            try await CoreMLStepSequence(steps: [duplicate, duplicate]).execute(image: image)
        }

        let forwardReference = CoreMLStep(
            id: "first",
            name: "First",
            supply: .runner { _ in .text("x", confidence: 1) },
            outputType: .ocrText,
            inputs: [.init("later", type: .ocrText)],
            outputRole: .feedForward
        )
        await #expect(throws: CoreMLStepSequenceError.inputNotAvailable(stepID: "first", inputID: "later")) {
            try await CoreMLStepSequence(steps: [forwardReference]).execute(image: image)
        }

        let selfReference = CoreMLStep(
            id: "self",
            name: "Self",
            supply: .runner { _ in .text("x", confidence: 1) },
            outputType: .ocrText,
            inputs: [.init("self", type: .ocrText)],
            outputRole: .feedForward
        )
        await #expect(throws: CoreMLStepSequenceError.inputNotAvailable(stepID: "self", inputID: "self")) {
            try await CoreMLStepSequence(steps: [selfReference]).execute(image: image)
        }

        let consumer = CoreMLStep(
            id: "consumer",
            name: "Consumer",
            supply: .runner { _ in .text("x", confidence: 1) },
            outputType: .ocrText,
            inputs: [
                .init("same", type: .ocrText),
                .init("same", type: .ocrText)
            ],
            outputRole: .decodeSlot(.segmentText)
        )
        await #expect(throws: CoreMLStepSequenceError.duplicateInputID(stepID: "consumer", inputID: "same")) {
            try await CoreMLStepSequence(steps: [duplicate, consumer]).execute(image: image)
        }

        let wrongInputType = CoreMLStep(
            id: "wrong-type",
            name: "Wrong type",
            supply: .runner { _ in .text("x", confidence: 1) },
            outputType: .ocrText,
            inputs: [.init("same", type: .structuredData)],
            outputRole: .decodeSlot(.segmentText)
        )
        await #expect(
            throws: CoreMLStepSequenceError.inputTypeMismatch(
                stepID: "wrong-type",
                inputID: "same",
                expected: .structuredData,
                actual: .ocrText
            )
        ) {
            try await CoreMLStepSequence(steps: [duplicate, wrongInputType]).execute(image: image)
        }
    }

    @Test func orderedRunnersReceivePriorArtifactsAndMergeAFullResult() async throws {
        let trace = StepTrace()
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "panel",
                    name: "Panel",
                    supply: .runner { _ in
                        await trace.record("panel")
                        return .panelRect(DisplayOCRNormalizedBox(x: 0.1, y: 0.2, width: 0.7, height: 0.4))
                    },
                    outputType: .panelRect,
                    outputRole: .feedForward
                ),
                CoreMLStep(
                    id: "read",
                    name: "Read",
                    supply: .runner { input in
                        await trace.record("read")
                        #expect(input.artifacts["panel"]?.type == .panelRect)
                        return .ocrResult(
                            OCRResult(
                                extractedText: "12.34",
                                confidence: 0.92,
                                structuredData: ["total": "12.34"],
                                extractionConfidence: 0.88
                            )
                        )
                    },
                    outputType: .ocrResult,
                    inputs: [.init("panel", type: .panelRect)],
                    outputRole: .ocrResultMerge
                )
            ]
        )

        let result = try await sequence.execute(image: testImage())

        #expect(await trace.values == ["panel", "read"])
        #expect(result.extractedText == "12.34")
        #expect(result.structuredData == ["total": "12.34"])
        #expect(result.attempts.map(\.id) == ["step:panel", "step:read"])
        #expect(result.attempts.last?.chosen == true)
    }

    @Test func laterDecodeSlotWinsAndEveryContributorKeepsProvenance() async throws {
        let sequence = CoreMLStepSequence(
            steps: [
                textStep(id: "first", value: "111"),
                textStep(id: "second", value: "222")
            ],
            whenIncomplete: .fail
        )

        let result = try await sequence.execute(image: testImage())

        #expect(result.extractedText == "222")
        #expect(result.attempts.map(\.id) == ["step:first", "step:second"])
        #expect(result.attempts.map(\.chosen) == [true, true])
        #expect(result.stepSlotProvenance[.segmentText] == "step:second")
    }

    @Test func explicitFillModeIsVisibleAndDoesNotBecomeAStepOnlyWin() async throws {
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "features",
                    name: "Features",
                    supply: .runner { _ in .text("internal", confidence: 0.7) },
                    outputType: .ocrText,
                    outputRole: .feedForward
                )
            ],
            whenIncomplete: .fillFromMode(.ssocr)
        )

        let result = try await sequence.execute(image: testImage()) { mode, _ in
            #expect(mode == .ssocr)
            return OCRResult(extractedText: "77.40", confidence: 0.8)
        }

        #expect(result.extractedText == "77.40")
        #expect(result.attempts.map(\.id) == ["step:features", "fill:ssocr"])
        #expect(result.attempts.first?.chosen == false)
        #expect(result.attempts.last?.chosen == true)
    }

    @Test func explicitFillCompletesPartialSlotsWithoutReplacingStepOutput() async throws {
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
            OCRResult(extractedText: "77.40", confidence: 0.8)
        }

        #expect(result.extractedText == "77.40")
        #expect(result.chosenPanelRect == panel)
        #expect(result.stepSlotProvenance[.panelRegion] == "step:panel")
        #expect(result.stepSlotProvenance[.segmentText] == "fill:ssocr")
        #expect(result.attempts.map { $0.id } == ["step:panel", "fill:ssocr"])
    }

    @Test func cancellationAfterARunnerStopsSchedulingLaterSteps() async throws {
        let trace = StepTrace()
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "cancel",
                    name: "Cancel",
                    supply: .runner { _ in
                        await trace.record("cancel")
                        while !Task.isCancelled {
                            await Task.yield()
                        }
                        return .text("unused", confidence: 1)
                    },
                    outputType: .ocrText,
                    outputRole: .feedForward
                ),
                CoreMLStep(
                    id: "must-not-run",
                    name: "Must not run",
                    supply: .runner { _ in
                        await trace.record("must-not-run")
                        return .text("wrong", confidence: 1)
                    },
                    outputType: .ocrText,
                    outputRole: .decodeSlot(.segmentText)
                )
            ]
        )

        let task = Task {
            try await sequence.execute(image: testImage())
        }
        while await trace.values.isEmpty {
            await Task.yield()
        }
        task.cancel()
        let result = try await task.value

        #expect(result.outcome == .cancelled)
        #expect(await trace.values == ["cancel"])
        #expect(result.attempts.map(\.id) == ["step:cancel"])
        #expect(result.attempts.first?.outcome == .cancelled)
    }

    @Test func modelURLSupplyFailsClosedWhenItCannotNormalizeToARunner() async throws {
        let missingURL = URL(
            fileURLWithPath: "/tmp/sixlayer-missing-step-model-\(UUID().uuidString).mlmodel"
        )
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "read",
                    name: "Read",
                    supply: .url(missingURL),
                    kind: .text,
                    outputType: .ocrText,
                    outputRole: .decodeSlot(.segmentText)
                )
            ]
        )

        await #expect(throws: CoreMLStepSequenceError.modelLoadFailed(stepID: "read")) {
            try await sequence.execute(image: testImage())
        }
    }

    @Test func unknownModelKindFailsClosedBeforeLoadingModelBytes() async throws {
        let unknownKind = CoreMLStepKindID(rawValue: "client-invented-without-adapter")
        let missingURL = URL(
            fileURLWithPath: "/tmp/sixlayer-missing-step-model-\(UUID().uuidString).mlmodel"
        )
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "unknown",
                    name: "Unknown adapter",
                    supply: .url(missingURL),
                    kind: unknownKind,
                    outputType: .ocrText,
                    outputRole: .decodeSlot(.segmentText)
                )
            ]
        )

        await #expect(throws: CoreMLStepSequenceError.unsupportedModelKind(unknownKind)) {
            try await sequence.execute(image: testImage())
        }
    }

    @Test func builtInModelKindRejectsAnIncompatibleCatalogOutputBeforeLoading() async throws {
        let missingURL = URL(
            fileURLWithPath: "/tmp/sixlayer-missing-step-model-\(UUID().uuidString).mlmodel"
        )
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "wrong-output",
                    name: "Wrong output",
                    supply: .url(missingURL),
                    kind: .text,
                    outputType: .ocrResult,
                    outputRole: .ocrResultMerge
                )
            ]
        )

        await #expect(
            throws: CoreMLStepSequenceError.modelKindOutputTypeMismatch(
                stepID: "wrong-output",
                kind: .text,
                expected: .ocrText,
                actual: .ocrResult
            )
        ) {
            try await sequence.execute(image: testImage())
        }
    }

    @Test func sevenStepTypedArtifactChainExecutesInArrayOrder() async throws {
        let trace = StepTrace()
        let steps = (1...7).map { index in
            let id = "step-\(index)"
            let priorID = index == 1 ? nil : "step-\(index - 1)"
            return CoreMLStep(
                id: id,
                name: "Step \(index)",
                supply: .runner { input in
                    await trace.record(id)
                    if let priorID {
                        #expect(input.artifacts.keys.sorted() == [priorID])
                        #expect(input.artifacts[priorID]?.type == .structuredData)
                    } else {
                        #expect(input.artifacts.isEmpty)
                    }
                    return .structuredData(["index": "\(index)"], confidence: 1)
                },
                outputType: .structuredData,
                inputs: priorID.map { [.init($0, type: .structuredData)] } ?? [],
                outputRole: index == 7 ? .decodeSlot(.color) : .feedForward
            )
        }
        let sequence = CoreMLStepSequence(steps: steps, whenIncomplete: .none)

        let result = try await sequence.execute(image: testImage())

        #expect(await trace.values == (1...7).map { "step-\($0)" })
        #expect(result.attempts.map(\.id) == (1...7).map { "step:step-\($0)" })
        #expect(result.stepSlotProvenance[.color] == "step:step-7")
    }

    @Test func ocrServiceMaterializesACompleteMultiSlotPumpRecipe() async throws {
        let panel = DisplayOCRNormalizedBox(x: 0.1, y: 0.2, width: 0.7, height: 0.4)
        let pumpFields = CoreMLDecodeSlotID(rawValue: "pumpFields")
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "panel",
                    name: "Panel",
                    supply: .runner { _ in .panelRect(panel) },
                    outputType: .panelRect,
                    outputRole: .decodeSlot(.panelRegion)
                ),
                CoreMLStep(
                    id: "read",
                    name: "Read",
                    supply: .runner { input in
                        #expect(input.artifacts["panel"]?.type == .panelRect)
                        return .text("10.000 3.499 34.99", confidence: 0.94)
                    },
                    outputType: .ocrText,
                    inputs: [.init("panel", type: .panelRect)],
                    outputRole: .decodeSlot(.segmentText)
                ),
                CoreMLStep(
                    id: "fields",
                    name: "Pump fields",
                    supply: .runner { input in
                        #expect(input.artifacts["read"]?.type == .ocrText)
                        return .structuredData(
                            [
                                "quantity": "10.000",
                                "unitPrice": "3.499",
                                "total": "34.99"
                            ],
                            confidence: 0.91
                        )
                    },
                    outputType: .structuredData,
                    inputs: [.init("read", type: .ocrText)],
                    outputRole: .decodeSlot(pumpFields)
                )
            ]
        )
        let context = OCRContext(processingMode: .step, stepSequence: sequence)
        let image = PlatformImage(cgImage: try testImage())

        let result = try await OCRService().processStructuredExtraction(image, context: context)

        #expect(result.extractedText == "10.000 3.499 34.99")
        #expect(
            result.structuredData == [
                "quantity": "10.000",
                "unitPrice": "3.499",
                "total": "34.99"
            ]
        )
        #expect(result.chosenPanelRect == panel)
        #expect(result.stepSlotProvenance[.panelRegion] == "step:panel")
        #expect(result.stepSlotProvenance[.segmentText] == "step:read")
        #expect(result.stepSlotProvenance[pumpFields] == "step:fields")
        #expect(result.outcome == .success)
    }

    @Test func fullResultStepAndPeerModesRemainSelectable() async throws {
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "full",
                    name: "Full pump OCR",
                    supply: .runner { _ in
                        .ocrResult(
                            OCRResult(
                                extractedText: "34.99",
                                confidence: 0.96,
                                structuredData: ["total": "34.99"]
                            )
                        )
                    },
                    outputType: .ocrResult,
                    outputRole: .ocrResultMerge
                )
            ]
        )
        let context = OCRContext(processingMode: .step, stepSequence: sequence)
        let strategy = OCRStrategy(
            supportedTextTypes: [.general],
            supportedLanguages: [.english],
            processingMode: .step
        )

        let result = try await OCRService().processImage(
            PlatformImage(cgImage: testImage()),
            context: context,
            strategy: strategy
        )

        #expect(result.extractedText == "34.99")
        #expect(result.structuredData == ["total": "34.99"])
        #expect([.fast, .standard, .accurate, .neural, .ssocr, .step].allSatisfy {
            OCRProcessingMode.allCases.contains($0)
        })
    }

    @Test func laterStructuredSlotWriteWinsAcrossInterleavedSlots() async throws {
        let firstSlot = CoreMLDecodeSlotID(rawValue: "first")
        let secondSlot = CoreMLDecodeSlotID(rawValue: "second")
        let sequence = CoreMLStepSequence(
            steps: [
                structuredStep(id: "first-1", value: "first", slot: firstSlot),
                structuredStep(id: "second", value: "second", slot: secondSlot),
                structuredStep(id: "first-2", value: "latest", slot: firstSlot)
            ]
        )

        let result = try await sequence.execute(image: testImage())

        #expect(result.structuredData["shared"] == "latest")
        #expect(result.stepSlotProvenance[firstSlot] == "step:first-2")
    }

    @Test func ocrServiceRequiresASequenceForStepMode() async throws {
        let image = PlatformImage(cgImage: try testImage())
        let context = OCRContext(processingMode: .step)
        let strategy = OCRStrategy(
            supportedTextTypes: [.general],
            supportedLanguages: [.english],
            processingMode: .step
        )

        await #expect(throws: CoreMLStepSequenceError.missingSequence) {
            try await OCRService().processImage(image, context: context, strategy: strategy)
        }
    }

    @Test func ocrServiceRunsTheContextSequenceForStepMode() async throws {
        let sequence = CoreMLStepSequence(
            steps: [textStep(id: "read", value: "54.32")]
        )
        let image = PlatformImage(cgImage: try testImage())
        let context = OCRContext(processingMode: .step, stepSequence: sequence)
        let strategy = OCRStrategy(
            supportedTextTypes: [.general],
            supportedLanguages: [.english],
            processingMode: .step
        )

        let result = try await OCRService().processImage(
            image,
            context: context,
            strategy: strategy
        )

        #expect(result.extractedText == "54.32")
        #expect(result.attempts.map { $0.id } == ["step:read"])
        #expect(result.stepSlotProvenance[.segmentText] == "step:read")
    }

    @Test func ocrResultMergePreservesExplicitFailureOutcomes() async throws {
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "failed-read",
                    name: "Failed read",
                    supply: .runner { _ in
                        .ocrResult(
                            OCRResult(
                                extractedText: "",
                                confidence: 0,
                                outcome: .inputFailed
                            )
                        )
                    },
                    outputType: .ocrResult,
                    outputRole: .ocrResultMerge
                ),
                CoreMLStep(
                    id: "later-success",
                    name: "Later success",
                    supply: .runner { _ in
                        .ocrResult(
                            OCRResult(extractedText: "12.34", confidence: 0.9)
                        )
                    },
                    outputType: .ocrResult,
                    outputRole: .ocrResultMerge
                )
            ]
        )

        let result = try await sequence.execute(image: testImage())

        #expect(result.outcome == .inputFailed)
        #expect(result.extractedText == "12.34")
    }

    @Test func cancellationDuringFillKeepsCancelledOutcome() async throws {
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "panel",
                    name: "Panel",
                    supply: .runner { _ in
                        .panelRect(
                            DisplayOCRNormalizedBox(x: 0.1, y: 0.1, width: 0.5, height: 0.4)
                        )
                    },
                    outputType: .panelRect,
                    outputRole: .decodeSlot(.panelRegion)
                )
            ],
            whenIncomplete: .fillFromMode(.ssocr)
        )

        let result = try await sequence.execute(image: testImage()) { _, _ in
            OCRResult(extractedText: "", confidence: 0, outcome: .cancelled)
        }

        #expect(result.outcome == .cancelled)
        #expect(result.attempts.map(\.id).contains("fill:ssocr"))
    }

    @Test func fillMissingDoesNotReplaceKeptTextBoundingBoxes() async throws {
        let stepBoxes = [CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.1)]
        let fillBoxes = [CGRect(x: 0.8, y: 0.8, width: 0.1, height: 0.1)]
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "read",
                    name: "Read",
                    supply: .runner { _ in
                        .ocrResult(
                            OCRResult(
                                extractedText: "10.000",
                                confidence: 0.9,
                                boundingBoxes: stepBoxes
                            )
                        )
                    },
                    outputType: .ocrResult,
                    outputRole: .ocrResultMerge
                )
            ],
            whenIncomplete: .fillFromMode(.ssocr)
        )

        let result = try await sequence.execute(image: testImage()) { _, _ in
            OCRResult(
                extractedText: "peer",
                confidence: 0.5,
                boundingBoxes: fillBoxes,
                recognizedTexts: [
                    OCRRecognizedText(
                        text: "TOTAL",
                        boundingBox: CGRect(x: 0, y: 0, width: 0.2, height: 0.1),
                        confidence: 0.7
                    )
                ]
            )
        }

        #expect(result.extractedText == "10.000")
        #expect(result.boundingBoxes == stepBoxes)
        #expect(result.recognizedTexts.map(\.text) == ["TOTAL"])
        #expect(result.stepSlotProvenance[.printedLabels] == "fill:ssocr")
    }

    @Test func summaryAttemptDetailOmitsHeavyStepAttemptFields() async throws {
        let boxes = [CGRect(x: 0.2, y: 0.3, width: 0.4, height: 0.1)]
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "read",
                    name: "Read",
                    supply: .runner { _ in
                        .ocrResult(
                            OCRResult(
                                extractedText: "34.99",
                                confidence: 0.95,
                                boundingBoxes: boxes,
                                structuredData: ["total": "34.99"],
                                recognizedTexts: [
                                    OCRRecognizedText(
                                        text: "TOTAL",
                                        boundingBox: CGRect(x: 0, y: 0, width: 0.1, height: 0.1),
                                        confidence: 0.8
                                    )
                                ]
                            )
                        )
                    },
                    outputType: .ocrResult,
                    outputRole: .ocrResultMerge
                )
            ]
        )

        let result = try await sequence.execute(
            image: testImage(),
            attemptDetail: .summary
        )

        #expect(result.extractedText == "34.99")
        #expect(result.attempts.count == 1)
        #expect(result.attempts[0].boundingBoxes.isEmpty)
        #expect(result.attempts[0].structuredData.isEmpty)
        #expect(result.attempts[0].recognizedTexts.isEmpty)
        #expect(result.attempts[0].text == "34.99")
    }

    private func textStep(id: String, value: String) -> CoreMLStep {
        CoreMLStep(
            id: id,
            name: id.capitalized,
            supply: .runner { _ in .text(value, confidence: 0.8) },
            outputType: .ocrText,
            outputRole: .decodeSlot(.segmentText)
        )
    }

    private func structuredStep(
        id: String,
        value: String,
        slot: CoreMLDecodeSlotID
    ) -> CoreMLStep {
        CoreMLStep(
            id: id,
            name: id.capitalized,
            supply: .runner { _ in
                .structuredData(["shared": value], confidence: 1)
            },
            outputType: .structuredData,
            outputRole: .decodeSlot(slot)
        )
    }

    private func testImage() throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(
            CGContext(
                data: nil,
                width: 2,
                height: 2,
                bitsPerComponent: 8,
                bytesPerRow: 8,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        return try #require(context.makeImage())
    }
}

private actor StepTrace {
    private(set) var values: [String] = []

    func record(_ value: String) {
        values.append(value)
    }
}
