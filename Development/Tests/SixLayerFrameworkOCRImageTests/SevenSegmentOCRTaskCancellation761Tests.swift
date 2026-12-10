//
//  SevenSegmentOCRTaskCancellation761Tests.swift
//  SixLayerFrameworkOCRImageTests
//
//  Cooperative Task cancellation for await SevenSegmentOCR.decode(frames:) (#761).
//  concurrentPerform workers do not inherit Task.isCancelled; cancel must
//  bridge into frame workers and return empty text / confidence 0 (#748).
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("Seven-segment OCR multi-frame Task cancellation (#761)")
struct SevenSegmentOCRTaskCancellation761Tests {

    /// Cancelled multi-frame decode must return the #748 empty/`0` contract,
    /// not a completed vote the host would treat as success.
    @Test func cancelledMultiFrameDecodeReturnsEmptyTextAndZeroConfidence() async {
        let image = SegmentPanel.render(rows: [atoms("31.25")])
        let frames = Array(repeating: image, count: 6)
        let task = Task {
            await SevenSegmentOCR.decode(
                frames: frames,
                keyFrame: image,
                localizeDigitPanel: false
            )
        }
        task.cancel()
        let result = await task.value
        #expect(result.extractedText.isEmpty)
        #expect(result.confidence == 0)
    }

    /// Already-cancelled multi-frame must not start per-frame decodes.
    @Test func cancelledMultiFrameDoesNotStartFrameDecodes() async {
        let image = SegmentPanel.render(rows: [atoms("31.25")])
        let frames = Array(repeating: image, count: 6)
        let counter = SevenSegmentLocateCropCounter()
        let task = Task {
            await SevenSegmentOCR.$frameDecodeCounter.withValue(counter) {
                await SevenSegmentOCR.decode(
                    frames: frames,
                    keyFrame: image,
                    localizeDigitPanel: false
                )
            }
        }
        task.cancel()
        let result = await task.value
        #expect(result.extractedText.isEmpty)
        #expect(result.confidence == 0)
        #expect(
            counter.count == 0,
            "cancelled multi-frame still started \(counter.count) frame decodes"
        )
    }

    /// Cancelling after the first frame starts must stop remaining frame work
    /// and still return empty/`0` (not a partial vote).
    ///
    /// Use more images than typical `activeProcessorCount` so the work-queue
    /// pause gate holds only one claim per worker; remaining indices stay
    /// unclaimed after cancel (`midFlight.count < baseline`).
    @Test func cancelledMultiFrameStopsRemainingFrameDecodes() async throws {
        let image = SegmentPanel.render(rows: [atoms("31.25")])
        let frameCount = 32
        let frames = Array(repeating: image, count: frameCount)

        let baseline = SevenSegmentLocateCropCounter()
        await SevenSegmentOCR.$frameDecodeCounter.withValue(baseline) {
            _ = await SevenSegmentOCR.decode(
                frames: frames,
                keyFrame: image,
                localizeDigitPanel: false
            )
        }
        let expectedStarts = frameCount + 1 // key + frames
        try #require(
            baseline.count == expectedStarts,
            "baseline must start every frame; got \(baseline.count)"
        )

        let midFlight = SevenSegmentLocateCropCounter(pauseOnAttempt: 1)
        let task = Task {
            await SevenSegmentOCR.$frameDecodeCounter.withValue(midFlight) {
                await SevenSegmentOCR.decode(
                    frames: frames,
                    keyFrame: image,
                    localizeDigitPanel: false
                )
            }
        }
        let started = await midFlight.waitUntilPaused(timeout: 30)
        #expect(started, "multi-frame decode should begin a frame before cancel")
        task.cancel()
        midFlight.release()
        let result = await task.value
        #expect(result.extractedText.isEmpty)
        #expect(result.confidence == 0)
        #expect(
            midFlight.count < baseline.count,
            "cancelled multi-frame kept starting frames: mid=\(midFlight.count) baseline=\(baseline.count)"
        )
    }

    /// Non-cancelled multi-frame path stays unchanged on the same fixtures.
    @Test func nonCancelledMultiFrameStillVotes() async {
        let good = SegmentPanel.render(rows: [atoms("31.25"), atoms("7.623")])
        let glared = SegmentPanel.render(rows: [atoms("37.25"), atoms("7.623")])
        let result = await SevenSegmentOCR.decode(
            frames: [good, glared, good],
            keyFrame: good,
            localizeDigitPanel: false
        )
        #expect(result.extractedText == "31.25\n7.623")
        #expect(result.confidence >= 0.79 && result.confidence <= 0.81)
    }

    /// Already-cancelled multi-frame must return within a bound — not burn a
    /// full parallel decode of every frame.
    @Test func cancelledMultiFrameDecodeReturnsWithinBound() async {
        let image = SegmentPanel.render(rows: [atoms("31.25")])
        let frames = Array(repeating: image, count: 6)
        let task = Task {
            await SevenSegmentOCR.decode(
                frames: frames,
                keyFrame: image,
                localizeDigitPanel: false
            )
        }
        task.cancel()
        let start = ContinuousClock.now
        let result = await task.value
        let elapsed = ContinuousClock.now - start
        #expect(result.extractedText.isEmpty)
        #expect(result.confidence == 0)
        // Well under one localized single-frame budget; already-cancelled must
        // exit before scheduling frame work.
        #expect(elapsed < .milliseconds(650), "cancelled multi-frame took \(elapsed)")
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
}
