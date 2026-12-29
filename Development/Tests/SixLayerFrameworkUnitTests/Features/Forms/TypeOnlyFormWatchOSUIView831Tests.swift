//
//  TypeOnlyFormWatchOSUIView831Tests.swift
//  SixLayerFrameworkUnitTests
//
//  TypeOnlyFormCreationFailureTests walks a hosted UIView tree. UIView is
//  unavailable on watchOS even though canImport(UIKit) is true (#831).
//

import Foundation
import Testing
@testable import SixLayerFramework

/// Whether `platform` has `UIView`. `canImport(UIKit)` is true on watchOS,
/// but `UIView` is unavailable there (#831).
func typeOnlyFormCreationUIViewIsAvailable(on platform: SixLayerPlatform) -> Bool {
    switch platform {
    case .iOS, .tvOS, .visionOS:
        return true
    case .macOS, .watchOS:
        return false
    }
}

@Suite("Type-only form watchOS UIView compile (#831)")
struct TypeOnlyFormWatchOSUIView831Tests {

    @Test func uiViewTreeAvailabilityFollowsPlatformPolicy() {
        // UIView exists on iOS, tvOS, and visionOS. macOS uses AppKit.
        // watchOS can import UIKit, but UIView is unavailable.
        let rows: [(SixLayerPlatform, Bool)] = [
            (.iOS, true),
            (.macOS, false),
            (.tvOS, true),
            (.visionOS, true),
            (.watchOS, false),
        ]
        for (platform, expected) in rows {
            #expect(
                typeOnlyFormCreationUIViewIsAvailable(on: platform) == expected,
                "\(platform) UIView availability should be \(expected)"
            )
        }
    }

    @Test func currentProcessUsesTheUIViewPolicy() {
        #expect(
            typeOnlyFormCreationUIViewIsAvailable(on: .current)
                == typeOnlyFormCreationUIViewIsAvailableOnCurrentProcess()
        )
    }
}

/// Compile-time UIView availability for the current process. Must match
/// `typeOnlyFormCreationUIViewIsAvailable(on: .current)`.
private func typeOnlyFormCreationUIViewIsAvailableOnCurrentProcess() -> Bool {
    #if canImport(UIKit) && !os(watchOS)
    true
    #else
    false
    #endif
}
