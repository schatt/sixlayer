//
//  DisplayOCRLabelHarnessView.swift
//  SixLayerFramework
//
//  Phase A display OCR label harness UI (#609).
//

import SwiftUI
#if !os(tvOS) && !os(watchOS)
import UniformTypeIdentifiers
#endif

/// Interactive harness: load a photo, draw panel/row ROIs, run ``OCRProcessingMode/ssocr``, confirm text, export.
///
/// System file export uses ``fileExporter`` where ``FileDocument`` exists (iOS, macOS, visionOS).
/// tvOS and watchOS deliver the package only through `onExport`.
/// ROI drawing uses ``DragGesture``, which is unavailable on tvOS.
public struct DisplayOCRLabelHarnessView: View {
    public enum DrawMode: String, CaseIterable, Identifiable, Sendable {
        case panel
        case row

        public var id: String { rawValue }

        /// Catalog key (`Panel ROI` / `Row ROI`) for the segmented control.
        public var title: String {
            switch self {
            case .panel: return "Panel ROI"
            case .row: return "Row ROI"
            }
        }
    }

    /// Framework catalog lookup. The key is the English source string.
    /// App bundles may override it; otherwise the framework catalog is used.
    private func localized(_ key: String, _ arguments: [String] = []) -> String {
        InternationalizationService().localizedString(for: key, arguments: arguments)
    }

    private let deskewMaximumDegrees: Double
    private let ocrService: OCRServiceProtocol
    private let onExport: (DisplayOCRLabelPackage) -> Void

    @State private var image: PlatformImage?
    @State private var showPicker = false
    @State private var drawMode: DrawMode = .panel
    @State private var draft = DisplayOCRLabelDraft()
    #if !os(tvOS)
    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?
    #endif
    @State private var isDecoding = false
    @State private var statusMessage: String?
    #if !os(tvOS) && !os(watchOS)
    @State private var exportDocument = DisplayOCRLabelDocument.placeholder
    @State private var showExporter = false
    #endif

    public init(
        deskewMaximumDegrees: Double = 3,
        ocrService: OCRServiceProtocol? = nil,
        onExport: @escaping (DisplayOCRLabelPackage) -> Void = { _ in }
    ) {
        self.deskewMaximumDegrees = deskewMaximumDegrees
        self.ocrService = ocrService ?? OCRServiceFactory.create()
        self.onExport = onExport
    }

