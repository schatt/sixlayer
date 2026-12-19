//
//  DisplayOCRPanelModel.swift
//  SixLayerFramework
//
//  Runtime panel localizer load (#609 / #706). Create ML *training* lives in
//  display-ocr-lab. Load with `DisplayOCRPanelLocator.coreML` and run it as
//  `panelRegionStepSequence` / `coreMLStep` under `OCRProcessingMode.step`
//  (#799). `OCRContext` no longer carries a panel locator.
//

import CoreGraphics
import Foundation

#if canImport(CoreML) && canImport(Vision) && !os(watchOS)
import CoreML
import Vision
#endif

struct DisplayOCRPanelCandidate: Equatable, Sendable {
    var label: String
    var confidence: Float
    var box: CGRect
}

/// Why `coreML(modelAt:)` / `loadCoreML(modelAt:)` rejected a path (#724).
public enum DisplayOCRPanelModelLoadError: Error, Equatable, Sendable {
    case missing
    case corrupt
}

/// Outcome of loading a panel localizer model, with a reason when it fails (#724).
public enum DisplayOCRPanelModelLoadOutcome: Sendable {
    case loaded(DisplayOCRPanelLocator)
    case failed(DisplayOCRPanelModelLoadError)
}

/// Why a locator-backed Core ML step could not produce its declared panel artifact.
public enum DisplayOCRPanelStepError: Error, Equatable, Sendable {
    case panelNotFound
}

/// mtime + size of a model source file. Cache key so a retrain to the same
/// path is not served from a stale compiled model (#724).
struct DisplayOCRModelSourceFingerprint: Equatable, Sendable {
    var modificationTimeNanoseconds: Int64
    var fileSize: Int64
}

/// Supplies a digit-panel rect in top-left pixels. Nil means the caller
/// keeps the classical panel finder.
public struct DisplayOCRPanelLocator: @unchecked Sendable {
    public static let panelLabel = "panel"
    /// Suggested filename for a panel localizer stored by the app.
    /// Use an ML Program package so Core ML can schedule it on the Neural Engine.
    /// A legacy neural-network `.mlmodel` can still be loaded, but it cannot
    /// schedule on the Neural Engine (#807 / #812).
    public static let modelFileName = "PanelLocalizer.mlpackage"
    static let minimumConfidence: Float = 0.3

    private let region: (CGImage) -> CGRect?

    public init(region: @escaping (CGImage) -> CGRect?) {
        self.region = region
    }

    public func panelRegion(in image: CGImage) -> CGRect? {
        region(image)
    }

    /// Runner supply for using this locator in a client-defined Core ML step sequence.
    public var coreMLStepSupply: CoreMLStepSupply {
        let locator = self
        return .runner { input in
            try input.checkCancellation()
            guard let located = locator.panelRegion(in: input.image),
                  let panel = DisplayOCRPanelLocator.usableRegion(
                    located,
                    imageWidth: input.image.width,
                    imageHeight: input.image.height
                  )
            else {
                throw DisplayOCRPanelStepError.panelNotFound
            }
            return .panelRect(
                DisplayOCRNormalizedBox(
                    pixelRect: panel,
                    imageWidth: input.image.width,
                    imageHeight: input.image.height
                )
            )
        }
    }

    /// A panel-slot step backed by this locator.
    public func coreMLStep(id: String, name: String) -> CoreMLStep {
        CoreMLStep(
            id: id,
            name: name,
            supply: coreMLStepSupply,
            outputType: .panelRect,
            outputRole: .decodeSlot(.panelRegion)
        )
    }

    /// One-step `.step` sequence that writes `.panelRegion` with honest provenance.
    /// This is how a trained locator enters OCR after `OCRContext.panelLocator` was removed (#799).
    public func panelRegionStepSequence(
        id: String = "panel",
        name: String = "Locate digit panel",
        whenIncomplete: CoreMLStepIncompleteAction = .fail
    ) -> CoreMLStepSequence {
        CoreMLStepSequence(
            steps: [coreMLStep(id: id, name: name)],
            whenIncomplete: whenIncomplete
        )
    }

    /// Minimum fraction of a region that must lie inside the frame (#724 pixels).
    static let usableRegionMinimumInsideFraction: CGFloat = 0.75
    /// Vision boxes are often a few percent past 1.0 (#755 lab repro ≈59% inside).
    /// Half-inside still clamps; mostly-outside still rejects.
    static let usableVisionBoxMinimumInsideFraction: CGFloat = 0.5

