//
//  Layer3StrategyWidthTests.swift
//  SixLayerFrameworkUnitTests
//
//  Issue #726: `calculateOptimalColumns` converted screen width with `Int(Double)`,
//  which traps on NaN and infinity. These tests pin the non-trapping contract for the
//  public Layer 3 entry point that reaches it.
//

import SwiftUI
import Testing
@testable import SixLayerFramework

@Suite("Layer 3 strategy width (#726)")
struct Layer3StrategyWidthTests {

    @Test func selectCardLayoutStrategy_nanWidthKeepsAtLeastOneColumn() {
        let strategy = selectCardLayoutStrategy_L3(
            contentCount: 6,
            screenWidth: .nan,
            deviceType: .phone,
            contentComplexity: .simple
        )
        #expect(strategy.columns >= 1)
    }

    @Test func selectCardLayoutStrategy_infiniteWidthIsCappedByDevice() {
        let strategy = selectCardLayoutStrategy_L3(
            contentCount: 6,
            screenWidth: .infinity,
            deviceType: .mac,
            contentComplexity: .simple
        )
        #expect(strategy.columns >= 1)
        #expect(strategy.columns <= 6)
    }
}
