//
//  OCRVisionAttemptLedger769Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Vision / non-ssocr producers fill OCRResult.attempts (#769).
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("OCR Vision attempt ledger (#769)")
struct OCRVisionAttemptLedger769Tests {

    // MARK: - Pure ledger helpers

    @Test func attemptID_prefixesVisionAndUsesProcessingMode() {
        #expect(OCRVisionAttemptLedger.attemptID(for: .fast) == "vision:fast")
        #expect(OCRVisionAttemptLedger.attemptID(for: .accurate) == "vision:accurate")
        #expect(OCRVisionAttemptLedger.attemptID(for: .neural) == "vision:neural")
        #expect(OCRVisionAttemptLedger.attemptID(for: .standard) == "vision:standard")
    }

    @Test func record_successfulRead_exposesChosenSuccessRow() {
        let result = OCRResult(
            extractedText: "32.88",
            confidence: 0.91,
            boundingBoxes: [CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.1)],
            outcome: .success
        )

        let row = OCRVisionAttemptLedger.record(
            mode: .accurate,
            result: result,
            duration: 0.04,
            attemptDetail: .summary
        )

        #expect(row.id == "vision:accurate")
        #expect(row.text == "32.88")
        #expect(row.confidence == 0.91)
        #expect(row.duration == 0.04)
        #expect(row.outcome == .success)
        #expect(row.chosen == true)
        #expect(row.boundingBoxes.isEmpty) // summary omits heavy fields
    }

    @Test func record_emptyRead_exposesExplicitNoTextOutcome() {
        let result = OCRResult(extractedText: "", confidence: 0, outcome: .noText)

        let row = OCRVisionAttemptLedger.record(
            mode: .fast,
            result: result,
            duration: 0.01,
            attemptDetail: .summary
        )

        #expect(row.id == "vision:fast")
        #expect(row.text == nil)
        #expect(row.outcome == .noText)
        #expect(row.chosen == true)
    }

    @Test func record_detailed_copiesBoundingBoxes() {
        let box = CGRect(x: 0.2, y: 0.3, width: 0.4, height: 0.05)
        let result = OCRResult(
            extractedText: "Gallons",
            confidence: 0.8,
            boundingBoxes: [box]
        )

        let row = OCRVisionAttemptLedger.record(
            mode: .neural,
            result: result,
            attemptDetail: .detailed
        )

        #expect(row.id == "vision:neural")
        #expect(row.boundingBoxes == [box])
    }

    @Test func attachingVisionAttempt_replacesEmptyAttempts() {
        let base = OCRResult(extractedText: "hi", confidence: 0.7)
        #expect(base.attempts.isEmpty)

        let attached = base.attachingVisionAttempt(
            mode: .standard,
            duration: 0.02,
            attemptDetail: .summary
        )

        #expect(attached.attempts.map(\.id) == ["vision:standard"])
        #expect(attached.attempts[0].outcome == .success)
        #expect(attached.extractedText == "hi")
    }

    // MARK: - Producer path (real Vision when available)

    @Test func processImage_visionPath_blankSolid_exposesNoTextAttemptRow() async throws {
        #if canImport(Vision) && !os(watchOS)
        guard isVisionOCRAvailable() else {
            return
        }
        let image = solidPlatformImage(width: 240, height: 120)
        let context = OCRContext(processingMode: .accurate)
        let strategy = OCRStrategy(
            supportedTextTypes: [.general],
            supportedLanguages: [.english],
            processingMode: .accurate
        )

        let result = try await OCRService().processImage(
            image,
            context: context,
            strategy: strategy
        )

        #expect(result.outcome == .noText)
        #expect(result.attempts.count == 1)
        #expect(result.attempts[0].id == "vision:accurate")
        #expect(result.attempts[0].outcome == .noText)
        #expect(result.attempts[0].chosen == true)
        #expect(result.attempts[0].text == nil)
        #else
        // Vision unavailable on this platform — helper contract tests still cover the ledger.
        #endif
    }

    @Test func processStructuredExtraction_preservesVisionAttemptRow() async throws {
        #if canImport(Vision) && !os(watchOS)
        guard isVisionOCRAvailable() else {
            return
        }
        let image = solidPlatformImage(width: 240, height: 120)
        let context = OCRContext(
            textTypes: [.general],
            language: .english,
            processingMode: .fast
        )

        let result = try await OCRService().processStructuredExtraction(
            image,
            context: context
        )

        #expect(result.attempts.map(\.id) == ["vision:fast"])
        #expect(result.attempts[0].outcome == .noText)
        #else
        #endif
    }
}

// MARK: - Fixtures

private func solidPlatformImage(width: Int, height: Int) -> PlatformImage {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bytesPerRow = width * 4
    guard let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        preconditionFailure("failed to create solid image context")
    }
    ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    guard let cgImage = ctx.makeImage() else {
        preconditionFailure("failed to create solid CGImage")
    }
    return PlatformImage(cgImage: cgImage)
}