    /// A located region clamped to the image, or nil when it is not finite or
    /// less than three quarters of it lies inside the frame (#724). A model
    /// region that is mostly off-frame cannot describe where the glyphs were read.
    static func usableRegion(_ region: CGRect, imageWidth: Int, imageHeight: Int) -> CGRect? {
        usableRect(
            region,
            in: CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight),
            minimumInsideFraction: usableRegionMinimumInsideFraction
        )
    }

    /// Vision bottom-left normalized box clamped to the unit square, or nil when
    /// it is not finite or less than half of it lies inside (#755). Tiny overhang
    /// past 1.0 clamps; mostly-outside boxes reject.
    static func usableVisionBox(_ box: CGRect) -> CGRect? {
        usableRect(
            box,
            in: CGRect(x: 0, y: 0, width: 1, height: 1),
            minimumInsideFraction: usableVisionBoxMinimumInsideFraction
        )
    }

    /// Shared clamp/reject: intersect with `frame`, keep when enough area remains.
    private static func usableRect(
        _ region: CGRect,
        in frame: CGRect,
        minimumInsideFraction: CGFloat
    ) -> CGRect? {
        let values = [region.minX, region.minY, region.width, region.height]
        guard values.allSatisfy(\.isFinite) else { return nil }
        let area = region.width * region.height
        guard area > 0 else { return nil }
        let inside = region.intersection(frame)
        guard !inside.isNull, inside.width > 0, inside.height > 0 else { return nil }
        guard inside.width * inside.height >= minimumInsideFraction * area else { return nil }
        return inside
    }

    /// Diagnostic seam (#755): chosen Vision-normalized box **before** unit-square
    /// clamp. `@TaskLocal` so parallel tests do not race; lab and tests wrap work
    /// in `$rawVisionBoxHandler.withValue(...)`.
    @TaskLocal public static var rawVisionBoxHandler: (@Sendable (CGRect) -> Void)?

    /// Pixel panel from a chosen Vision box: notify ``rawVisionBoxHandler``, then
    /// clamp and convert (#755).
    public static func pixelRegion(
        fromChosenVisionBox visionBox: CGRect,
        imageWidth: Int,
        imageHeight: Int
    ) -> CGRect? {
        rawVisionBoxHandler?(visionBox)
        guard let usable = usableVisionBox(visionBox) else { return nil }
        return topLeftPixelRect(
            visionBox: usable,
            imageWidth: imageWidth,
            imageHeight: imageHeight
        )
    }

    /// Load a custom trained panel model for OCR. Wrap the result with
    /// ``panelRegionStepSequence(id:name:whenIncomplete:)`` under
    /// ``OCRProcessingMode/step`` (#799). `OCRContext` no longer accepts a
    /// panel locator. Returns nil when the file is missing or is not a
    /// Core ML model — the caller then uses the classical finder.
    /// ``SevenSegmentOCR/decode(cgImage:deskewMaximumDegrees:localizeDigitPanel:panelLocator:concurrencyLimit:attemptDetail:)``
    /// still accepts a locator directly.
    public static func coreML(modelAt url: URL) -> DisplayOCRPanelLocator? {
        if case .loaded(let locator) = loadCoreML(modelAt: url) { return locator }
        return nil
    }

    /// Same as `coreML(modelAt:)`, but distinguishes a missing file from a
    /// corrupt / non-model file (#724).
    public static func loadCoreML(modelAt url: URL) -> DisplayOCRPanelModelLoadOutcome {
        #if canImport(CoreML) && canImport(Vision) && !os(watchOS)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .failed(.missing)
        }
        guard let model = loadableModel(at: url),
              let visionModel = try? VNCoreMLModel(for: model) else {
            return .failed(.corrupt)
        }
        return .loaded(DisplayOCRPanelLocator { image in
            region(in: image, model: visionModel)
        })
        #else
        _ = url
        return FileManager.default.fileExists(atPath: url.path)
            ? .failed(.corrupt)
            : .failed(.missing)
        #endif
    }

    /// mtime + size of the model source. A retrain that overwrites the same
    /// path must not reuse a compiled model from the previous bytes (#724).
    static func sourceFingerprint(at url: URL) -> DisplayOCRModelSourceFingerprint? {
        let path = url.path
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let modification = attrs[.modificationDate] as? Date,
              let sizeNumber = attrs[.size] as? NSNumber
        else { return nil }
        return DisplayOCRModelSourceFingerprint(
            modificationTimeNanoseconds: Int64(modification.timeIntervalSince1970 * 1_000_000_000),
            fileSize: sizeNumber.int64Value
        )
    }

    /// Whether the compiled-model cache may key this source (#724 / Greptile).
    /// Directory packages (`.mlpackage`) can change interior files without
    /// updating the directory's own mtime/size, so they are never cached.
    static func usesCompiledModelCache(forSourceAt url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return false
        }
        return !isDirectory.boolValue
    }

    /// Vision's normalized box is bottom-left. Segment crop uses top-left pixels.
    public static func topLeftPixelRect(
        visionBox: CGRect,
        imageWidth: Int,
        imageHeight: Int
    ) -> CGRect? {
        guard imageWidth > 0, imageHeight > 0 else { return nil }
        let width = visionBox.width * CGFloat(imageWidth)
        let height = visionBox.height * CGFloat(imageHeight)
        guard width > 0, height > 0 else { return nil }
        let x = visionBox.minX * CGFloat(imageWidth)
        let y = (1 - visionBox.maxY) * CGFloat(imageHeight)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// The panel box with the highest confidence at or above ``minimumConfidence``.
    static func chosenVisionBox(from candidates: [DisplayOCRPanelCandidate]) -> CGRect? {
        candidates
            .filter { $0.label == panelLabel && $0.confidence >= minimumConfidence }
            .max { $0.confidence < $1.confidence }?
            .box
    }

    #if canImport(CoreML) && canImport(Vision) && !os(watchOS)
    private struct CompiledModelCacheEntry {
        var fingerprint: DisplayOCRModelSourceFingerprint
        var compiledURL: URL
    }

    private static let modelLock = NSLock()
    nonisolated(unsafe) private static var compiledModelCache: [String: CompiledModelCacheEntry] = [:]

    private static func loadableModel(at url: URL) -> MLModel? {
        let key = url.standardizedFileURL.path
        guard let fingerprint = sourceFingerprint(at: url) else { return nil }
        if usesCompiledModelCache(forSourceAt: url),
           let cached = cachedCompiledURL(sourcePath: key, fingerprint: fingerprint),
           FileManager.default.fileExists(atPath: cached.path),
           let model = try? loadCoreMLModel(at: cached) {
            return model
        }
        let compiledURL: URL
        if url.pathExtension == "mlmodelc" {
            compiledURL = url
        } else {
            guard let compiled = try? MLModel.compileModel(at: url) else { return nil }
            compiledURL = compiled
        }
        guard let model = try? loadCoreMLModel(at: compiledURL) else { return nil }
        if usesCompiledModelCache(forSourceAt: url) {
            storeCompiledURL(compiledURL, sourcePath: key, fingerprint: fingerprint)
        }
        return model
    }

    private static func cachedCompiledURL(
        sourcePath: String,
        fingerprint: DisplayOCRModelSourceFingerprint
    ) -> URL? {
        guard usesCompiledModelCache(forSourceAt: URL(fileURLWithPath: sourcePath)) else {
            return nil
        }
        modelLock.lock()
        defer { modelLock.unlock() }
        guard let entry = compiledModelCache[sourcePath],
              entry.fingerprint == fingerprint
        else { return nil }
        return entry.compiledURL
    }

    private static func storeCompiledURL(
        _ compiledURL: URL,
        sourcePath: String,
        fingerprint: DisplayOCRModelSourceFingerprint
    ) {
        modelLock.lock()
        compiledModelCache[sourcePath] = CompiledModelCacheEntry(
            fingerprint: fingerprint,
            compiledURL: compiledURL
        )
        modelLock.unlock()
    }

    /// Test seam: clear the compiled-model cache (#724).
    static func resetCompiledModelCacheForTesting() {
        modelLock.lock()
        compiledModelCache.removeAll()
        modelLock.unlock()
    }

    /// Test seam: seed a compiled URL for a source path + fingerprint (#724).
    static func seedCompiledModelCacheForTesting(
        sourcePath: String,
        fingerprint: DisplayOCRModelSourceFingerprint,
        compiledURL: URL
    ) {
        storeCompiledURL(compiledURL, sourcePath: sourcePath, fingerprint: fingerprint)
    }

    /// Test seam: lookup honoring the source fingerprint (#724).
    static func cachedCompiledURLForTesting(
        sourcePath: String,
        fingerprint: DisplayOCRModelSourceFingerprint
    ) -> URL? {
        cachedCompiledURL(sourcePath: sourcePath, fingerprint: fingerprint)
    }

    private static func region(in image: CGImage, model: VNCoreMLModel) -> CGRect? {
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .scaleFill
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        let observations = request.results as? [VNRecognizedObjectObservation] ?? []
        let candidates = observations.flatMap { observation in
            observation.labels.map { label in
                DisplayOCRPanelCandidate(
                    label: label.identifier,
                    confidence: label.confidence,
                    box: observation.boundingBox
                )
            }
        }
        guard let visionBox = chosenVisionBox(from: candidates) else { return nil }
        return pixelRegion(
            fromChosenVisionBox: visionBox,
            imageWidth: image.width,
            imageHeight: image.height
        )
    }
    #endif
}
