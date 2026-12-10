//
//  PanelLocatorDeprecation791Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Removal contract for OCRContext.panelLocator (#799) after the #791 shim.
//  The .step panel path stays; the .ssocr compat field does not.
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("Panel locator removal (#799)")
struct PanelLocatorDeprecation791Tests {

    @Test func panelRegionStepSequenceWritesPanelSlotWithHonestProvenance() async throws {
        let locator = DisplayOCRPanelLocator { _ in
            CGRect(x: 20, y: 10, width: 100, height: 40)
        }
        let sequence = locator.panelRegionStepSequence(id: "panel", name: "Locate digit panel")
        let context = OCRContext(processingMode: .step, stepSequence: sequence)
        let strategy = OCRStrategy(
            supportedTextTypes: [.general],
            supportedLanguages: [.english],
            processingMode: .step
        )

        let result = try await OCRService().processImage(
            PlatformImage(cgImage: testImage(width: 200, height: 100)),
            context: context,
            strategy: strategy
        )

        #expect(
            result.chosenPanelRect
                == DisplayOCRNormalizedBox(x: 0.1, y: 0.1, width: 0.5, height: 0.4)
        )
        #expect(result.stepArtifacts[.panelRegion]?.type == .panelRect)
        #expect(result.stepSlotProvenance[.panelRegion] == "step:panel")
        #expect(result.attempts.map(\.id) == ["step:panel"])
        #expect(result.attempts.first?.chosen == true)
    }

    @Test func ocrContextStoresNoPanelLocatorCompat() {
        let context = OCRContext(processingMode: .ssocr)
        let labels = Mirror(reflecting: context).children.compactMap(\.label)
        #expect(labels.contains("ssocrPanelLocator") == false)
        #expect(labels.contains("panelLocator") == false)
    }

    private func testImage(width: Int, height: Int) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        )
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        )!
        context.setFillColor(red: 0.2, green: 0.2, blue: 0.2, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }
}
