//
//  CoreMLWatchOSCompile806Tests.swift
//  SixLayerFrameworkUnitTests
//
//  watchOS cannot compile Core ML models. Platforms that have
//  MLModel.compileModel(at:) still compile before loading (#806).
//

import CoreML
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("watchOS Core ML compile path (#806)")
struct CoreMLWatchOSCompile806Tests {

    @Test func compilationAvailabilityFollowsPlatformPolicy() {
        // MLModel.compileModel(at:) is documented for iOS, macOS, tvOS, and
        // visionOS. watchOS does not have that API.
        let rows: [(SixLayerPlatform, Bool)] = [
            (.iOS, true),
            (.macOS, true),
            (.tvOS, true),
            (.visionOS, true),
            (.watchOS, false),
        ]
        for (platform, expected) in rows {
            #expect(
                coreMLCompilationIsAvailable(on: platform) == expected,
                "\(platform) compilation availability should be \(expected)"
            )
        }
    }

    @Test func currentProcessUsesTheCompilationPolicy() {
        #if os(watchOS)
        #expect(!coreMLCompilationIsAvailable(on: .current))
        #else
        #expect(coreMLCompilationIsAvailable(on: .current))
        #endif
    }

    @Test func uncompiledModelFollowsCompilationAvailability() throws {
        let source = identityModelURL()
        if coreMLCompilationIsAvailable(on: .current) {
            let model = try loadCoreMLModel(at: source)
            #expect(model.configuration.computeUnits == .all)
        } else {
            do {
                _ = try loadCoreMLModel(at: source)
                Issue.record("an uncompiled model must be refused when compilation is unavailable")
            } catch let error as CoreMLModelLoadError {
                guard case .compilationUnavailable(let url) = error else {
                    Issue.record("expected compilationUnavailable, got \(error)")
                    return
                }
                #expect(url == source)
            }
        }
    }

    @Test func compiledModelLoadsOnCurrentPlatform() throws {
        let compiled = try compiledIdentityModelURL()
        #expect(compiled.pathExtension.lowercased() == "mlmodelc")
        let model = try loadCoreMLModel(at: compiled)
        #expect(model.configuration.computeUnits == .all)
    }
}

/// 66-byte linear identity model (legacy neural-network `.mlmodel`).
private func identityModelURL() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/CoreML/Identity.mlmodel")
}

/// Compiled identity model. Platforms that can compile do so at runtime.
/// watchOS loads the checked-in `.mlmodelc` fixture.
private func compiledIdentityModelURL() throws -> URL {
    #if os(watchOS)
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/CoreML/Identity.mlmodelc")
    #else
    try MLModel.compileModel(at: identityModelURL())
    #endif
}
