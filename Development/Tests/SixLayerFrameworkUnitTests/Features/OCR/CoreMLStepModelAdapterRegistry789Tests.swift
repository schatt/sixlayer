//
//  CoreMLStepModelAdapterRegistry789Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Client-registered CoreML step model adapters (#789).
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("CoreML step model adapter registry (#789)")
struct CoreMLStepModelAdapterRegistry789Tests {

    private let customKind = CoreMLStepKindID(rawValue: "client.pumpFields")
    private let otherKind = CoreMLStepKindID(rawValue: "client.color")

    @Test func registerAndUnregisterUpdatesLifecycleQueries() throws {
        let registry = CoreMLStepModelAdapterRegistry()
        #expect(!registry.isRegistered(customKind))
        #expect(registry.outputType(for: customKind) == nil)

        try registry.register(
            kind: customKind,
            outputType: .structuredData
        ) { _, input in
            try input.checkCancellation()
            return .structuredData(["quantity": "10"], confidence: 0.9)
        }

        #expect(registry.isRegistered(customKind))
        #expect(registry.outputType(for: customKind) == .structuredData)

        try registry.unregister(kind: customKind)
        #expect(!registry.isRegistered(customKind))
        #expect(registry.outputType(for: customKind) == nil)
    }

    @Test func registeringBuiltInKindsFailsClosed() throws {
        let registry = CoreMLStepModelAdapterRegistry()

        #expect(throws: CoreMLStepModelAdapterRegistryError.reservedBuiltInKind(.text)) {
            try registry.register(kind: .text, outputType: .ocrText) { _, _ in
                .text("x", confidence: 1)
            }
        }
        #expect(throws: CoreMLStepModelAdapterRegistryError.reservedBuiltInKind(.fullOCR)) {
            try registry.register(kind: .fullOCR, outputType: .ocrResult) { _, _ in
                .ocrResult(OCRResult(extractedText: "x", confidence: 1))
            }
        }
    }

    @Test func duplicateRegistrationFailsClosedUntilUnregister() throws {
        let registry = CoreMLStepModelAdapterRegistry()
        try registry.register(kind: customKind, outputType: .structuredData) { _, _ in
            .structuredData([:], confidence: 1)
        }

        #expect(throws: CoreMLStepModelAdapterRegistryError.kindAlreadyRegistered(customKind)) {
            try registry.register(kind: customKind, outputType: .ocrText) { _, _ in
                .text("nope", confidence: 1)
            }
        }

        try registry.unregister(kind: customKind)
        try registry.register(kind: customKind, outputType: .ocrText) { _, _ in
            .text("ok", confidence: 1)
        }
        #expect(registry.outputType(for: customKind) == .ocrText)
    }

    @Test func unregisterMissingOrBuiltInFailsClosed() throws {
        let registry = CoreMLStepModelAdapterRegistry()
        #expect(throws: CoreMLStepModelAdapterRegistryError.kindNotRegistered(customKind)) {
            try registry.unregister(kind: customKind)
        }
        #expect(throws: CoreMLStepModelAdapterRegistryError.reservedBuiltInKind(.text)) {
            try registry.unregister(kind: .text)
        }
    }

    @Test func concurrentRegistrationIsCollisionSafe() async throws {
        let registry = CoreMLStepModelAdapterRegistry()
        let kind = CoreMLStepKindID(rawValue: "client.concurrent")

        let outcomes = await withTaskGroup(
            of: Result<Void, Error>.self,
            returning: [Result<Void, Error>].self
        ) { group in
            for _ in 0..<16 {
                group.addTask {
                    Result {
                        try registry.register(kind: kind, outputType: .structuredData) { _, _ in
                            .structuredData(["k": "v"], confidence: 1)
                        }
                    }
                }
            }
            var collected: [Result<Void, Error>] = []
            for await outcome in group {
                collected.append(outcome)
            }
            return collected
        }

        let successes = outcomes.filter { if case .success = $0 { return true }; return false }
        let collisions = outcomes.compactMap { result -> CoreMLStepModelAdapterRegistryError? in
            guard case .failure(let error as CoreMLStepModelAdapterRegistryError) = result else {
                return nil
            }
            return error
        }

        #expect(successes.count == 1)
        #expect(collisions.count == 15)
        #expect(collisions.allSatisfy { $0 == .kindAlreadyRegistered(kind) })
        #expect(registry.isRegistered(kind))
    }

    @Test func unregisteredKindStillFailsClosedBeforeModelLoad() async throws {
        let registry = CoreMLStepModelAdapterRegistry()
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
            try await sequence.execute(image: testImage(), modelAdapters: registry)
        }
    }

    @Test func registeredKindAdvancesPastKindCheckToModelLoad() async throws {
        let registry = CoreMLStepModelAdapterRegistry()
        try registry.register(kind: customKind, outputType: .structuredData) { _, input in
            try input.checkCancellation()
            return .structuredData(["quantity": "10"], confidence: 0.88)
        }
        let missingURL = URL(
            fileURLWithPath: "/tmp/sixlayer-missing-step-model-\(UUID().uuidString).mlmodel"
        )
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "fields",
                    name: "Pump fields",
                    supply: .url(missingURL),
                    kind: customKind,
                    outputType: .structuredData,
                    outputRole: .decodeSlot(CoreMLDecodeSlotID(rawValue: "pumpFields"))
                )
            ]
        )

        await #expect(throws: CoreMLStepSequenceError.modelLoadFailed(stepID: "fields")) {
            try await sequence.execute(image: testImage(), modelAdapters: registry)
        }
    }

    @Test func registeredKindRejectsOutputTypeMismatchBeforeModelLoad() async throws {
        let registry = CoreMLStepModelAdapterRegistry()
        try registry.register(kind: customKind, outputType: .structuredData) { _, _ in
            .structuredData([:], confidence: 1)
        }
        let missingURL = URL(
            fileURLWithPath: "/tmp/sixlayer-missing-step-model-\(UUID().uuidString).mlmodel"
        )
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "wrong-output",
                    name: "Wrong output",
                    supply: .url(missingURL),
                    kind: customKind,
                    outputType: .ocrText,
                    outputRole: .decodeSlot(.segmentText)
                )
            ]
        )

        await #expect(
            throws: CoreMLStepSequenceError.modelKindOutputTypeMismatch(
                stepID: "wrong-output",
                kind: customKind,
                expected: .structuredData,
                actual: .ocrText
            )
        ) {
            try await sequence.execute(image: testImage(), modelAdapters: registry)
        }
    }

    @Test func registeredAdapterRunsWithResolvedModelHandle() async throws {
        let registry = CoreMLStepModelAdapterRegistry()
        let probe = AdapterProbe()
        try registry.register(kind: otherKind, outputType: .ocrText) { model, input in
            try input.checkCancellation()
            await probe.record(model.identity)
            #expect(model.hasCoreMLModel == false)
            return .text("adapter-ok", confidence: 0.91)
        }

        let missingURL = URL(
            fileURLWithPath: "/tmp/sixlayer-missing-step-model-\(UUID().uuidString).mlmodel"
        )
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "read",
                    name: "Custom read",
                    supply: .url(missingURL),
                    kind: otherKind,
                    outputType: .ocrText,
                    outputRole: .decodeSlot(.segmentText)
                )
            ]
        )
        let handle = CoreMLStepLoadedModel.probe

        let result = try await sequence.execute(
            image: testImage(),
            modelAdapters: registry,
            resolveModel: { _ in handle }
        )
        #expect(result.extractedText == "adapter-ok")
        #expect(result.confidence == 0.91)
        #expect(await probe.count() == 1)
        #expect(await probe.saw(handle.identity))
    }

    @Test func cancelledTaskSurfacesThroughRegisteredAdapter() async throws {
        let registry = CoreMLStepModelAdapterRegistry()
        let gate = CancellationGate()
        try registry.register(kind: otherKind, outputType: .ocrText) { _, input in
            await gate.markEntered()
            await gate.waitForCancelSignal()
            try input.checkCancellation()
            return .text("should-not-run", confidence: 1)
        }
        let missingURL = URL(
            fileURLWithPath: "/tmp/sixlayer-missing-step-model-\(UUID().uuidString).mlmodel"
        )
        let sequence = CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: "read",
                    name: "Custom read",
                    supply: .url(missingURL),
                    kind: otherKind,
                    outputType: .ocrText,
                    outputRole: .decodeSlot(.segmentText)
                )
            ]
        )

        let task = Task {
            try await sequence.execute(
                image: testImage(),
                modelAdapters: registry,
                resolveModel: { _ in .probe }
            )
        }
        let entered = await gate.waitUntilEntered(timeoutNanoseconds: 2_000_000_000)
        #expect(entered, "Registered adapter must run so cancellation can be observed inside it")
        guard entered else {
            task.cancel()
            _ = try? await task.value
            return
        }
        task.cancel()
        await gate.allowAdapterToProceed()
        let result = try await task.value
        #expect(result.outcome == .cancelled)
    }
}

private actor AdapterProbe {
    private var identities: [ObjectIdentifier] = []

    func record(_ id: ObjectIdentifier) {
        identities.append(id)
    }

    func count() -> Int {
        identities.count
    }

    func saw(_ id: ObjectIdentifier) -> Bool {
        identities.contains(id)
    }
}

private actor CancellationGate {
    private var entered = false
    private var cancelSignaled = false

    func markEntered() {
        entered = true
    }

    func waitUntilEntered(timeoutNanoseconds: UInt64) async -> Bool {
        let deadline = ContinuousClock.now + .nanoseconds(Int64(timeoutNanoseconds))
        while !entered {
            if ContinuousClock.now >= deadline {
                return false
            }
            await Task.yield()
        }
        return true
    }

    func allowAdapterToProceed() {
        cancelSignaled = true
    }

    func waitForCancelSignal() async {
        while !cancelSignaled {
            await Task.yield()
        }
    }
}

private func testImage() throws -> CGImage {
    let size = CGSize(width: 8, height: 8)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
        data: nil,
        width: Int(size.width),
        height: Int(size.height),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ), let image = context.makeImage() else {
        throw NSError(domain: "CoreMLStepModelAdapterRegistry789Tests", code: 1)
    }
    return image
}
