//
//  PlatformNavigationWidthTaskIDTests.swift
//  SixLayerFrameworkUnitTests
//
//  Issue #734: `widthTaskID` converted width with `Int(Double)`, which traps for NaN,
//  infinity, and values outside `Int`'s range. The only caller sanitizes width today,
//  so these tests pin the function's own contract: non-trapping, truncating toward
//  zero, saturating at the integer bounds.
//

import CoreGraphics
import Testing
@testable import SixLayerFramework

@Suite("Navigation width task ID (#734)")
struct PlatformNavigationWidthTaskIDTests {

    @Test func truncatesHundredthsTowardZero() {
        #expect(platformNavigationWidthTaskID(900.5) == 90050)
        #expect(platformNavigationWidthTaskID(12.345) == 1234)
        #expect(platformNavigationWidthTaskID(0) == 0)
    }

    @Test func nanMapsToZero() {
        #expect(platformNavigationWidthTaskID(.nan) == 0)
    }

    @Test func infinityMapsToIntegerBounds() {
        #expect(platformNavigationWidthTaskID(.infinity) == Int.max)
        #expect(platformNavigationWidthTaskID(-.infinity) == Int.min)
    }

    @Test func hugeFiniteWidthSaturates() {
        #expect(platformNavigationWidthTaskID(1e300) == Int.max)
    }
}
