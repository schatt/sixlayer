//
//  VisionAvailabilityInfo814Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Vision availability info and tvOS testing defaults follow the platforms
//  that ship Vision (#814).
//

import Foundation
import Testing
@testable import SixLayerFramework

@Suite("Vision availability tables (#814)")
struct VisionAvailabilityInfo814Tests {

    @Test func availabilityInfoFollowsPlatformPolicy() {
        // Deployment targets are above these minimums. watchOS does not ship Vision.
        let rows: [(SixLayerPlatform, String, String, Bool)] = [
            (.iOS, "iOS", "11.0", true),
            (.macOS, "macOS", "10.15", true),
            (.tvOS, "tvOS", "11.0", true),
            (.visionOS, "visionOS", "1.0", true),
            (.watchOS, "watchOS", "N/A", false),
        ]
        for (platform, name, minVersion, available) in rows {
            let info = visionAvailabilityInfo(on: platform)
            #expect(info.platform == name, "\(platform) platform name")
            #expect(info.minVersion == minVersion, "\(platform) minimum version")
            #expect(info.isAvailable == available, "\(platform) availability")
            #expect(info.isCompatible == available, "\(platform) compatibility")
        }
    }

    @Test func hostAvailabilityInfoUsesThePlatformPolicy() {
        let info = getVisionAvailabilityInfo()
        let expected = visionAvailabilityInfo(on: .current)
        #expect(info.platform == expected.platform)
        #expect(info.minVersion == expected.minVersion)
        #expect(info.isAvailable == expected.isAvailable)
        #expect(info.isCompatible == expected.isCompatible)
    }

    @Test func tvOSTestingDefaultsReportVisionAndOCR() {
        let defaults = TestingCapabilityDetection.getTestingDefaults(for: .tvOS)
        #expect(defaults.supportsVision, "tvOS ships Vision")
        #expect(defaults.supportsOCR, "tvOS OCR follows Vision")
    }

    @Test func watchOSTestingDefaultsStillOmitVision() {
        let defaults = TestingCapabilityDetection.getTestingDefaults(for: .watchOS)
        #expect(!defaults.supportsVision)
        #expect(!defaults.supportsOCR)
    }
}
