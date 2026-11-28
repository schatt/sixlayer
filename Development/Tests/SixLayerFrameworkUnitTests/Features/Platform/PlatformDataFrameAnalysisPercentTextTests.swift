//
//  PlatformDataFrameAnalysisPercentTextTests.swift
//  SixLayerFramework
//
//  Issue #725: the data-quality headline was `Int(score ?? 0 * 100)`. `*` binds tighter
//  than `??`, so the 0...1 score was truncated without scaling and 0.85 showed as "0%".
//  The percent must scale first, round like the rest of the framework, and never trap.
//

import Foundation
import Testing
@testable import SixLayerFramework

@Suite("Platform DataFrame Analysis Percent Text (#725)")
struct PlatformDataFrameAnalysisPercentTextTests {

    @Test func fractionalScoreIsScaledToAPercent() {
        #expect(dataQualityPercentText(0.85) == "85%")
        #expect(dataQualityPercentText(0.5) == "50%")
    }

    @Test func fullScoreIsOneHundredPercent() {
        #expect(dataQualityPercentText(1.0) == "100%")
    }

    @Test func zeroScoreIsZeroPercent() {
        #expect(dataQualityPercentText(0.0) == "0%")
    }

    @Test func missingScoreIsZeroPercent() {
        #expect(dataQualityPercentText(nil) == "0%")
    }

    @Test func fractionalPercentRoundsToTheNearestWhole() {
        #expect(dataQualityPercentText(0.849) == "85%")
        #expect(dataQualityPercentText(0.851) == "85%")
    }

    @Test func nonFiniteScoreShowsEmDash() {
        #expect(dataQualityPercentText(.nan) == "\u{2014}%")
        #expect(dataQualityPercentText(.infinity) == "\u{2014}%")
    }
}
