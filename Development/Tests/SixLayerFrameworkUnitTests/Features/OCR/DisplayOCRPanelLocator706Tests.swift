//
//  DisplayOCRPanelLocator706Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Runtime panel-model load hook kept in SixLayer after lab extract (#706).
//  Geometry coverage migrated from DisplayOCRTraining609Tests.
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

/// Captures a Vision box from the `@Sendable` `#755` TaskLocal seam under parallel tests.
private final class RawVisionBoxCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: CGRect?

    var value: CGRect? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func record(_ box: CGRect) {
        lock.lock()
        stored = box
        lock.unlock()
    }
}

@Suite("Display OCR panel locator load (#706)")
struct DisplayOCRPanelLocator706Tests {

    /// Callers store the panel localizer under this name. It must be an ML
    /// Program package so Core ML can schedule it on the Neural Engine (#812).
    @Test func suggestedPanelModelFileNameIsAnMLPackage() {
        #expect(DisplayOCRPanelLocator.modelFileName == "PanelLocalizer.mlpackage")
    }

    @Test func coreMLReturnsNilWhenModelFileIsMissing() {
        let missing = URL(fileURLWithPath: "/tmp/display-ocr-lab-missing-\(UUID().uuidString).mlmodel")
        #expect(DisplayOCRPanelLocator.coreML(modelAt: missing) == nil)
    }

    @Test func topLeftPixelRectMapsVisionBottomLeftBox() {
        let mapped = DisplayOCRPanelLocator.topLeftPixelRect(
            visionBox: CGRect(x: 0.1, y: 0.6, width: 0.3, height: 0.2),
            imageWidth: 1000,
            imageHeight: 500
        )
        let rect = mapped ?? .zero
        #expect(abs(rect.minX - 100) < 0.001)
        #expect(abs(rect.minY - 100) < 0.001)
        #expect(abs(rect.width - 300) < 0.001)
        #expect(abs(rect.height - 100) < 0.001)
    }

