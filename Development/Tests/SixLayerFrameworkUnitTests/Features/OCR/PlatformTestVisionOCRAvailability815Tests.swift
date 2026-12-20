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

    @Test func visionHelperFollowsPlatformPolicy() {
        let rows: [(SixLayerPlatform, Bool)] = [
            (.iOS, true),
            (.macOS, true),
            (.tvOS, true),
            (.visionOS, true),
            (.watchOS, false),
        ]
        for (platform, available) in rows {
            let reported = PlatformTestUtilities.getVisionAvailability(for: platform)
            #expect(reported == available, "\(platform) Vision availability")
            #expect(
                reported == ocrDeviceHasVisionFramework(on: platform),
                "\(platform) Vision helper matches the framework policy"
            )
        }
    }

    @Test func ocrHelperFollowsPlatformPolicy() {
        let rows: [(SixLayerPlatform, Bool)] = [
            (.iOS, true),
            (.macOS, true),
            (.tvOS, true),
            (.visionOS, true),
            (.watchOS, false),
        ]
        for (platform, available) in rows {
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
