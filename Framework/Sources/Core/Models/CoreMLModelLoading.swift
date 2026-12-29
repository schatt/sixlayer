//
//  CoreMLModelLoading.swift
//  SixLayerFramework
//
//  One Core ML load path that allows the Neural Engine, and the platform-fact
//  check that decides whether this process has one (#807).
//

import Foundation

#if canImport(CoreML)
import CoreML
#endif

#if os(macOS)
import Darwin
#endif

/// CPU class used when deciding whether a Mac has a Neural Engine.
/// Apple silicon Macs have one. Intel Macs do not.
public enum CoreMLCPUArchitecture: Sendable, Equatable {
    case appleSilicon
    case intel
}

/// Facts the Neural Engine decision reads. Tests inject these.
/// The live process uses ``current``.
public struct NeuralEnginePlatformFacts: Sendable, Equatable {
    public var platform: SixLayerPlatform
    /// iOS / iPadOS only. True when this SoC includes an Apple Neural Engine.
    public var iOSDeviceHasNeuralEngine: Bool
    /// macOS only. Ignored on every other platform.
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

    /// Facts for the process that is running.
    ///
    /// iOS uses the Core ML compute-device list, and the simulator does not
    /// count (it has no Neural Engine). macOS distinguishes Apple silicon
    /// from Intel. visionOS, watchOS, and tvOS do not consult these flags.
    public static var current: NeuralEnginePlatformFacts {
        NeuralEnginePlatformFacts(
            platform: .current,
            iOSDeviceHasNeuralEngine: liveIOSDeviceHasNeuralEngine(),
            macCPUArchitecture: liveMacCPUArchitecture()
        )
    }

    /// Facts for choosing an OCR strategy for `platform`.
    ///
    /// The current platform uses ``current``. Another platform uses the class
    /// we can actually know: supported iOS devices have an ANE, and a Mac we
    /// are not running on is not claimed to be Apple silicon.
    public static func forStrategy(on platform: SixLayerPlatform) -> NeuralEnginePlatformFacts {
        if platform == .current {
            return .current
        }
        switch platform {
        case .iOS:
            return NeuralEnginePlatformFacts(
                platform: .iOS,
                iOSDeviceHasNeuralEngine: true,
                macCPUArchitecture: .intel
            )
        case .macOS, .visionOS, .watchOS, .tvOS:
            return NeuralEnginePlatformFacts(platform: platform)
        }
    }
}

/// Whether `facts` describe hardware that has an Apple Neural Engine.
///
/// watchOS and tvOS stay off. visionOS stays on. iOS follows the device flag.
/// macOS is on only for Apple silicon.
public func neuralEngineIsAvailable(_ facts: NeuralEnginePlatformFacts) -> Bool {
    switch facts.platform {
    case .iOS:
        return facts.iOSDeviceHasNeuralEngine
    case .macOS:
        return facts.macCPUArchitecture == .appleSilicon
    case .visionOS:
        return true
    case .watchOS, .tvOS:
        return false
    }
}

public extension SixLayerPlatform {
    /// OCR mode for this platform given whether a Neural Engine is available.
    ///
    /// `.neural` is selected only when the caller asked for it and `neuralEngineAvailable`
    /// is true. Vision has no compute-unit switch; the mode does not configure the
    /// Neural Engine. See ``OCRProcessingMode/neural``.
    func defaultOCRProcessingMode(
        requiresNeuralEngine: Bool,
        neuralEngineAvailable: Bool
    ) -> OCRProcessingMode {
        switch self {
        case .watchOS:
            return .fast
        case .tvOS:
            return .standard
        case .iOS, .macOS, .visionOS:
            if requiresNeuralEngine && neuralEngineAvailable {
                return .neural
            }
            if requiresNeuralEngine {
                return .accurate
            }
            return .standard
        }
    }
}

#if canImport(CoreML)

/// How `loadCoreMLModel` schedules the model. The default allows the Neural Engine.
/// Opt out with the same function; there is no second loader.
public enum CoreMLComputePreference: Sendable, Equatable {
    /// CPU, GPU, and Neural Engine. Core ML still falls back per op.
    case allowNeuralEngine
    case cpuOnly
    case cpuAndGPU
}

