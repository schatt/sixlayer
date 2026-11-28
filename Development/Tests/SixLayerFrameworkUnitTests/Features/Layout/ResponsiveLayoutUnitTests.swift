//
//  ResponsiveLayoutUnitTests.swift
//  SixLayerFrameworkUnitTests
//
//  Unit-lane coverage for ResponsiveLayout (#469).
//

import SwiftUI
import Testing
@testable import SixLayerFramework

@Suite("ResponsiveLayout (#469)")
struct ResponsiveLayoutUnitTests {

    // MARK: - Column ceiling (#731)

    @Test func gridColumns_moderateTinyMinWidthIsCappedAt24() {
        // 900 / 10 = 90 uncapped columns; the ceiling is 24.
        #expect(ResponsiveLayout.gridColumns(for: 900, minWidth: 10).count == 24)
    }

    @Test func gridColumns_tinyMinWidthDoesNotAllocateUnboundedColumns() {
        // Uncapped, 900 / 1e-9 would request ~9e11 GridItems.
        #expect(ResponsiveLayout.gridColumns(for: 900, minWidth: 1e-9).count == 24)
    }

    @Test func gridColumns_hugeWidthIsCappedAt24() {
        #expect(ResponsiveLayout.gridColumns(for: 1e300, minWidth: 300).count == 24)
    }

    @Test func gridColumns_countExactlyAtCeilingIsUnchanged() {
        #expect(ResponsiveLayout.gridColumns(for: 900, minWidth: 37.5).count == 24)
    }

    // MARK: - Non-finite and zero inputs (#726)

    @Test func gridColumns_zeroMinWidthYieldsOneColumn() {
        #expect(ResponsiveLayout.gridColumns(for: 900, minWidth: 0).count == 1)
    }

    @Test func gridColumns_nanMinWidthYieldsOneColumn() {
        #expect(ResponsiveLayout.gridColumns(for: 900, minWidth: .nan).count == 1)
    }

    @Test func gridColumns_nonFiniteWidthYieldsOneColumn() {
        #expect(ResponsiveLayout.gridColumns(for: .nan, minWidth: 300).count == 1)
        #expect(ResponsiveLayout.gridColumns(for: .infinity, minWidth: 300).count == 1)
    }

    @Test func gridColumns_countsFromWidthOverMinWidth() {
        let columns = ResponsiveLayout.gridColumns(for: 900, minWidth: 300)
        #expect(columns.count == 3)
    }

    @Test func gridColumns_narrowWidthYieldsAtLeastOne() {
        let columns = ResponsiveLayout.gridColumns(for: 100, minWidth: 300)
        #expect(columns.count == 1)
    }

    @Test func gridItemData_idDerivesFromTitle() {
        let item = GridItemData(
            title: "A",
            subtitle: "B",
            icon: "star",
            color: .blue
        )
        #expect(item.id == "A")
        #expect(item.title == "A")
        #expect(item.subtitle == "B")
        #expect(item.icon == "star")
    }
}

@Suite("ResponsiveLayout hosts (#469)", HostedViewTestIsolationTrait())
struct ResponsiveLayoutHostUnitTests {

    @Test @MainActor
    func adaptiveGridHosts() {
        TestSetupUtilities.hostExpectingPlatformRoot {
            ResponsiveLayout.adaptiveGrid {
                Text("Cell")
            }
        }
    }

    @Test @MainActor
    func verticalGridHosts() {
        TestSetupUtilities.hostExpectingPlatformRoot {
            ResponsiveLayout.verticalGrid {
                Text("Cell")
            }
        }
    }
}
