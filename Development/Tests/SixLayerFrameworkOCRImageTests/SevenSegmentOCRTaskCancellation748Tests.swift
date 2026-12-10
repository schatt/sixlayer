//
//  SevenSegmentOCRTaskCancellation748Tests.swift
//  SixLayerFrameworkOCRImageTests
//
//  Cooperative Task cancellation for SevenSegmentOCR.decode (#748).
//  Cancelled decode returns empty text with confidence 0; locateAndRead
//  must stop before remaining crops.
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("Seven-segment OCR Task cancellation (#748)")
struct SevenSegmentOCRTaskCancellation748Tests {

    /// Cancelled decode must return the documented empty/`0` result, not a
    /// completed read the host would treat as success.
    @Test func cancelledDecodeReturnsEmptyTextAndZeroConfidence() async {
        let image = SegmentPanel.render(rows: [atoms("31.25")])
        let task = Task {
            await SevenSegmentOCR.decode(cgImage: image, localizeDigitPanel: false)
        }
        task.cancel()
        let result = await task.value
        #expect(result.extractedText.isEmpty)
        #expect(result.confidence == 0)
    }

    /// Non-cancelled path stays unchanged on the same fixture.
    @Test func nonCancelledDecodeStillReadsThePanel() async {
        let image = SegmentPanel.render(rows: [atoms("31.25")])
        let result = await SevenSegmentOCR.decode(cgImage: image, localizeDigitPanel: false)
        #expect(result.extractedText == "31.25")
        #expect(result.confidence == 1)
    }

    /// Cancelling mid-locate must stop before the remaining candidate crops.
    @Test func cancelledLocateAndReadStopsBeforeRemainingCrops() async throws {
        let sealed = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            bezelLevel: 40,
            bezelWidth: 8
        )
        let frame = embed(
            sealed,
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: 180,
            originY: 420,
            fill: 180
        )
        let (pixels, width, height) = try #require(grayPixels(frame))

        let baseline = SevenSegmentLocateCropCounter()
        await SevenSegmentLatticeReader.$locateCropCounter.withValue(baseline) {
            _ = SevenSegmentLatticeReader.locateAndRead(
                pixels: pixels, width: width, height: height
            )
        }
        try #require(baseline.count >= 2, "fixture must yield multiple locate crops; got \(baseline.count)")

