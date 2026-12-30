//
//  PlatformTestVisionOCRAvailability815Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Platform test helpers report Vision and OCR on the platforms that ship
//  them (#815).
//

import Foundation
import Testing
@testable import SixLayerFramework

@Suite("Platform test Vision and OCR availability (#815)")
struct PlatformTestVisionOCRAvailability815Tests {

    /// Vision and OCR ship on every platform except watchOS (#237 / #233).
    private static let platformAvailability: [(SixLayerPlatform, Bool)] = [
        (.iOS, true),
        (.macOS, true),
        (.tvOS, true),
        (.visionOS, true),
        (.watchOS, false),
    ]

    @Test func visionHelperFollowsPlatformPolicy() {
        for (platform, available) in Self.platformAvailability {
            let reported = PlatformTestUtilities.getVisionAvailability(for: platform)
            #expect(reported == available, "\(platform) Vision availability")
            #expect(
                reported == ocrDeviceHasVisionFramework(on: platform),
                "\(platform) Vision helper matches the framework policy"
            )
        }
    }

    @Test func ocrHelperFollowsPlatformPolicy() {
        for (platform, available) in Self.platformAvailability {
            let reported = PlatformTestUtilities.getOCRAvailability(for: platform)
            #expect(reported == available, "\(platform) OCR availability")
            #expect(
                reported == PlatformTestUtilities.getVisionAvailability(for: platform),
                "\(platform) OCR helper follows Vision"
            )
        }
    }

    @Test func hostHelpersMatchTheCurrentPlatform() {
        let platform = SixLayerPlatform.current
        #expect(
            PlatformTestUtilities.getVisionAvailability(for: platform)
                == ocrDeviceHasVisionFramework(on: platform)
        )
        #expect(
            PlatformTestUtilities.getOCRAvailability(for: platform)
                == PlatformTestUtilities.getVisionAvailability(for: platform)
        )
    }
}
