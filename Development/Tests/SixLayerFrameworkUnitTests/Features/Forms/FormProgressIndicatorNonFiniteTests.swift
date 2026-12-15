//
//  FormProgressIndicatorNonFiniteTests.swift
//  SixLayerFrameworkUnitTests
//
//  Issue #726: `FormProgressIndicator` built its accessibility label with
//  `Int(progress.percentage * 100)`. `FormProgress.init` is public and accepts any
//  `Double`, so a non-finite percentage reaches `Int(Double)` and traps. These tests
//  pin that the indicator body evaluates without trapping.
//

import SwiftUI
import Testing
@testable import SixLayerFramework

@Suite("Form progress indicator non-finite percentage (#726)")
@MainActor
struct FormProgressIndicatorNonFiniteTests {

    @Test func body_nanPercentageDoesNotTrap() {
        let progress = FormProgress(completed: 0, total: 3, percentage: .nan)
        _ = FormProgressIndicator(progress: progress).body
    }

    @Test func body_infinitePercentageDoesNotTrap() {
        let progress = FormProgress(completed: 3, total: 3, percentage: .infinity)
        _ = FormProgressIndicator(progress: progress).body
    }
}
