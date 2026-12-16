//
//  CoreMLModelLoading.swift
//  SixLayerFramework
//
//  Deliberate red for #807. Availability is hard-false, the OCR mode switch
//  ignores the injected flag, and loads pin CPU-only. Replaced after the
//  runtime failure.
//

import Foundation

#if canImport(CoreML)
import CoreML
#endif

public enum CoreMLCPUArchitecture: Sendable, Equatable {
    case appleSilicon
    case intel
}

public struct NeuralEnginePlatformFacts: Sendable, Equatable {
    public var platform: SixLayerPlatform
    public var iOSDeviceHasNeuralEngine: Bool
    public var macCPUArchitecture: CoreMLCPUArchitecture

    public init(
        platform: SixLayerPlatform,
        iOSDeviceHasNeuralEngine: Bool = false,
        macCPUArchitecture: CoreMLCPUArchitecture = .intel
    ) {
        self.platform = platform
        self.iOSDeviceHasNeuralEngine = iOSDeviceHasNeuralEngine
        self.macCPUArchitecture = macCPUArchitecture
    }

    public static var current: NeuralEnginePlatformFacts {
        NeuralEnginePlatformFacts(platform: .current)
    }

    public static func forStrategy(on platform: SixLayerPlatform) -> NeuralEnginePlatformFacts {
        NeuralEnginePlatformFacts(platform: platform)
    }
}

public func neuralEngineIsAvailable(_ facts: NeuralEnginePlatformFacts) -> Bool {
    _ = facts
    return false
}

public extension SixLayerPlatform {
    func defaultOCRProcessingMode(
        requiresNeuralEngine: Bool,
        neuralEngineAvailable: Bool
    ) -> OCRProcessingMode {
        _ = neuralEngineAvailable
        switch self {
        case .iOS:
            return requiresNeuralEngine ? .neural : .standard
        case .macOS:
            return requiresNeuralEngine ? .accurate : .standard
        case .watchOS:
            return .fast
        case .tvOS:
            return .standard
        case .visionOS:
            return .neural
        }
    }
}

#if canImport(CoreML)
public enum CoreMLComputePreference: Sendable, Equatable {
    case allowNeuralEngine
    case cpuOnly
    case cpuAndGPU
}

public enum CoreMLModelLoadError: Error {
    case notAFileURL(URL)
    case compileFailed(url: URL, underlying: any Error)
    case loadFailed(url: URL, underlying: any Error)
}

public func loadCoreMLModel(
    at url: URL,
    computeUnits: CoreMLComputePreference = .allowNeuralEngine
) throws -> MLModel {
    _ = computeUnits
    let configuration = MLModelConfiguration()
    configuration.computeUnits = .cpuOnly
    let compiledURL: URL
    if url.pathExtension.lowercased() == "mlmodelc" {
        compiledURL = url
    } else {
        compiledURL = try MLModel.compileModel(at: url)
    }
    return try MLModel(contentsOf: compiledURL, configuration: configuration)
}
#endif
