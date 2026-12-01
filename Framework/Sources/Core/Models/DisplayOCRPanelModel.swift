//
//  DisplayOCRPanelModel.swift
//  SixLayerFramework
//
//  Runtime panel localizer load (#609 / #706). Create ML *training* lives in
//  display-ocr-lab. Apps pass a trained model via `DisplayOCRPanelLocator.coreML`
//  into `OCRContext.panelLocator`.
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
    public static let modelFileName = "PanelLocalizer.mlmodel"
    static let minimumConfidence: Float = 0.3

    private let region: (CGImage) -> CGRect?

    public init(region: @escaping (CGImage) -> CGRect?) {
        self.region = region
    }

    public func panelRegion(in image: CGImage) -> CGRect? {
        region(image)
    }

    /// A located region clamped to the image, or nil when it is not finite or
    /// less than three quarters of it lies inside the frame (#724). A model
    /// region that is mostly off-frame cannot describe where the glyphs were read.
    static func usableRegion(_ region: CGRect, imageWidth: Int, imageHeight: Int) -> CGRect? {
        let values = [region.minX, region.minY, region.width, region.height]
        guard values.allSatisfy(\.isFinite) else { return nil }
        let area = region.width * region.height
        guard area > 0 else { return nil }
        let frame = CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight)
        let inside = region.intersection(frame)
        guard !inside.isNull, inside.width > 0, inside.height > 0 else { return nil }
        guard inside.width * inside.height >= 0.75 * area else { return nil }
        return inside
    }

    /// Load a custom trained panel model for OCR. Pass the result as
    /// `OCRContext.panelLocator`. Returns nil when the file is missing or
    /// is not a Core ML model — the caller then uses the classical finder.
    public static func coreML(modelAt url: URL) -> DisplayOCRPanelLocator? {
        if case .loaded(let locator) = loadCoreML(modelAt: url) { return locator }
        return nil
    }

    /// Same as `coreML(modelAt:)`, but distinguishes a missing file from a
    /// corrupt / non-model file (#724).
    public static func loadCoreML(modelAt url: URL) -> DisplayOCRPanelModelLoadOutcome {
        #if canImport(CoreML) && canImport(Vision) && !os(watchOS)
        // Red stub (#724): every failure is `.missing`, so corrupt files are
        // not distinct yet. Fingerprint/cache still path-only below.
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .failed(.missing)
        }
        guard let model = loadableModel(at: url),
              let visionModel = try? VNCoreMLModel(for: model) else {
            return .failed(.missing)
        }
        return .loaded(DisplayOCRPanelLocator { image in
            region(in: image, model: visionModel)
        })
        #else
        _ = url
        return .failed(.missing)
        #endif
    }

    /// Source fingerprint for the compiled-model cache (#724). Red stub:
    /// constant value so overwrite does not invalidate the cache yet.
    static func sourceFingerprint(at url: URL) -> DisplayOCRModelSourceFingerprint? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return DisplayOCRModelSourceFingerprint(
            modificationTimeNanoseconds: 0,
            fileSize: 0
        )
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
    private static let modelLock = NSLock()
    /// Red stub (#724): still keyed by path alone; fingerprint is ignored.
    nonisolated(unsafe) private static var compiledModelURLs: [String: URL] = [:]
    nonisolated(unsafe) private static var compiledModelFingerprints: [String: DisplayOCRModelSourceFingerprint] = [:]

    private static func loadableModel(at url: URL) -> MLModel? {
        let key = url.standardizedFileURL.path
        let fingerprint = sourceFingerprint(at: url)
        modelLock.lock()
        let cached = compiledModelURLs[key]
        modelLock.unlock()
        if let cached,
           FileManager.default.fileExists(atPath: cached.path),
           let model = try? MLModel(contentsOf: cached) {
            return model
        }
        let compiledURL: URL
        if url.pathExtension == "mlmodelc" {
            compiledURL = url
        } else {
            guard let compiled = try? MLModel.compileModel(at: url) else { return nil }
            compiledURL = compiled
        }
        guard let model = try? MLModel(contentsOf: compiledURL) else { return nil }
        modelLock.lock()
        compiledModelURLs[key] = compiledURL
        if let fingerprint {
            compiledModelFingerprints[key] = fingerprint
        }
        modelLock.unlock()
        return model
    }

    /// Test seam: clear the compiled-model cache (#724).
    static func resetCompiledModelCacheForTesting() {
        modelLock.lock()
        compiledModelURLs.removeAll()
        compiledModelFingerprints.removeAll()
        modelLock.unlock()
    }

    /// Test seam: seed a compiled URL for a source path (#724).
    static func seedCompiledModelCacheForTesting(
        sourcePath: String,
        fingerprint: DisplayOCRModelSourceFingerprint,
        compiledURL: URL
    ) {
        modelLock.lock()
        compiledModelURLs[sourcePath] = compiledURL
        compiledModelFingerprints[sourcePath] = fingerprint
        modelLock.unlock()
    }

    /// Test seam: lookup that should honor the fingerprint (#724). Red stub
    /// ignores fingerprint and returns the path-keyed entry.
    static func cachedCompiledURLForTesting(
        sourcePath: String,
        fingerprint: DisplayOCRModelSourceFingerprint
    ) -> URL? {
        _ = fingerprint
        modelLock.lock()
        let cached = compiledModelURLs[sourcePath]
        modelLock.unlock()
        return cached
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
        return topLeftPixelRect(
            visionBox: visionBox,
            imageWidth: image.width,
            imageHeight: image.height
        )
    }
    #endif
}
