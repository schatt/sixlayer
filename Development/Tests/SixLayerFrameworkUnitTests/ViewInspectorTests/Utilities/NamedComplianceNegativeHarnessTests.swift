//
//  NamedComplianceNegativeHarnessTests.swift
//  SixLayerFrameworkUnitTests
//
//  Harness self-check for #728: a named-compliance absence check must not pass
//  just because the expected pattern names the component.
//

import Testing
import SwiftUI
#if canImport(ViewInspector)
import ViewInspector
#endif
@testable import SixLayerFramework

#if canImport(ViewInspector)
@Suite("Named compliance negative harness (#728)", HostedViewTestIsolationTrait())
struct NamedComplianceNegativeHarnessTests {

    @Test @MainActor func lacksNamedComponentWhenViewHasNoSuchComponent() {
        let view = Text("Hello")
        #expect(
            AccessibilityTestUtilities.testComponentLacksMatchingIdentifier(
                view,
                expectedPattern: "*SubmitButton*",
                platform: .iOS,
                componentName: "SubmitButton"
            ),
            "A view with no SubmitButton must lack a *SubmitButton* identifier (#728)"
        )
    }
}
#endif
