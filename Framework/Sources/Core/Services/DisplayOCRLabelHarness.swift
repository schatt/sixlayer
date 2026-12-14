//
//  DisplayOCRLabelHarness.swift
//  SixLayerFramework
//
//  Non-UI helpers for display OCR label harness Phase A (#609).
//

import CoreGraphics
import Foundation
#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
import UIKit
#endif

/// Crops a panel ROI and runs ``OCRProcessingMode/ssocr`` for the label harness.
public enum DisplayOCRLabelHarness {

    /// Upright, scale-1 copy whose `size` is the pixel grid the crop math uses.
    /// UIKit: `UIImage.size` is points and orientation-aware, while `CGImage.cropping(to:)`
    /// takes raw pixels in unrotated bitmap space. Redrawing resolves both mismatches.
    /// AppKit: `NSImage` drawing is point-based, so the image passes through unchanged.
    public static func uprightPixelImage(_ image: PlatformImage) -> PlatformImage {
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        let uiImage = image.uiImage
        let target = CGSize(
            width: uiImage.size.width * uiImage.scale,
            height: uiImage.size.height * uiImage.scale
        )
        guard target.width > 0, target.height > 0 else { return image }
        UIGraphicsBeginImageContextWithOptions(target, false, 1)
        defer { UIGraphicsEndImageContext() }
        uiImage.draw(in: CGRect(origin: .zero, size: target))
        guard let redrawn = UIGraphicsGetImageFromCurrentImageContext() else { return image }
        return PlatformImage(uiImage: redrawn)
        #else
        return image
        #endif
    }

    public static func makeContext(deskewMaximumDegrees: Double = 3) -> OCRContext {
        OCRContext(
            processingMode: .ssocr,
            segmentDeskewMaximumDegrees: deskewMaximumDegrees
        )
    }

    public static func makeStrategy() -> OCRStrategy {
        OCRStrategy(
            supportedTextTypes: [.number],
            supportedLanguages: [.english],
            processingMode: .ssocr
        )
    }

    public static func pixelCropRect(
        panelNormalizedRect: CGRect,
        imageSize: CGSize
    ) -> CGRect {
        OCRBoundingBoxLayout.visionNormalizedToImagePixels(
            panelNormalizedRect,
            imageSize: imageSize
        )
    }

    public static func decode(
        image: PlatformImage,
        panelNormalizedRect: CGRect,
        deskewMaximumDegrees: Double = 3,
        service: OCRServiceProtocol
    ) async throws -> OCRResult {
        let upright = uprightPixelImage(image)
        let cropRect = pixelCropRect(
            panelNormalizedRect: panelNormalizedRect,
            imageSize: upright.size
        )
        let cropped = upright.cropped(to: cropRect)
        let context = makeContext(deskewMaximumDegrees: deskewMaximumDegrees)
        let strategy = makeStrategy()
        return try await service.processImage(cropped, context: context, strategy: strategy)
    }

    /// Clips a Vision-normalized ROI to the image. Drags that start or end in the blank
    /// canvas around an aspect-fit image would otherwise export coordinates outside 0...1.
    /// - Returns: the clipped rect, or nil when nothing of it lies on the image.
    public static func clampedToImage(_ normalized: CGRect) -> CGRect? {
        let clipped = normalized.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else { return nil }
        return clipped
    }

