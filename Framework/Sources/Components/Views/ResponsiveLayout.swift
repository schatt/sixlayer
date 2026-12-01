import CoreData
import Foundation
import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// Import shared types and platform extensions
@_exported import struct SwiftUI.Color

// Screen size classes - now defined in EnhancedDeviceDetection.swift

// MARK: - Responsive Container

// MARK: - Responsive Grid
public struct ResponsiveGrid<Content: View>: View {
    let columns: [GridItem]
    let spacing: CGFloat
    let content: () -> Content

    init(columns: [GridItem], spacing: CGFloat = 16, @ViewBuilder content: @escaping () -> Content) {
        self.columns = columns
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        LazyVGrid(columns: columns, spacing: spacing) {
            content()
        }
        // Named: LazyVGrid often skips child materialization without layout; anonymous
        // shells yield no observable ID on secondary unit lanes (#395 / #245).
        .automaticCompliance(named: "ResponsiveGrid")
    }
}

// MARK: - Grid Item Data
public struct GridItemData: Identifiable {
    /// Duplicate titles collide in `ForEach` (#475).
    public var id: String { title }
    var title: String
    var subtitle: String
    var icon: String
    var color: Color

    init(title: String, subtitle: String, icon: String, color: Color) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.color = color
    }
}

// MARK: - Responsive Navigation
public struct ResponsiveNavigation<Content: View>: View {
    var content: (Bool) -> Content

    init(@ViewBuilder content: @escaping (Bool) -> Content) {
        self.content = content
    }

    public var body: some View {
        ResponsiveContainer { horizontal, _ in
            content(horizontal)
        }
        .automaticCompliance()
    }
}

// MARK: - Responsive Stack
public struct ResponsiveStack<Content: View>: View {
    var spacing: CGFloat
    var content: () -> Content

    init(spacing: CGFloat = 16, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        ResponsiveContainer { horizontal, _ in
            if horizontal {
                AnyView(platformHStackContainer(spacing: spacing) {
                    content()
                })
            } else {
                AnyView(platformVStackContainer(spacing: spacing) {
                    content()
                })
            }
        }
        .automaticCompliance()
    }
}

// MARK: - Responsive Padding
public struct ResponsivePadding: ViewModifier {
    public func body(content: Content) -> some View {
        content.padding(paddingValue)
            .automaticCompliance(named: "ResponsivePadding")
    }

    private var paddingValue: CGFloat {
        switch SixLayerPlatform.deviceType {
        case .phone:
            return 16
        case .vision:
            return 20
        case .pad:
            return 20
        case .mac:
            return 24
        case .tv:
            return 24
        case .watch:
            return 12
        case .car:
            return 20
        }
    }
}

public extension View {
    func responsivePadding() -> some View {
        modifier(ResponsivePadding())
    }
}

// MARK: - Responsive Layout
public struct ResponsiveLayout {
    /// Upper bound on columns from `gridColumns`, so a tiny `minWidth` or huge width cannot
    /// request an unbounded `GridItem` array (#731).
    static let maximumGridColumns = 24

    static func gridColumns(for width: CGFloat, minWidth: CGFloat = 300) -> [GridItem] {
        // Non-finite or non-positive inputs have no meaningful column count: show one column (#726).
        guard width.isFinite, minWidth.isFinite, minWidth > 0 else {
            return [GridItem(.flexible())]
        }
        let raw = Int(saturatingTruncating: Double(width / minWidth)) ?? 1
        let count = min(maximumGridColumns, max(1, raw))
        return Array(repeating: GridItem(.flexible()), count: count)
    }

    @MainActor
    public static func adaptiveGrid<Content: View>(
        minWidth: CGFloat = 300,
        spacing: CGFloat = 16,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        ResponsiveContainer { horizontal, _ in
            let columns = gridColumns(for: horizontal ? 800 : 400, minWidth: minWidth)
            return ResponsiveGrid(columns: columns, spacing: spacing) {
                content()
            }
        }
        .automaticCompliance()
    }

    @MainActor
    public static func horizontalGrid<Content: View>(
        minWidth: CGFloat = 300,
        spacing: CGFloat = 16,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        ResponsiveContainer { horizontal, _ in
            let columns = gridColumns(for: horizontal ? 1200 : 600, minWidth: minWidth)
            return ResponsiveGrid(columns: columns, spacing: spacing) {
                content()
            }
        }
        .automaticCompliance()
    }

    @MainActor
    public static func verticalGrid<Content: View>(
        minWidth: CGFloat = 300,
        spacing: CGFloat = 16,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        ResponsiveContainer { _, _ in
            let columns = gridColumns(for: 400, minWidth: minWidth)
            return ResponsiveGrid(columns: columns, spacing: spacing) {
                content()
            }
        }
        .automaticCompliance()
    }
}
