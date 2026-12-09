//
//  CoreMLStepSequence795Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Create delivery for #795: N=1 ssocr single-step recipe.
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("CoreML ssocr single-step recipe (#795)")
struct CoreMLStepSequence795Tests {

    @Test func ssocrSingleStepBuildsOneOCRResultMergeStep() throws {
        let sequence = CoreMLStepSequence.ssocrSingleStep()

        #expect(sequence.steps.count == 1)
        let step = try #require(sequence.steps.first)
        #expect(step.id == "ssocr")
        #expect(step.name == "Seven-segment OCR")
        #expect(step.outputType == .ocrResult)
        #expect(step.outputRole == .ocrResultMerge)
        #expect(step.inputs.isEmpty)
        if case .runner = step.supply {
            // expected
        } else {
            Issue.record("ssocr single-step supply must be a runner")
        }
    }

    @Test func ssocrStepFactoryMatchesSingleStepRecipeDefaults() throws {
        let step = CoreMLStep.ssocr()
        let sequence = CoreMLStepSequence.ssocrSingleStep()
        let only = try #require(sequence.steps.first)

        #expect(step.id == only.id)
        #expect(step.name == only.name)
        #expect(step.outputType == only.outputType)
        #expect(step.outputRole == only.outputRole)
    }

    @Test func ssocrSingleStepHonorsCustomIdentity() throws {
        let sequence = CoreMLStepSequence.ssocrSingleStep(
            id: "baseline",
            name: "Baseline ssocr cell"
        )
        let step = try #require(sequence.steps.first)

        #expect(sequence.steps.count == 1)
        #expect(step.id == "baseline")
        #expect(step.name == "Baseline ssocr cell")
    }

    @Test func ssocrSingleStepExecutesThroughOCRServiceAsStepMode() async throws {
        let sequence = CoreMLStepSequence.ssocrSingleStep(id: "ssocr")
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

        #expect(result.attempts.map(\.id) == ["step:ssocr"])
        #expect(result.attempts.count == 1)
    }

    @Test func ssocrSingleStepCollapsesInnerAttemptsToStepRow() async throws {
        // Honest contract: N=1 merge replaces inner ladder rows with step:<id>.
        // The recipe is still the uniform `.step` comparison cell.
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "ssocr",
                    name: "Injected ladder",
                    supply: .runner { _ in
                        .ocrResult(
                            OCRResult(
                                extractedText: "1.23",
                                confidence: 0.9,
                                attempts: [
                                    OCRAttemptRecord(
                                        id: "locate:classical",
                                        text: "1.23",
                                        confidence: 0.5,
                                        duration: 0.01,
                                        outcome: .success
                                    ),
                                    OCRAttemptRecord(
                                        id: "mask",
                                        text: "1.23",
                                        confidence: 0.9,
                                        duration: 0.02,
                                        outcome: .success,
                                        chosen: true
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

        let result = try await sequence.execute(image: testImage())

        #expect(result.extractedText == "1.23")
        #expect(result.attempts.map(\.id) == ["step:ssocr"])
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
