//
//  OCRDeviceVisionCapability811Tests.swift
//  SixLayerFrameworkUnitTests
//
//  OCR device capabilities report Vision on every platform that ships it (#811).
//

import Foundation
import Testing
@testable import SixLayerFramework

@Suite("OCR device Vision capability (#811)")
struct OCRDeviceVisionCapability811Tests {

    @Test func visionFrameworkFlagFollowsPlatformPolicy() {
        // Vision ships on iOS, macOS, tvOS, and visionOS (#237). watchOS does not (#233).
        let rows: [(SixLayerPlatform, Bool)] = [
            (.iOS, true),
            (.macOS, true),
            (.visionOS, true),
            (.tvOS, true),
            (.watchOS, false),
        ]
        for (platform, expected) in rows {
            #expect(
                ocrDeviceHasVisionFramework(on: platform) == expected,
                "\(platform) hasVisionFramework should be \(expected)"
            )
        }
    }

    @Test func currentDeviceCapabilitiesUseTheVisionPolicy() {
        let capabilities = getCurrentOCRDeviceCapabilities()
        #expect(
            capabilities.hasVisionFramework == ocrDeviceHasVisionFramework(on: .current)
        )
    }
}
