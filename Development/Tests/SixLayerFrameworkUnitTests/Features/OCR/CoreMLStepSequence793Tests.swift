//
//  CoreMLStepSequence793Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Non-CoreML / stub-host capability and failure behavior for `.step` (#793).
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("CoreML step sequence non-CoreML hosts (#793)")
struct CoreMLStepSequence793Tests {

    @Test func supportsModelExecutionReflectsHostAndOverride() async {
        let hostDefault = CoreMLStepHostCapability.supportsModelExecution
        #if canImport(CoreML)
        #expect(hostDefault == true)
        #else
        #expect(hostDefault == false)
        #endif

        await CoreMLStepHostCapability.withSupportsModelExecution(false) {
            #expect(CoreMLStepHostCapability.supportsModelExecution == false)
        }
        await CoreMLStepHostCapability.withSupportsModelExecution(true) {
            #expect(CoreMLStepHostCapability.supportsModelExecution == true)
        }
        #expect(CoreMLStepHostCapability.supportsModelExecution == hostDefault)
    }

    @Test func requiresModelExecutionReportsURLSuppliesOnly() {
        let runnerOnly = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "panel",
                    name: "Panel",
                    supply: .runner { _ in
                        .panelRect(DisplayOCRNormalizedBox(x: 0, y: 0, width: 1, height: 1))
                    },
                    outputType: .panelRect,
                    outputRole: .decodeSlot(.panelRegion)
                )
            ]
        )
        #expect(runnerOnly.requiresModelExecution == false)

        let withURL = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "read",
                    name: "Read",
                    supply: .url(
                        URL(fileURLWithPath: "/tmp/sixlayer-793-capability.mlmodel")
                    ),
                    kind: .text,
                    outputType: .ocrText,
                    outputRole: .decodeSlot(.segmentText)
                )
            ]
        )
        #expect(withURL.requiresModelExecution == true)
    }

    @Test func urlModelSupplyOnStubHostThrowsCoreMLUnavailableNotModelLoadFailed() async throws {
        let missingURL = URL(
            fileURLWithPath: "/tmp/sixlayer-793-missing-\(UUID().uuidString).mlmodel"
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
        let image = try testImage()

        await CoreMLStepHostCapability.withSupportsModelExecution(false) {
            await #expect(
                throws: CoreMLStepSequenceError.coreMLUnavailable(stepID: "read")
            ) {
                try await sequence.execute(image: image)
            }
        }
    }

    @Test func runnerOnlySequenceStillExecutesWhenModelExecutionUnavailable() async throws {
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "read",
                    name: "Read",
                    supply: .runner { _ in
                        .text("12.34", confidence: 0.91)
                    },
                    outputType: .ocrText,
                    outputRole: .decodeSlot(.segmentText)
                )
            ]
        )
        let image = try testImage()

        let result = try await CoreMLStepHostCapability.withSupportsModelExecution(false) {
            try await sequence.execute(image: image)
        }

        #expect(result.extractedText == "12.34")
        #expect(result.stepSlotProvenance[.segmentText] == "step:read")
        #expect(result.attempts.map(\.id) == ["step:read"])
    }

    @Test func mixedRunnerAndModelSequenceFailsClosedWithCoreMLUnavailable() async throws {
        let missingURL = URL(
            fileURLWithPath: "/tmp/sixlayer-793-mixed-\(UUID().uuidString).mlmodel"
        )
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "panel",
                    name: "Panel",
                    supply: .runner { _ in
                        .panelRect(DisplayOCRNormalizedBox(x: 0.1, y: 0.2, width: 0.5, height: 0.3))
                    },
                    outputType: .panelRect,
                    outputRole: .decodeSlot(.panelRegion)
                ),
                CoreMLStep(
                    id: "read",
                    name: "Read",
                    supply: .url(missingURL),
                    kind: .text,
                    outputType: .ocrText,
                    inputs: [.init("panel", type: .panelRect)],
                    outputRole: .decodeSlot(.segmentText)
                )
            ]
        )
        let image = try testImage()

        await CoreMLStepHostCapability.withSupportsModelExecution(false) {
            await #expect(
                throws: CoreMLStepSequenceError.coreMLUnavailable(stepID: "read")
            ) {
                try await sequence.execute(image: image)
            }
        }
    }

    @Test func ocrServiceStepModeDoesNotSilentlySubstitutePeerModeWhenCoreMLUnavailable() async throws {
        let missingURL = URL(
            fileURLWithPath: "/tmp/sixlayer-793-service-\(UUID().uuidString).mlmodel"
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
        let context = OCRContext(processingMode: .step, stepSequence: sequence)
        let strategy = OCRStrategy(
            supportedTextTypes: [.general],
            supportedLanguages: [.english],
            processingMode: .step
        )
        let image = PlatformImage(cgImage: try testImage())

        await CoreMLStepHostCapability.withSupportsModelExecution(false) {
            do {
                let result = try await OCRService().processImage(
                    image,
                    context: context,
                    strategy: strategy
                )
                Issue.record(
                    "Expected coreMLUnavailable; got peer-mode or silent success: \(result.extractedText)"
                )
            } catch let error as CoreMLStepSequenceError {
                #expect(error == .coreMLUnavailable(stepID: "read"))
            } catch {
                Issue.record("Unexpected error type: \(error)")
            }
        }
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