/// Whether `platform` can compile a Core ML model on device.
///
/// `MLModel.compileModel(at:)` is available on iOS, macOS, tvOS, and
/// visionOS. watchOS does not have that API, so a load there requires an
/// already-compiled `.mlmodelc`.
public func coreMLCompilationIsAvailable(on platform: SixLayerPlatform) -> Bool {
    switch platform {
    case .iOS, .macOS, .tvOS, .visionOS:
        return true
    case .watchOS:
        return false
    }
}

public enum CoreMLModelLoadError: Error {
    case notAFileURL(URL)
    case compilationUnavailable(URL)
    case compileFailed(url: URL, underlying: any Error)
    case loadFailed(url: URL, underlying: any Error)
}

/// Load a Core ML model, compiling it first when `url` is not already `.mlmodelc`.
///
/// Platforms that have `MLModel.compileModel(at:)` compile a `.mlmodel` or
/// `.mlpackage` before loading. watchOS cannot compile, so `url` must already
/// be `.mlmodelc`; an uncompiled model throws ``CoreMLModelLoadError/compilationUnavailable(_:)``.
///
/// Runtime compute units default to ``MLComputeUnits/all`` (CPU, GPU, and Neural Engine).
/// Pass `computeUnits` to opt out. This is the only load path; do not call
/// `MLModel(contentsOf:)` with a different configuration.
///
/// Creation-time eligibility is separate from that flag. Models we compile or accept
/// should be an ML Program (`.mlpackage`). A legacy neural-network `.mlmodel` cannot
/// schedule on the Neural Engine; Core ML falls back per op even when compute units
/// are `.all`. A compiled `.mlmodelc` is loaded as given.
public func loadCoreMLModel(
    at url: URL,
    computeUnits: CoreMLComputePreference = .allowNeuralEngine
) throws -> MLModel {
    guard url.isFileURL else {
        throw CoreMLModelLoadError.notAFileURL(url)
    }
    let configuration = coreMLModelConfiguration(computeUnits: computeUnits)
    let compiledURL = try compiledCoreMLModelURL(at: url)
    do {
        return try MLModel(contentsOf: compiledURL, configuration: configuration)
    } catch {
        throw CoreMLModelLoadError.loadFailed(url: compiledURL, underlying: error)
    }
}

private func coreMLModelConfiguration(
    computeUnits: CoreMLComputePreference
) -> MLModelConfiguration {
    let configuration = MLModelConfiguration()
    configuration.computeUnits = mlComputeUnits(for: computeUnits)
    return configuration
}

private func mlComputeUnits(for preference: CoreMLComputePreference) -> MLComputeUnits {
    switch preference {
    case .allowNeuralEngine:
        return .all
    case .cpuOnly:
        return .cpuOnly
    case .cpuAndGPU:
        return .cpuAndGPU
    }
}

private func compiledCoreMLModelURL(at url: URL) throws -> URL {
    if url.pathExtension.lowercased() == "mlmodelc" {
        return url
    }
    // compileModel(at:) is unavailable on watchOS; the call must not appear
    // in that compilation. Runtime policy is coreMLCompilationIsAvailable(on:).
    #if os(watchOS)
    throw CoreMLModelLoadError.compilationUnavailable(url)
    #else
    do {
        return try MLModel.compileModel(at: url)
    } catch {
        throw CoreMLModelLoadError.compileFailed(url: url, underlying: error)
    }
    #endif
}

#endif

private func liveIOSDeviceHasNeuralEngine() -> Bool {
    #if os(iOS) && !targetEnvironment(simulator) && canImport(CoreML)
    return MLComputeDevice.allComputeDevices.contains { device in
        if case .neuralEngine = device {
            return true
        }
        return false
    }
    #else
    return false
    #endif
}

private func liveMacCPUArchitecture() -> CoreMLCPUArchitecture {
    #if os(macOS)
    var value: Int32 = 0
    var size = MemoryLayout<Int32>.size
    let result = sysctlbyname("hw.optional.arm64", &value, &size, nil, 0)
    if result == 0 {
        return value == 1 ? .appleSilicon : .intel
    }
    #if arch(arm64)
    return .appleSilicon
    #else
    return .intel
    #endif
    #else
    return .intel
    #endif
}
