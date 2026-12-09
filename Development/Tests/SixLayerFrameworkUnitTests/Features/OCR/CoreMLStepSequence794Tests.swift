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
                timedTextStep(id: "gallons", value: "10.000", slot: gallons, gate: gate),
                timedTextStep(id: "total", value: "34.99", slot: total, gate: gate)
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
        let vision = CoreMLStepSequence(steps: [textStep(id: "vision", value: "vision")])
        let ssocr = CoreMLStepSequence(steps: [textStep(id: "ssocr", value: "ssocr")])

        let image = try testImage()
        let visionResult = try await vision.execute(image: image)
        let ssocrResult = try await ssocr.execute(image: image)

        #expect(visionResult.extractedText == "vision")
        #expect(ssocrResult.extractedText == "ssocr")
        #expect(visionResult.attempts.map(\.id) == ["step:vision"])
        #expect(ssocrResult.attempts.map(\.id) == ["step:ssocr"])
    }

    private func textStep(id: String, value: String) -> CoreMLStep {
        CoreMLStep(
            id: id,
            name: id.capitalized,
            supply: .runner { _ in .text(value, confidence: 0.9) },
            outputType: .ocrText,
            outputRole: .decodeSlot(.segmentText)
        )
    }

    private func timedTextStep(
        id: String,
        value: String,
        slot: CoreMLDecodeSlotID,
        gate: SequentialOverlapGate
    ) -> CoreMLStep {
        CoreMLStep(
            id: id,
            name: id.capitalized,
            supply: .runner { _ in
                try await gate.enter(id)
                try await Task.sleep(for: .milliseconds(40))
                await gate.leave(id)
                return .text(value, confidence: 0.9)
            },
            outputType: .ocrText,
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
