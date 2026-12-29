//
//  NeuralEngineModelLoading807Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Neural Engine availability is a platform-fact decision, and Core ML loads
//  go through one helper whose compute units can be read back (#807).
//

import CoreML
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("Neural Engine model loading (#807)")
struct NeuralEngineModelLoading807Tests {

    @Test func availabilityFollowsInjectedPlatformFacts() {
        let rows: [(NeuralEnginePlatformFacts, Bool)] = [
            (.init(platform: .iOS, iOSDeviceHasNeuralEngine: true, macCPUArchitecture: .intel), true),
            (.init(platform: .iOS, iOSDeviceHasNeuralEngine: false, macCPUArchitecture: .appleSilicon), false),
            (.init(platform: .macOS, iOSDeviceHasNeuralEngine: false, macCPUArchitecture: .appleSilicon), true),
            (.init(platform: .macOS, iOSDeviceHasNeuralEngine: true, macCPUArchitecture: .intel), false),
            (.init(platform: .visionOS, iOSDeviceHasNeuralEngine: false, macCPUArchitecture: .intel), true),
            (.init(platform: .watchOS, iOSDeviceHasNeuralEngine: true, macCPUArchitecture: .appleSilicon), false),
            (.init(platform: .tvOS, iOSDeviceHasNeuralEngine: true, macCPUArchitecture: .appleSilicon), false),
        ]
        for (facts, expected) in rows {
            #expect(
                neuralEngineIsAvailable(facts) == expected,
                "\(facts.platform) availability should be \(expected)"
            )
        }
        #expect(neuralEngineIsAvailable(.forStrategy(on: .visionOS)) == true)
        #expect(neuralEngineIsAvailable(.forStrategy(on: .watchOS)) == false)
        #expect(neuralEngineIsAvailable(.forStrategy(on: .tvOS)) == false)
    }

    @Test func defaultProcessingModeFollowsAvailability() {
        #expect(
            SixLayerPlatform.iOS.defaultOCRProcessingMode(
                requiresNeuralEngine: true,
                neuralEngineAvailable: true
            ) == .neural
        )
        #expect(
            SixLayerPlatform.iOS.defaultOCRProcessingMode(
                requiresNeuralEngine: true,
                neuralEngineAvailable: false
            ) == .accurate
        )
        #expect(
            SixLayerPlatform.iOS.defaultOCRProcessingMode(
                requiresNeuralEngine: false,
                neuralEngineAvailable: true
            ) == .standard
        )
        #expect(
            SixLayerPlatform.macOS.defaultOCRProcessingMode(
                requiresNeuralEngine: true,
                neuralEngineAvailable: true
            ) == .neural
        )
        #expect(
            SixLayerPlatform.macOS.defaultOCRProcessingMode(
                requiresNeuralEngine: true,
                neuralEngineAvailable: false
            ) == .accurate
        )
        #expect(
            SixLayerPlatform.macOS.defaultOCRProcessingMode(
                requiresNeuralEngine: false,
                neuralEngineAvailable: true
            ) == .standard
        )
        #expect(
            SixLayerPlatform.visionOS.defaultOCRProcessingMode(
                requiresNeuralEngine: true,
                neuralEngineAvailable: true
            ) == .neural
        )
        #expect(
            SixLayerPlatform.visionOS.defaultOCRProcessingMode(
                requiresNeuralEngine: false,
                neuralEngineAvailable: true
            ) == .standard
        )
        #expect(
            SixLayerPlatform.watchOS.defaultOCRProcessingMode(
                requiresNeuralEngine: true,
                neuralEngineAvailable: true
            ) == .fast
        )
        #expect(
            SixLayerPlatform.tvOS.defaultOCRProcessingMode(
                requiresNeuralEngine: true,
                neuralEngineAvailable: true
            ) == .standard
        )
        #expect(
            SixLayerPlatform.visionOS.defaultOCRProcessingMode(requiresNeuralEngine: false) == .standard
        )
    }

    @Test func currentDeviceCapabilitiesUseTheAvailabilityDecision() {
        let available = neuralEngineIsAvailable(.current)
        let capabilities = getCurrentOCRDeviceCapabilities()
        #expect(capabilities.hasNeuralEngine == available)
        if available {
            #expect(capabilities.processingPower == .neural)
        } else {
            #expect(capabilities.processingPower != .neural)
        }
    }

    @Test func neuralModeDoesNotAdvertiseTheNeuralEngine() {
        #expect(OCRProcessingMode.neural.rawValue == "neural")
        #expect(OCRProcessingMode.neural.displayName == "System compute")
        #expect(OCRProcessingMode.neural.serviceVisionRecognition == .accurate)
    }

    @Test func loadReadsBackComputeUnits() throws {
        // watchOS cannot compile, so the load path needs the compiled fixture.
        let source = loadableIdentityModelURL()
        let allowed = try loadCoreMLModel(at: source)
        #expect(allowed.configuration.computeUnits == .all)

        let cpuOnly = try loadCoreMLModel(at: source, computeUnits: .cpuOnly)
        #expect(cpuOnly.configuration.computeUnits == .cpuOnly)

        let cpuAndGPU = try loadCoreMLModel(at: source, computeUnits: .cpuAndGPU)
        #expect(cpuAndGPU.configuration.computeUnits == .cpuAndGPU)

        #if !os(watchOS)
        let compiled = try MLModel.compileModel(at: identityModelURL())
        let fromCompiled = try loadCoreMLModel(at: compiled)
        #expect(fromCompiled.configuration.computeUnits == .all)
        #endif
    }

    @Test func missingOrNonFileURLThrowsTheLoadError() {
        let missing = URL(fileURLWithPath: "/tmp/sixlayer-807-missing-\(UUID().uuidString).mlpackage")
        #expect(throws: CoreMLModelLoadError.self) {
            try loadCoreMLModel(at: missing)
        }
        #expect(throws: CoreMLModelLoadError.self) {
            try loadCoreMLModel(at: URL(string: "https://example.com/Identity.mlpackage")!)
        }
    }
}

/// 66-byte linear identity model (legacy neural-network `.mlmodel`).
/// Used only to read `MLModel.configuration` back. Not an ML Program.
private func identityModelURL() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/CoreML/Identity.mlmodel")
}

/// URL `loadCoreMLModel` can accept on this platform.
private func loadableIdentityModelURL() -> URL {
    #if os(watchOS)
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/CoreML/Identity.mlmodelc")
    #else
    identityModelURL()
    #endif
}
