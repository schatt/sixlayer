//
//  OCRBarcodeVisionCapabilities816Tests.swift
//  SixLayerFrameworkUnitTests
//
//  OCR and barcode service capabilities report Vision on every platform
//  that ships it (#816).
//

import Foundation
import Testing
@testable import SixLayerFramework

@Suite("OCR and barcode Vision capabilities (#816)")
struct OCRBarcodeVisionCapabilities816Tests {

    private let platforms: [SixLayerPlatform] = [.iOS, .macOS, .tvOS, .visionOS, .watchOS]

    @Test func ocrCapabilitiesReportVisionOnPlatformsThatShipIt() {
        // Vision ships on iOS, macOS, tvOS, and visionOS (#237). watchOS does not (#233).
        for platform in platforms {
            let capabilities = ocrServiceCapabilities(on: platform)
            let expected = ocrDeviceHasVisionFramework(on: platform)
            #expect(
                capabilities.supportsVision == expected,
                "\(platform) OCR supportsVision should be \(expected)"
            )
            if expected {
                #expect(!capabilities.supportedLanguages.isEmpty, "\(platform) OCR languages")
                #expect(!capabilities.supportedTextTypes.isEmpty, "\(platform) OCR text types")
                #expect(
                    capabilities.maxImageSize.width > 0 && capabilities.maxImageSize.height > 0,
                    "\(platform) OCR image size"
                )
            } else {
                #expect(capabilities.supportedLanguages.isEmpty, "\(platform) OCR languages stay empty")
                #expect(capabilities.supportedTextTypes.isEmpty, "\(platform) OCR text types stay empty")
                #expect(capabilities.maxImageSize == .zero, "\(platform) OCR image size stays zero")
            }
        }
    }

    @Test func barcodeCapabilitiesReportVisionOnPlatformsThatShipIt() {
        for platform in platforms {
            let capabilities = barcodeServiceCapabilities(on: platform)
            let expected = ocrDeviceHasVisionFramework(on: platform)
            #expect(
                capabilities.supportsVision == expected,
                "\(platform) barcode supportsVision should be \(expected)"
            )
            if expected {
                #expect(!capabilities.supportedBarcodeTypes.isEmpty, "\(platform) barcode types")
                #expect(
                    capabilities.maxImageSize.width > 0 && capabilities.maxImageSize.height > 0,
                    "\(platform) barcode image size"
                )
            } else {
                #expect(capabilities.supportedBarcodeTypes.isEmpty, "\(platform) barcode types stay empty")
                #expect(capabilities.maxImageSize == .zero, "\(platform) barcode image size stays zero")
            }
        }
    }

    @Test func barcodeAvailabilityFollowsVisionOnEachPlatform() {
        // Capabilities and isAvailable must agree. tvOS currently reports unavailable.
        for platform in platforms {
            let expected = ocrDeviceHasVisionFramework(on: platform)
            #expect(
                barcodeServiceHasVision(on: platform) == expected,
                "\(platform) barcode availability should be \(expected)"
            )
        }
    }

    @Test func hostOCRCapabilitiesUseThePlatformTable() {
        let capabilities = OCRService().capabilities
        let expected = ocrServiceCapabilities(on: .current)
        #expect(capabilities.supportsVision == expected.supportsVision)
        #expect(capabilities.supportedLanguages == expected.supportedLanguages)
        #expect(capabilities.supportedTextTypes == expected.supportedTextTypes)
        #expect(capabilities.maxImageSize == expected.maxImageSize)
        #expect(capabilities.processingTimeEstimate == expected.processingTimeEstimate)
    }

    @Test func hostBarcodeCapabilitiesUseThePlatformTable() {
        let capabilities = BarcodeService().capabilities
        let expected = barcodeServiceCapabilities(on: .current)
        #expect(capabilities.supportsVision == expected.supportsVision)
        #expect(capabilities.supportedBarcodeTypes == expected.supportedBarcodeTypes)
        #expect(capabilities.maxImageSize == expected.maxImageSize)
        #expect(capabilities.processingTimeEstimate == expected.processingTimeEstimate)
    }

    @Test func hostBarcodeAvailabilityUsesThePlatformPolicy() {
        #expect(BarcodeService().isAvailable == barcodeServiceHasVision(on: .current))
    }
}