        let midFlight = SevenSegmentLocateCropCounter(pauseOnAttempt: 1)
        let task = Task {
            await SevenSegmentLatticeReader.$locateCropCounter.withValue(midFlight) {
                _ = SevenSegmentLatticeReader.locateAndRead(
                    pixels: pixels, width: width, height: height
                )
            }
        }
        // Hold the worker on the first crop, then cancel (avoids wait/cancel race).
        let started = await midFlight.waitUntilPaused(timeout: 120)
        #expect(started, "locateAndRead should begin a crop before cancel")
        task.cancel()
        midFlight.release()
        _ = await task.value
        #expect(
            midFlight.count < baseline.count,
            "cancelled locate kept going: mid=\(midFlight.count) baseline=\(baseline.count)"
        )
    }

    /// Cancelling mid-deskew must stop before the remaining angle trials
    /// (Greptile P1 on #762 / #748).
    @Test func cancelledDecodeStopsDeskewAngleSearch() async throws {
        let image = SegmentPanel.render(rows: [atoms("31.25")])
        let baseline = SevenSegmentLocateCropCounter()
        await SevenSegmentOCR.$deskewAngleCounter.withValue(baseline) {
            _ = await SevenSegmentOCR.decode(
                cgImage: image,
                deskewMaximumDegrees: 3,
                localizeDigitPanel: false
            )
        }
        try #require(baseline.count >= 2, "deskew must try multiple angles; got \(baseline.count)")

        let midFlight = SevenSegmentLocateCropCounter(pauseOnAttempt: 1)
        let task = Task {
            await SevenSegmentOCR.$deskewAngleCounter.withValue(midFlight) {
                _ = await SevenSegmentOCR.decode(
                    cgImage: image,
                    deskewMaximumDegrees: 3,
                    localizeDigitPanel: false
                )
            }
        }
        // Hold the worker on the first angle, then cancel (avoids wait/cancel race).
        let started = await midFlight.waitUntilPaused(timeout: 30)
        #expect(started, "deskew should begin an angle trial before cancel")
        task.cancel()
        midFlight.release()
        _ = await task.value
        #expect(
            midFlight.count < baseline.count,
            "cancelled deskew kept going: mid=\(midFlight.count) baseline=\(baseline.count)"
        )
    }

    /// Bound: a cancelled localized decode on a large frame must not burn the
    /// ~1.3s busy window from the display-ocr-lab profile (#748). Mid-flight
    /// crop abort is covered by `cancelledLocateAndReadStopsBeforeRemainingCrops`;
    /// this locks the public decode entry/stage checks on the localized path.
    @Test func cancelledLocalizedDecodeReturnsWithinBound() async {
        let sealed = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            bezelLevel: 40,
            bezelWidth: 8
        )
        let frame = embed(
            sealed,
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: 180,
            originY: 420,
            fill: 180
        )
        let task = Task {
            await SevenSegmentOCR.decode(cgImage: frame, localizeDigitPanel: true)
        }
        task.cancel()
        let start = ContinuousClock.now
        let result = await task.value
        let elapsed = ContinuousClock.now - start
        #expect(result.extractedText.isEmpty)
        #expect(result.confidence == 0)
        // Half the 1.3s profile busy window — already-cancelled must exit at
        // the first stage check, not run digitPanelBounds / locateAndRead.
        #expect(elapsed < .milliseconds(650), "cancelled decode took \(elapsed)")
    }

    // MARK: - Helpers

    private func atoms(_ text: String) -> [SegmentPanel.Atom] {
        text.map { character in
            switch character {
            case "0"..."9":
                return .digit(digit(Int(String(character)) ?? 0))
            case ".":
                return .period
            case ",":
                return .comma
            case "-":
                return .hyphen
            case ":":
                return .colon
            case "_":
                return .topBar
            case " ":
                return .gap(SegmentPanel.groupGap)
            default:
                return .gap(0)
            }
        }
    }

    private func digit(_ value: Int) -> SevenSegmentPattern {
        switch value {
        case 0: return [.a, .b, .c, .d, .e, .f]
        case 1: return [.b, .c]
        case 2: return [.a, .b, .d, .e, .g]
        case 3: return [.a, .b, .c, .d, .g]
        case 4: return [.b, .c, .f, .g]
        case 5: return [.a, .c, .d, .f, .g]
        case 6: return [.a, .c, .d, .e, .f, .g]
        case 7: return [.a, .b, .c]
        case 8: return [.a, .b, .c, .d, .e, .f, .g]
        default: return [.a, .b, .c, .d, .f, .g]
        }
    }

    private func embed(
        _ panel: CGImage,
        canvasWidth: Int,
        canvasHeight: Int,
        originX: Int,
        originY: Int,
        fill: UInt8
    ) -> CGImage {
        var pixels = [UInt8](repeating: fill, count: canvasWidth * canvasHeight)
        let panelW = panel.width
        let panelH = panel.height
        guard let provider = panel.dataProvider,
              let data = provider.data,
              CFDataGetLength(data) >= panelW * panelH,
              let bytes = CFDataGetBytePtr(data)
        else {
            return solidGrayImage(pixels: pixels, width: canvasWidth, height: canvasHeight)
        }
        let rowBytes = panel.bytesPerRow
        for y in 0..<panelH {
            let destY = originY + y
            guard destY >= 0, destY < canvasHeight else { continue }
            for x in 0..<panelW {
                let destX = originX + x
                guard destX >= 0, destX < canvasWidth else { continue }
                pixels[destY * canvasWidth + destX] = bytes[y * rowBytes + x]
            }
        }
        return solidGrayImage(pixels: pixels, width: canvasWidth, height: canvasHeight)
    }

    private func solidGrayImage(pixels: [UInt8], width: Int, height: Int) -> CGImage {
        let data = Data(pixels) as CFData
        let provider = CGDataProvider(data: data)!
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }

    private func grayPixels(_ image: CGImage) -> (pixels: [UInt8], width: Int, height: Int)? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
              let provider = image.dataProvider,
              let data = provider.data,
              let bytes = CFDataGetBytePtr(data)
        else { return nil }
        let rowBytes = image.bytesPerRow
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                pixels[y * width + x] = bytes[y * rowBytes + x]
            }
        }
        return (pixels, width, height)
    }

    private func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        if condition() { return true }
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }
}
