//
//  SaturatingIntegerConversion.swift
//  SixLayerFramework
//
//  Non-trapping Double -> integer conversion (#711).
//

import Foundation

extension FixedWidthInteger {
    /// Converts `value` to an integer without ever trapping.
    ///
    /// `Int(_: Double)` and `Int64(_: Double)` trap on NaN, infinity, and finite values
    /// outside the integer range, so one bad measurement can abort the process.
    ///
    /// - NaN has no integer value: returns `nil`.
    /// - Otherwise the value is truncated toward zero (same as `Int(_:)`), and values
    ///   outside the type's range - including +/-infinity - saturate at `min` / `max`.
    init?(saturatingTruncating value: Double) {
        guard !value.isNaN else { return nil }
        if let exact = Self(exactly: value.rounded(.towardZero)) {
            self = exact
        } else {
            self = value < 0 ? Self.min : Self.max
        }
    }
}

extension Double {
    /// The finite number `text` parses to, or `nil` if it is absent, unparsable, NaN, or infinite.
    ///
    /// `Double(String)` accepts "nan" and "inf", which later trap `Int(_:)` conversions and
    /// `ClosedRange` construction. Metadata and stored form text go through this so every
    /// control applies the same rule (#562, #710).
    static func finite(parsing text: String?) -> Double? {
        guard let text, let value = Double(text), value.isFinite else { return nil }
        return value
    }
}
