//
//  CoreMLStepSequence794Tests.swift
//  SixLayerFrameworkTests
//
//  #794: ordered-linear execution remains the contract after evaluating
//  DAG / parallel / branching graphs against measured client recipes.
//

import Foundation
import Testing
@testable import SixLayerFramework
import CoreGraphics

@Suite("Core ML step sequence graph evaluation (#794)")
struct CoreMLStepSequence794Tests {

    /// Independent steps (no mutual inputs) still run one-at-a-time in array order.
    /// Parallel scheduling would overlap enters before leaves and break provenance order.
    @Test func independentStepsExecuteSequentiallyWithoutOverlap() async throws {
        let gate = SequentialOverlapGate()
        let gallons = CoreMLDecodeSlotID(rawValue: "gallons")
        let total = CoreMLDecodeSlotID(rawValue: "total")

        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "gallons",
                    name: "Gallons",
                    supply: .runner { _ in
                        try await gate.enter("gallons")
                        try await Task.sleep(for: .milliseconds(40))
                        await gate.leave("gallons")
                        return .text("10.000", confidence: 0.9)
                    },
                    outputType: .ocrText,
                    outputRole: .decodeSlot(gallons)
                ),
                CoreMLStep(
                    id: "total",
                    name: "Total",
                    supply: .runner { _ in
                        try await gate.enter("total")
                        try await Task.sleep(for: .milliseconds(40))
                        await gate.leave("total")
                        return .text("34.99", confidence: 0.9)
                    },
                    outputType: .ocrText,
                    outputRole: .decodeSlot(total)
                )
            ]
        )

        let result = try await sequence.execute(image: testImage())

        #expect(await gate.hadOverlap == false)
        #expect(
            await gate.events == [
                "enter:gallons",
                "leave:gallons",
                "enter:total",
                "leave:total"
            ]
        )
        #expect(result.attempts.map(\.id) == ["step:gallons", "step:total"])
        #expect(result.stepSlotProvenance[gallons] == "step:gallons")
        #expect(result.stepSlotProvenance[total] == "step:total")
    }

    /// Client-owned “branching” is choosing a sequence up front, not mid-graph conditionals.
    @Test func clientsExpressAlternatesAsSeparateOrderedSequences() async throws {
        let vision = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "vision",
                    name: "Vision",
                    supply: .runner { _ in .text("vision", confidence: 0.5) },
                    outputType: .ocrText,
                    outputRole: .decodeSlot(.segmentText)
                )
            ]
        )
        let ssocr = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "ssocr",
                    name: "SSOCR",
                    supply: .runner { _ in .text("ssocr", confidence: 0.9) },
                    outputType: .ocrText,
                    outputRole: .decodeSlot(.segmentText)
                )
            ]
        )

        let image = try testImage()
        let visionResult = try await vision.execute(image: image)
        let ssocrResult = try await ssocr.execute(image: image)

        #expect(visionResult.extractedText == "vision")
        #expect(ssocrResult.extractedText == "ssocr")
        #expect(visionResult.attempts.map(\.id) == ["step:vision"])
        #expect(ssocrResult.attempts.map(\.id) == ["step:ssocr"])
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

/// Records enter/leave so overlapping concurrent runners are observable.
private actor SequentialOverlapGate {
    private(set) var events: [String] = []
    private(set) var hadOverlap = false
    private var active = 0

    func enter(_ id: String) throws {
        active += 1
        if active > 1 {
            hadOverlap = true
        }
        events.append("enter:\(id)")
    }

    func leave(_ id: String) {
        active -= 1
        events.append("leave:\(id)")
    }
}
