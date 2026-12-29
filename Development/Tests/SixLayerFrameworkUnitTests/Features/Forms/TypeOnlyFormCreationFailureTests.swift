//
//  TypeOnlyFormCreationFailureTests.swift
//  SixLayerFrameworkUnitTests
//
//  A type-only form whose entity cannot be created must show that failure.
//  It must not stay on "Creating form..." after onAppear (#601).
//

import Foundation
import SwiftUI
import Testing
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
@testable import SixLayerFramework

/// Whether `platform` has `UIView`. `canImport(UIKit)` is true on watchOS,
/// but `UIView` is unavailable there (#831).
///
/// Deliberate red stub: watchOS still reports available, matching the
/// current `canImport(UIKit)` gate.
func typeOnlyFormCreationUIViewIsAvailable(on platform: SixLayerPlatform) -> Bool {
    switch platform {
    case .macOS:
        return false
    case .iOS, .tvOS, .visionOS, .watchOS:
        return true
    }
}

private struct TypeOnlyCreationProbe601 {
    var title: String
}

@Suite("Type-only form creation failure (#601)", .hostedViewIsolation)
struct TypeOnlyFormCreationFailureTests {

    #if !os(visionOS) && !os(watchOS)
    @Test @MainActor func failedCreationShowsErrorInsteadOfSpinner() throws {
        let modelName = DataIntrospectionEngine.hintsModelName(for: TypeOnlyCreationProbe601.self)
        let hintsFolder = try HintsTestFixtures.makeFullyDeclarativeHintsFolder(modelName: modelName)
        defer { HintsTestFixtures.removeRoot(ofHintsFolder: hintsFolder) }
        let registry = DataHintsRegistry(loader: FileBasedDataHintsLoader(searchDirectories: [hintsFolder]))

        let analysis = DataIntrospectionEngine.analyzeFromType(TypeOnlyCreationProbe601.self, hintsRegistry: registry)
        #expect(analysis != nil, "Probe must take the type-only form path")

        let view = IntelligentFormView.generateForm(for: TypeOnlyCreationProbe601.self, hintsRegistry: registry)
        #expect(
            viewTreeContainsTypeName(view, fragment: "TypeOnlyFormWrapper"),
            "Type-only generation did not build TypeOnlyFormWrapper"
        )

        let hosted = TestSetupUtilities.hostRootPlatformView(
            view,
            forceLayout: true,
            exposeContentAccessibility: true
        )
        let rendered = hostedRenderedText(hosted)
        let stillCreating = rendered.contains("Creating form...")
            || rendered.contains("UIActivityIndicatorView")
            || rendered.contains("NSProgressIndicator")
        let showsFailure = rendered.contains(modelName)
            || rendered.contains("IntelligentFormView.creationFailed")
        #expect(
            !stillCreating && showsFailure,
            "Type-only creation failure stayed on the spinner. rendered=\(rendered.prefix(800))"
        )
    }
    #endif
}

private func viewTreeContainsTypeName(_ value: Any, fragment: String, depth: Int = 0) -> Bool {
    if depth > 14 { return false }
    if String(describing: type(of: value)).contains(fragment) {
        return true
    }
    let mirror = Mirror(reflecting: value)
    var count = 0
    for child in mirror.children {
        if count > 80 { break }
        count += 1
        if viewTreeContainsTypeName(child.value, fragment: fragment, depth: depth + 1) {
            return true
        }
    }
    return false
}

@MainActor
private func hostedRenderedText(_ hosted: Any?) -> String {
    #if canImport(UIKit)
    guard let view = hosted as? UIView else { return "" }
    var parts: [String] = []
    let selector = NSSelectorFromString("recursiveDescription")
    if view.responds(to: selector),
       let unmanaged = view.perform(selector),
       let description = unmanaged.takeUnretainedValue() as? String {
        parts.append(description)
    }
    appendUILabelText(view, into: &parts)
    return parts.joined(separator: "\n")
    #elseif canImport(AppKit)
    guard let view = hosted as? NSView else { return "" }
    var parts: [String] = [String(describing: view)]
    appendNSViewText(view, into: &parts)
    return parts.joined(separator: "\n")
    #else
    return ""
    #endif
}

#if canImport(UIKit)
@MainActor
private func appendUILabelText(_ view: UIView, into parts: inout [String]) {
    if let label = view as? UILabel, let text = label.text {
        parts.append(text)
    }
    if let identifier = view.accessibilityIdentifier, !identifier.isEmpty {
        parts.append(identifier)
    }
    for subview in view.subviews {
        appendUILabelText(subview, into: &parts)
    }
}
#endif

#if canImport(AppKit)
@MainActor
private func appendNSViewText(_ view: NSView, into parts: inout [String]) {
    if let field = view as? NSTextField {
        let value = field.stringValue
        if !value.isEmpty {
            parts.append(value)
        }
    }
    let identifier = view.accessibilityIdentifier()
    if !identifier.isEmpty {
        parts.append(identifier)
    }
    // ProgressView hosts an NSProgressIndicator while "Creating form..." is visible (#695).
    if view is NSProgressIndicator {
        parts.append("NSProgressIndicator")
    }
    for subview in view.subviews {
        appendNSViewText(subview, into: &parts)
    }
}
#endif