    public var body: some View {
        platformVStackContainer(alignment: .leading, spacing: 12) {
            controls
            imageCanvas
            rowEditors
            exportControls
            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .automaticCompliance(named: "DisplayOCRLabelStatus")
            }
        }
        .padding()
        .sheet(isPresented: $showPicker) {
            UnifiedImagePicker { selected in
                resetLabels(keepingImage: selected)
                showPicker = false
            }
        }
        #if !os(tvOS) && !os(watchOS)
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .json,
            defaultFilename: "display-ocr-label"
        ) { result in
            if case .failure(let error) = result {
                statusMessage = error.localizedDescription
            } else {
                statusMessage = localized("Exported label package")
            }
        }
        #endif
        .automaticCompliance(named: "DisplayOCRLabelHarnessView")
    }

    private var controls: some View {
        platformVStackContainer(alignment: .leading, spacing: 8) {
            HStack {
                Button(localized("Load Photo")) { showPicker = true }
                    .automaticCompliance(named: "DisplayOCRLabelLoadPhoto")
                Picker(localized("Draw"), selection: $drawMode) {
                    ForEach(DrawMode.allCases) { mode in
                        Text(localized(mode.title)).tag(mode)
                    }
                }
                #if !os(watchOS)
                .pickerStyle(.segmented)
                #endif
                .automaticCompliance(named: "DisplayOCRLabelDrawMode")
            }
            HStack {
                Button(localized("Decode .ssocr")) {
                    Task { await decodePanel() }
                }
                .disabled(image == nil || draft.panel == nil || isDecoding)
                .automaticCompliance(named: "DisplayOCRLabelDecode")
                Button(localized("Clear ROIs")) {
                    draft.clearROIs()
                    statusMessage = nil
                }
                .disabled(image == nil)
                .automaticCompliance(named: "DisplayOCRLabelClearROIs")
            }
        }
    }

    private var imageCanvas: some View {
        Group {
            if let image {
                GeometryReader { geometry in
                    let containerSize = geometry.size
                    let imageSize = image.size
                    ZStack(alignment: .topLeading) {
                        image.platformImageView()
                            .resizable()
                            .scaledToFit()
                            .frame(width: containerSize.width, height: containerSize.height)
                            .automaticCompliance(named: "DisplayOCRLabelImage")

                        if let panel = draft.panel {
                            roiOverlay(
                                panel,
                                color: .green,
                                imageSize: imageSize,
                                containerSize: containerSize
                            )
                        }
                        ForEach(Array(draft.rows.enumerated()), id: \.offset) { _, row in
                            if let box = row.box {
                                roiOverlay(
                                    box,
                                    color: .orange,
                                    imageSize: imageSize,
                                    containerSize: containerSize
                                )
                            }
                        }
                        #if !os(tvOS)
                        if let dragStart, let dragCurrent {
                            let live = normalizedRect(
                                from: dragStart,
                                to: dragCurrent,
                                imageSize: imageSize,
                                containerSize: containerSize
                            )
                            roiOverlay(
                                live,
                                color: .yellow,
                                imageSize: imageSize,
                                containerSize: containerSize
                            )
                        }
                        #endif
                    }
                    .contentShape(Rectangle())
                    #if !os(tvOS)
                    .gesture(dragGesture(imageSize: imageSize, containerSize: containerSize))
                    #endif
                }
                .frame(minHeight: 240)
                .aspectRatio(max(image.size.width, 1) / max(image.size.height, 1), contentMode: .fit)
            } else {
                Text(localized("Load a display photo to begin labeling."))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 180)
                    .automaticCompliance(named: "DisplayOCRLabelEmpty")
            }
        }
    }

    private var rowEditors: some View {
        Group {
            if !draft.rows.isEmpty {
                platformVStackContainer(alignment: .leading, spacing: 8) {
                    Text(localized("Confirmed rows"))
                        .font(.headline)
                    ForEach(Array(draft.rows.indices), id: \.self) { index in
                        TextField(localized("Row %@", [String(index + 1)]), text: binding(forRow: index))
                            .automaticCompliance(named: "DisplayOCRLabelRowText\(index)")
                    }
                }
            }
        }
    }

    private var exportControls: some View {
        Button(localized("Export Label Package")) {
            exportCurrentPackage()
        }
        .disabled(image == nil || draft.panel == nil || draft.rows.isEmpty)
        .automaticCompliance(named: "DisplayOCRLabelExport")
    }

    private func roiOverlay(
        _ normalized: CGRect,
        color: Color,
        imageSize: CGSize,
        containerSize: CGSize
    ) -> some View {
        let displayRect = OCRBoundingBoxLayout.visionNormalizedToContainer(
            normalized,
            imageSize: imageSize,
            containerSize: containerSize
        )
        return Rectangle()
            .stroke(color, lineWidth: 2)
            .background(Rectangle().fill(color.opacity(0.12)))
            .frame(width: max(displayRect.width, 0), height: max(displayRect.height, 0))
            .offset(x: displayRect.origin.x, y: displayRect.origin.y)
            .allowsHitTesting(false)
    }

    #if !os(tvOS)
    private func dragGesture(imageSize: CGSize, containerSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if dragStart == nil {
                    dragStart = value.startLocation
                }
                dragCurrent = value.location
            }
            .onEnded { value in
                let start = dragStart ?? value.startLocation
                let end = value.location
                let normalized = normalizedRect(
                    from: start,
                    to: end,
                    imageSize: imageSize,
                    containerSize: containerSize
                )
                commitROI(normalized)
                dragStart = nil
                dragCurrent = nil
            }
    }

    private func normalizedRect(
        from start: CGPoint,
        to end: CGPoint,
        imageSize: CGSize,
        containerSize: CGSize
    ) -> CGRect {
        let containerRect = CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
        return OCRBoundingBoxLayout.containerRectToVisionNormalized(
            containerRect,
            imageSize: imageSize,
            containerSize: containerSize
        )
    }

    private func commitROI(_ normalized: CGRect) {
        guard let clipped = DisplayOCRLabelHarness.clampedToImage(normalized),
              clipped.width > 0.002, clipped.height > 0.002 else { return }
        switch drawMode {
        case .panel:
            draft.setPanel(clipped)
            statusMessage = localized("Panel ROI set")
        case .row:
            draft.addRowBox(clipped)
            statusMessage = localized("Row ROI added (%@)", [String(draft.rows.count)])
        }
    }
    #endif

    @MainActor
    private func decodePanel() async {
        guard let image, let panel = draft.panel else { return }
        isDecoding = true
        defer { isDecoding = false }
        let requestGeneration = draft.generation
        do {
            let result = try await DisplayOCRLabelHarness.decode(
                image: image,
                panelNormalizedRect: panel,
                deskewMaximumDegrees: deskewMaximumDegrees,
                service: ocrService
            )
            statusMessage = draft.applySuggestions(
                DisplayOCRLabelHarness.rowTexts(from: result),
                requestGeneration: requestGeneration
            ) ?? localized("Discarded OCR result: labels changed while decoding")
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func exportCurrentPackage() {
        guard let image, let panel = draft.panel else { return }
        let rows: [(boundingBox: CGRect?, confirmedText: String)] = draft.rows.map {
            (boundingBox: $0.box, confirmedText: $0.text)
        }
        guard let package = DisplayOCRLabelHarness.makePackage(
            image: image,
            panelNormalizedRect: panel,
            rows: rows,
            deskewMaximumDegrees: deskewMaximumDegrees
        ) else {
            statusMessage = localized("Could not encode image PNG")
            return
        }
        onExport(package)
        #if !os(tvOS) && !os(watchOS)
        exportDocument = DisplayOCRLabelDocument(package: package)
        showExporter = true
        statusMessage = localized("Ready to export")
        #else
        statusMessage = localized("Exported label package")
        #endif
    }

    private func resetLabels(keepingImage newImage: PlatformImage) {
        image = newImage
        // clearROIs bumps the generation, so a decode still running for the previous photo is discarded.
        draft.clearROIs()
        statusMessage = localized("Photo loaded")
    }

    private func binding(forRow index: Int) -> Binding<String> {
        Binding(
            get: { draft.rows.indices.contains(index) ? draft.rows[index].text : "" },
            set: { draft.setText($0, at: index) }
        )
    }
}

#if !os(tvOS) && !os(watchOS)
/// FileDocument wrapper so ``fileExporter`` can write the JSON package.
/// Unavailable on tvOS and watchOS, where ``FileDocument`` does not exist.
public struct DisplayOCRLabelDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.json] }

    public var package: DisplayOCRLabelPackage

    public static var placeholder: DisplayOCRLabelDocument {
        DisplayOCRLabelDocument(
            package: DisplayOCRLabelPackage(
                imagePNGData: Data(),
                panelBoundingBox: DisplayOCRLabelRect(x: 0, y: 0, width: 1, height: 1),
                rows: []
            )
        )
    }

    public init(package: DisplayOCRLabelPackage) {
        self.package = package
    }

    public init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.package = try DisplayOCRLabelPackage.decode(from: data)
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = try package.encodedJSON()
        return .init(regularFileWithContents: data)
    }
}
#endif
