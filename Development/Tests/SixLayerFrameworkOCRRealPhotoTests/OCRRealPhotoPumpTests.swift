//
//  OCRRealPhotoPumpTests.swift
//  SixLayerFrameworkOCRRealPhotoTests
//
//  Labeled private pump photos (#729). Each decode is slow and needs the
//  private fixtures repo, so this runs in SLF-*-RealPhotoTests, not in
//  SLF-*-OCRImageTests.
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("Seven-segment OCR real pump photos (#729)")
struct OCRRealPhotoPumpTests {

    /// Every labeled pump photo in the private fixtures repo, read the way
    /// the app reads a library photo (panel search on). The sale panel's
    /// total and gallons in the photo's `expected_values.json` must come
    /// back as rows. (Price per gallon is on a separate grade window on
    /// these pumps, not in the sale panel.) Photos that
    /// do not read yet are known issues; one that starts reading fails here
    /// until it leaves `pumpPhotosNotReadingYet`, so progress is kept.
    @Test(
        .enabled(if: FileManager.default.fileExists(atPath: OCRRealPhotoPumpTests.scenario1Photo)),
        arguments: OCRRealPhotoPumpTests.pumpPhotos
    )
    func pumpPhotoReadsItsExpectedValues(_ photoPath: String) throws {
        let photo = Self.sevenSegmentFixtures.appendingPathComponent(photoPath)
        let folder = photo.deletingLastPathComponent()
        let labels = try JSONSerialization.jsonObject(
            with: Data(contentsOf: folder.appendingPathComponent("expected_values.json"))
        ) as? [String: Any]
        let display = try #require(labels?["pump_display"] as? [String: String])
        let expected = ["totalCost", "gallons"].compactMap { display[$0] }.filter { !$0.isEmpty }
        let image = try #require(PlatformImage.cgImage(opening: Data(contentsOf: photo)))
        let read = SevenSegmentOCR.decode(cgImage: image, localizeDigitPanel: true).extractedText
        let rows = Set(read.split(separator: "\n").map { $0.replacingOccurrences(of: " ", with: "") })
        let missing = expected.filter { !rows.contains($0) }
        if Self.pumpPhotosNotReadingYet.contains(photoPath) {
            withKnownIssue("Pump photo \(photoPath) does not read yet (#600)") {
                #expect(missing.isEmpty, "read [\(read)], missing \(missing)")
            }
        } else {
            #expect(missing.isEmpty, "read [\(read)], missing \(missing)")
        }
    }

    /// `seven-segment/` in the private fixtures repo.
    static let sevenSegmentFixtures = URL(fileURLWithPath: scenario1Photo)
        .deletingLastPathComponent() // scenario_1
        .deletingLastPathComponent() // fuel_purchase
        .deletingLastPathComponent() // seven-segment

    /// Labeled pump photos, relative to `seven-segment/`.
    static let pumpPhotos: [String] = (1...9).map { "fuel_purchase/scenario_\($0)/ti_fp_s\($0)_pump.jpg" }
        + ["pump_display/light_digits_7493/IMG_7493.HEIC"]

    /// Still missing on macOS: s2 9/8.0--, s3 1.07, s4 31.25/0523-, s6 88.
    /// Scenario 1 reads 32.88 and 8.022.
    static let pumpPhotosNotReadingYet: Set<String> = Set(
        [2, 3, 4, 6].map { "fuel_purchase/scenario_\($0)/ti_fp_s\($0)_pump.jpg" }
    )

    /// `Development/` for this checkout (`…/Tests/SixLayerFrameworkOCRRealPhotoTests/` → up 3).
    private static var developmentDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// Scenario-1 pump photo from the private fixtures repo
    /// (`Development/TestFixtures/private`, schatt/sixlayer-test-fixtures).
    /// `Development/scripts/fetch-private-fixtures.sh` clones it; without access these tests skip.
    static let scenario1Photo = developmentDirectory
        .appendingPathComponent("TestFixtures/private/seven-segment/fuel_purchase/scenario_1/ti_fp_s1_pump.jpg")
        .path
}