    @Test func chosenVisionBoxPicksHighestConfidentPanelLabel() {
        let panel = CGRect(x: 0.2, y: 0.3, width: 0.4, height: 0.1)
        let chosen = DisplayOCRPanelLocator.chosenVisionBox(from: [
            DisplayOCRPanelCandidate(label: "other", confidence: 0.99, box: CGRect(x: 0, y: 0, width: 1, height: 1)),
            DisplayOCRPanelCandidate(label: DisplayOCRPanelLocator.panelLabel, confidence: 0.8, box: panel),
            DisplayOCRPanelCandidate(label: DisplayOCRPanelLocator.panelLabel, confidence: 0.4, box: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)),
            DisplayOCRPanelCandidate(label: DisplayOCRPanelLocator.panelLabel, confidence: 0.29, box: CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.2))
        ])
        #expect(chosen == panel)
        let weak = DisplayOCRPanelLocator.chosenVisionBox(from: [
            DisplayOCRPanelCandidate(label: DisplayOCRPanelLocator.panelLabel, confidence: 0.29, box: panel)
        ])
        #expect(weak == nil)
    }

    @Test func normalizedBoxUnitClampAndIoU() {
        let clipped = DisplayOCRNormalizedBox(x: -0.2, y: 0.2, width: 0.5, height: 2).unitClamped
        #expect(clipped?.x == 0)
        #expect(clipped?.y == 0.2)
        #expect(abs((clipped?.width ?? -1) - 0.3) < 0.000_001)
        #expect(abs((clipped?.height ?? -1) - 0.8) < 0.000_001)
        #expect(DisplayOCRNormalizedBox(x: 0, y: 0, width: 0, height: 1).unitClamped == nil)

        let a = DisplayOCRNormalizedBox(x: 0, y: 0, width: 0.5, height: 0.5)
        let b = DisplayOCRNormalizedBox(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        // Intersection 0.25×0.25; union 0.25+0.25-0.0625 = 0.4375 → IoU = 1/7
        #expect(abs(a.iou(b) - (0.0625 / 0.4375)) < 0.000_001)
    }

    // #724: a located region is only usable when it is mostly inside the frame.
    @Test func usableRegionKeepsInsideRegionsAndClampsEdgeOverhang() {
        let inside = DisplayOCRPanelLocator.usableRegion(
            CGRect(x: 10, y: 20, width: 100, height: 50), imageWidth: 200, imageHeight: 200
        )
        #expect(inside == CGRect(x: 10, y: 20, width: 100, height: 50))

        let overhang = DisplayOCRPanelLocator.usableRegion(
            CGRect(x: -5, y: 0, width: 105, height: 50), imageWidth: 200, imageHeight: 200
        )
        #expect(overhang == CGRect(x: 0, y: 0, width: 100, height: 50))
    }

    @Test func usableRegionRejectsMostlyOffFrameAndMissingRegions() {
        // The #724 repro: half of this region lies off the 1200×1600 frame.
        let mostlyOff = DisplayOCRPanelLocator.usableRegion(
            CGRect(x: -165, y: -70, width: 458, height: 320), imageWidth: 1200, imageHeight: 1600
        )
        #expect(mostlyOff == nil)

        // Boundary: 91% inside is still a panel. Only mostly-off regions are dropped.
        let mostlyInside = DisplayOCRPanelLocator.usableRegion(
            CGRect(x: -10, y: 0, width: 110, height: 100), imageWidth: 200, imageHeight: 200
        )
        #expect(mostlyInside == CGRect(x: 0, y: 0, width: 100, height: 100))

        let beyondFrame = DisplayOCRPanelLocator.usableRegion(
            CGRect(x: 300, y: 300, width: 10, height: 10), imageWidth: 200, imageHeight: 200
        )
        #expect(beyondFrame == nil)

        let empty = DisplayOCRPanelLocator.usableRegion(
            CGRect(x: 10, y: 10, width: 0, height: 50), imageWidth: 200, imageHeight: 200
        )
        #expect(empty == nil)
    }

    // MARK: - Vision unit-square clamp (#755)

    /// Lab repro: right/bottom edges past 1.0. Raw Vision domain is already
    /// out of [0,1]; the locator must clamp so tiny overhang is not "outside".
    @Test func usableVisionBoxClampsTinyOverhangPastUnitSquare() {
        let raw = CGRect(x: 0.9656, y: 0.9464, width: 0.0395, height: 0.0789)
        #expect(raw.maxX > 1 || raw.maxY > 1, "fixture must be Vision-domain OOB")
        let usable = DisplayOCRPanelLocator.usableVisionBox(raw)
        let box = usable ?? .null
        #expect(usable != nil)
        #expect(box.minX >= 0)
        #expect(box.minY >= 0)
        #expect(box.maxX <= 1 + 0.000_001)
        #expect(box.maxY <= 1 + 0.000_001)
        #expect(abs(box.minX - 0.9656) < 0.000_001)
        #expect(abs(box.minY - 0.9464) < 0.000_001)
        #expect(abs(box.maxX - 1) < 0.000_001)
        #expect(abs(box.maxY - 1) < 0.000_001)
    }

    @Test func usableVisionBoxRejectsMostlyOutsideUnitSquare() {
        // Only the 0.1×0.1 corner is inside → 4% of area; must reject.
        let mostlyOff = CGRect(x: 0.9, y: 0.9, width: 0.5, height: 0.5)
        #expect(DisplayOCRPanelLocator.usableVisionBox(mostlyOff) == nil)

        let inside = CGRect(x: 0.2, y: 0.3, width: 0.4, height: 0.1)
        let kept = DisplayOCRPanelLocator.usableVisionBox(inside) ?? .null
        #expect(abs(kept.minX - inside.minX) < 0.000_001)
        #expect(abs(kept.minY - inside.minY) < 0.000_001)
        #expect(abs(kept.width - inside.width) < 0.000_001)
        #expect(abs(kept.height - inside.height) < 0.000_001)

        #expect(DisplayOCRPanelLocator.usableVisionBox(.null) == nil)
        #expect(
            DisplayOCRPanelLocator.usableVisionBox(CGRect(x: 0, y: 0, width: 0, height: 1)) == nil
        )
    }

    @Test func topLeftPixelRectUsesClampedVisionBoxForOverhang() throws {
        let raw = CGRect(x: 0.9656, y: 0.9464, width: 0.0395, height: 0.0789)
        let usable = try #require(DisplayOCRPanelLocator.usableVisionBox(raw))
        let pixels = try #require(
            DisplayOCRPanelLocator.topLeftPixelRect(
                visionBox: usable,
                imageWidth: 4000,
                imageHeight: 3000
            )
        )
        #expect(pixels.minX >= 0)
        #expect(pixels.minY >= 0)
        #expect(pixels.maxX <= 4000 + 0.001)
        #expect(pixels.maxY <= 3000 + 0.001)
    }

    /// #755 settle-first: the raw Vision box is passed along before clamp so
    /// callers can tell Vision-domain OOB from a conversion bug.
    @Test func rawVisionBoxHandlerSeesUnclampedBoxBeforePixelRegion() throws {
        let raw = CGRect(x: 0.9656, y: 0.9464, width: 0.0395, height: 0.0789)
        #expect(raw.maxX > 1 || raw.maxY > 1)
        let seen = RawVisionBoxCapture()
        try DisplayOCRPanelLocator.$rawVisionBoxHandler.withValue({ seen.record($0) }) {
            let pixels = try #require(
                DisplayOCRPanelLocator.pixelRegion(
                    fromChosenVisionBox: raw,
                    imageWidth: 4000,
                    imageHeight: 3000
                )
            )
            let observed = try #require(seen.value)
            #expect(abs(observed.minX - raw.minX) < 0.000_001)
            #expect(abs(observed.minY - raw.minY) < 0.000_001)
            #expect(abs(observed.width - raw.width) < 0.000_001)
            #expect(abs(observed.height - raw.height) < 0.000_001)
            #expect(observed.maxX > 1 || observed.maxY > 1, "hook must see Vision-domain OOB")
            #expect(pixels.minX >= 0)
            #expect(pixels.minY >= 0)
            #expect(pixels.maxX <= 4000 + 0.001)
            #expect(pixels.maxY <= 3000 + 0.001)
        }
    }

    @Test func rawVisionBoxHandlerStillFiresWhenVisionBoxIsRejected() {
        let mostlyOff = CGRect(x: 0.9, y: 0.9, width: 0.5, height: 0.5)
        let seen = RawVisionBoxCapture()
        DisplayOCRPanelLocator.$rawVisionBoxHandler.withValue({ seen.record($0) }) {
            let pixels = DisplayOCRPanelLocator.pixelRegion(
                fromChosenVisionBox: mostlyOff,
                imageWidth: 1000,
                imageHeight: 1000
            )
            #expect(pixels == nil)
            #expect(seen.value == mostlyOff)
        }
    }

    // MARK: - CoreML source cache fingerprint (#724)
    // Flat `.mlmodel` fixtures. The suggested name is a package directory
    // (`modelFileName`); cache eligibility follows the filesystem, not that name.

    @Test func sourceFingerprintChangesWhenFileIsOverwritten() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ocr-724-fp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("PanelLocalizer.mlmodel")
        try Data("model-v1".utf8).write(to: url)
        let first = try #require(DisplayOCRPanelLocator.sourceFingerprint(at: url))
        try Data("model-v2-longer-bytes".utf8).write(to: url)
        let second = try #require(DisplayOCRPanelLocator.sourceFingerprint(at: url))
        #expect(first != second)
    }

    /// `.mlpackage` directories can change interior weights without touching the
    /// package directory's own mtime/size, so the compiled cache must not key them.
    @Test func compiledModelCacheSkippedForPackageDirectorySources() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ocr-724-pkg-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let package = root.appendingPathComponent("Panel.mlpackage", isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("PanelLocalizer.mlmodel")
        try Data("model-v1".utf8).write(to: file)

        #expect(DisplayOCRPanelLocator.usesCompiledModelCache(forSourceAt: file))
        #expect(!DisplayOCRPanelLocator.usesCompiledModelCache(forSourceAt: package))

        #if canImport(CoreML) && canImport(Vision) && !os(watchOS)
        DisplayOCRPanelLocator.resetCompiledModelCacheForTesting()
        defer { DisplayOCRPanelLocator.resetCompiledModelCacheForTesting() }
        let fingerprint = try #require(DisplayOCRPanelLocator.sourceFingerprint(at: package))
        let seeded = root.appendingPathComponent("seeded.mlmodelc", isDirectory: true)
        try FileManager.default.createDirectory(at: seeded, withIntermediateDirectories: true)
        DisplayOCRPanelLocator.seedCompiledModelCacheForTesting(
            sourcePath: package.standardizedFileURL.path,
            fingerprint: fingerprint,
            compiledURL: seeded
        )
        #expect(
            DisplayOCRPanelLocator.cachedCompiledURLForTesting(
                sourcePath: package.standardizedFileURL.path,
                fingerprint: fingerprint
            ) == nil,
            "directory packages must not hit the compiled cache even if seeded"
        )
        #endif
    }

    @Test func loadCoreMLDistinguishesMissingAndCorrupt() throws {
        let missing = URL(fileURLWithPath: "/tmp/display-ocr-lab-missing-\(UUID().uuidString).mlmodel")
        switch DisplayOCRPanelLocator.loadCoreML(modelAt: missing) {
        case .failed(.missing):
            break
        default:
            Issue.record("missing file must be .failed(.missing)")
        }
        #expect(DisplayOCRPanelLocator.coreML(modelAt: missing) == nil)

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ocr-724-corrupt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let corrupt = dir.appendingPathComponent("PanelLocalizer.mlmodel")
        try Data("not a Core ML model".utf8).write(to: corrupt)
        switch DisplayOCRPanelLocator.loadCoreML(modelAt: corrupt) {
        case .failed(.corrupt):
            break
        default:
            Issue.record("garbage bytes must be .failed(.corrupt)")
        }
        #expect(DisplayOCRPanelLocator.coreML(modelAt: corrupt) == nil)
    }

    @Test func locatorStepWritesNormalizedSharedPanelSlotWithProvenance() async throws {
        let locator = DisplayOCRPanelLocator { _ in
            CGRect(x: 20, y: 10, width: 100, height: 40)
        }
        let sequence = CoreMLStepSequence(
            steps: [locator.coreMLStep(id: "panel", name: "Panel")]
        )

        let result = try await sequence.execute(image: testImage(width: 200, height: 100))

        #expect(
            result.chosenPanelRect
                == DisplayOCRNormalizedBox(x: 0.1, y: 0.1, width: 0.5, height: 0.4)
        )
        #expect(result.stepArtifacts[.panelRegion]?.type == .panelRect)
        #expect(result.stepSlotProvenance[.panelRegion] == "step:panel")
        #expect(result.attempts.map(\.id) == ["step:panel"])
        #expect(result.attempts.first?.chosen == true)
    }

    @Test func locatorStepReportsMissingPanelAsExplicitFailure() async throws {
        let locator = DisplayOCRPanelLocator { _ in nil }
        let sequence = CoreMLStepSequence(
            steps: [locator.coreMLStep(id: "panel", name: "Panel")]
        )

        let result = try await sequence.execute(image: testImage(width: 20, height: 10))

        #expect(result.outcome == .inputFailed)
        #expect(result.chosenPanelRect == nil)
        #expect(result.attempts.map(\.id) == ["step:panel"])
        guard case .failed(let reason) = result.attempts.first?.outcome else {
            Issue.record("missing panel must be an explicit failed step")
            return
        }
        #expect(reason.contains("panelNotFound"))
    }

    #if canImport(CoreML) && canImport(Vision) && !os(watchOS)
    @Test func compiledCacheMissesAfterSourceFingerprintChanges() throws {
        DisplayOCRPanelLocator.resetCompiledModelCacheForTesting()
        defer { DisplayOCRPanelLocator.resetCompiledModelCacheForTesting() }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ocr-724-cache-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("PanelLocalizer.mlmodel")
        try Data("model-v1".utf8).write(to: url)
        let firstFingerprint = try #require(DisplayOCRPanelLocator.sourceFingerprint(at: url))
        let compiled = dir.appendingPathComponent("seeded.mlmodelc", isDirectory: true)
        try FileManager.default.createDirectory(at: compiled, withIntermediateDirectories: true)
        DisplayOCRPanelLocator.seedCompiledModelCacheForTesting(
            sourcePath: url.standardizedFileURL.path,
            fingerprint: firstFingerprint,
            compiledURL: compiled
        )

        try Data("not a Core ML model".utf8).write(to: url)
        let secondFingerprint = try #require(DisplayOCRPanelLocator.sourceFingerprint(at: url))
        #expect(firstFingerprint != secondFingerprint)
        #expect(
            DisplayOCRPanelLocator.cachedCompiledURLForTesting(
                sourcePath: url.standardizedFileURL.path,
                fingerprint: secondFingerprint
            ) == nil
        )

        switch DisplayOCRPanelLocator.loadCoreML(modelAt: url) {
        case .failed(.corrupt):
            break
        default:
            Issue.record("overwrite with garbage must recompile and fail as corrupt")
        }
        #expect(DisplayOCRPanelLocator.coreML(modelAt: url) == nil)
    }
    #endif

    private func testImage(width: Int, height: Int) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        return try #require(context.makeImage())
    }
}
