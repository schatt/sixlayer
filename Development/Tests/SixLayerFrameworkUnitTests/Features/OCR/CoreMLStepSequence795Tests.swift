//
//  CoreMLStepSequence795Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Evaluation coverage for #795: whole-ssocr as one runner step vs peer `.ssocr`.
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("CoreML whole-ssocr single-step evaluation (#795)")
struct CoreMLStepSequence795Tests {

    /// Wrapping production ssocr as N=1 `.ocrResultMerge` collapses the inner
    /// attempt ladder into a single `step:<id>` row. That is worse for
    /// production-parity comparison matrices than peer `.ssocr`, so SixLayer
    /// does not maintain a whole-ssocr single-step recipe or helper.
    @Test func wholeSsocrSingleStepCollapsesInnerAttempts() async throws {
        let innerAttempts = [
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
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "ssocr-baseline",
                    name: "Whole ssocr as one step",
                    supply: .runner { _ in
                        .ocrResult(
                            OCRResult(
                                extractedText: "1.23",
                                confidence: 0.9,
                                attempts: innerAttempts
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
        #expect(result.attempts.map(\.id) == ["step:ssocr-baseline"])
        #expect(!result.attempts.map(\.id).contains("mask"))
        #expect(!result.attempts.map(\.id).contains("locate:classical"))
    }

    /// Comparison matrices that need uniform `.step` attempt ids can already
    /// use client-owned N=1 runners with identical ids/roles — no framework
    /// whole-ssocr helper required. Peer `.ssocr` remains the production
    /// baseline when attempt-ladder fidelity matters.
    @Test func clientOwnedN1CellsSupportUniformStepComparisonWithoutHelper() async throws {
        let baseline = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "cell",
                    name: "Baseline cell",
                    supply: .runner { _ in
                        .ocrResult(
                            OCRResult(extractedText: "10.000", confidence: 0.91)
                        )
                    },
                    outputType: .ocrResult,
                    outputRole: .ocrResultMerge
                )
            ]
        )
        let candidate = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "cell",
                    name: "Candidate cell",
                    supply: .runner { _ in
                        .ocrResult(
                            OCRResult(extractedText: "10.001", confidence: 0.88)
                        )
                    },
                    outputType: .ocrResult,
                    outputRole: .ocrResultMerge
                )
            ]
        )
        let image = try testImage()

        let baselineResult = try await baseline.execute(image: image)
        let candidateResult = try await candidate.execute(image: image)

        #expect(baselineResult.attempts.map(\.id) == ["step:cell"])
        #expect(candidateResult.attempts.map(\.id) == ["step:cell"])
        #expect(baselineResult.extractedText == "10.000")
        #expect(candidateResult.extractedText == "10.001")
        #expect(OCRProcessingMode.allCases.contains(.ssocr))
        #expect(OCRProcessingMode.allCases.contains(.step))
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