    public static func rowTexts(from result: OCRResult) -> [String] {
        result.extractedText
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    public static func makePackage(
        image: PlatformImage,
        panelNormalizedRect: CGRect,
        rows: [(boundingBox: CGRect?, confirmedText: String)],
        deskewMaximumDegrees: Double?
    ) -> DisplayOCRLabelPackage? {
        guard let png = image.exportPNG() else { return nil }
        let labeledRows = rows.map { row in
            DisplayOCRLabeledRow(
                boundingBox: row.boundingBox.map(DisplayOCRLabelRect.init),
                confirmedText: row.confirmedText
            )
        }
        return DisplayOCRLabelPackage(
            imagePNGData: png,
            panelBoundingBox: DisplayOCRLabelRect(panelNormalizedRect),
            rows: labeledRows,
            segmentDeskewMaximumDegrees: deskewMaximumDegrees
        )
    }
}

/// Editable label state for the harness. Drawn boxes and typed text live in one row,
/// so export pairs them by construction. OCR output is applied as suggestions only.
/// Any change to photo, panel, or rows bumps `generation`, which invalidates in-flight OCR.
public struct DisplayOCRLabelDraft: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public var box: CGRect?
        public var text: String

        public init(box: CGRect?, text: String = "") {
            self.box = box
            self.text = text
        }
    }

    public private(set) var generation: Int = 0
    public private(set) var panel: CGRect?
    public private(set) var rows: [Row] = []

    public init() {}

    public mutating func setPanel(_ rect: CGRect) {
        panel = rect
        generation &+= 1
    }

    public mutating func addRowBox(_ rect: CGRect) {
        rows.append(Row(box: rect))
        generation &+= 1
    }

    public mutating func setText(_ text: String, at index: Int) {
        guard rows.indices.contains(index) else { return }
        rows[index].text = text
    }

    public mutating func clearROIs() {
        panel = nil
        rows = []
        generation &+= 1
    }

    /// Applies OCR rows (top to bottom) as suggestions.
    /// - Parameter locale: Catalog locale for the status notice. Defaults to the current locale.
    ///   Ignored until the notice lookup uses it (#803).
    /// - Returns: a status notice, or nil when the request is stale and was discarded.
    /// - Pairing: OCR row `i` goes to the `i`-th drawn box from the top. This is only
    ///   reliable when OCR finds every drawn row, so a count mismatch is reported.
    /// - Never removes boxes or user text. Only empty rows receive suggestions.
    public mutating func applySuggestions(
        _ texts: [String],
        requestGeneration: Int,
        locale: Locale = .current
    ) -> String? {
        _ = locale
        return applySuggestions(texts, requestGeneration: requestGeneration) { key, arguments in
            InternationalizationService().localizedString(for: key, arguments: arguments)
        }
    }

    /// Fills empty rows from OCR text and returns a catalog status string (#803).
    /// `localize` receives the catalog key and its format arguments (rows, then boxes).
    mutating func applySuggestions(
        _ texts: [String],
        requestGeneration: Int,
        localize: (_ key: String, _ arguments: [String]) -> String
    ) -> String? {
        guard requestGeneration == generation else { return nil }

        let boxedIndices = rows.indices
            .filter { rows[$0].box != nil }
            .sorted { (rows[$0].box?.midY ?? 0) > (rows[$1].box?.midY ?? 0) }

        for (position, index) in boxedIndices.enumerated() where position < texts.count {
            if rows[index].text.isEmpty {
                rows[index].text = texts[position]
            }
        }
        // OCR rows beyond the drawn boxes reuse the existing box-less rows by position, so
        // re-decoding the same panel does not duplicate them. Only empty rows are filled.
        let boxlessIndices = rows.indices.filter { rows[$0].box == nil }
        for (position, text) in texts.dropFirst(boxedIndices.count).enumerated() {
            if position < boxlessIndices.count {
                let index = boxlessIndices[position]
                if rows[index].text.isEmpty {
                    rows[index].text = text
                }
            } else {
                rows.append(Row(box: nil, text: text))
            }
        }

        if texts.isEmpty {
            return localize("Decode returned no rows; boxes and text kept", [])
        }
        if texts.count != boxedIndices.count {
            return localize(
                "OCR found %@ row(s) for %@ box(es); check pairing",
                [String(texts.count), String(boxedIndices.count)]
            )
        }
        return localize("Decoded %@ row(s)", [String(texts.count)])
    }
}
