//
//  CoreMLStepRecipes.swift
//  SixLayerFramework
//
//  Thin recipe builders for common Core ML step sequences (#795).
//

import CoreGraphics
import Foundation

public extension CoreMLStep {
    /// Production `.ssocr` path (localize digit panel + seven-segment decode)
    /// as one runner-backed step for uniform `.step` recipes.
    static func ssocr(
        id: String = "ssocr",
        name: String = "Seven-segment OCR",
        deskewMaximumDegrees: Double = 3,
        panelLocator: DisplayOCRPanelLocator? = nil,
        concurrencyLimit: OCRConcurrencyLimit = .allCores,
        attemptDetail: OCRAttemptDetail = .summary
    ) -> CoreMLStep {
        // Deliberate wrong shape for #795 red: feed-forward with no merge role.
        CoreMLStep(
            id: id,
            name: name,
            supply: .runner { _ in
                .ocrResult(OCRResult(extractedText: "", confidence: 0))
            },
            outputType: .ocrResult,
            outputRole: .feedForward
        )
    }
}

public extension CoreMLStepSequence {
    /// N=1 recipe wrapping the full production `.ssocr` path as one step.
    static func ssocrSingleStep(
        id: String = "ssocr",
        name: String = "Seven-segment OCR",
        deskewMaximumDegrees: Double = 3,
        panelLocator: DisplayOCRPanelLocator? = nil,
        concurrencyLimit: OCRConcurrencyLimit = .allCores,
        attemptDetail: OCRAttemptDetail = .summary,
        whenIncomplete: CoreMLStepIncompleteAction = .fail
    ) -> CoreMLStepSequence {
        // Deliberate empty sequence for #795 red until green implementation.
        CoreMLStepSequence(steps: [], whenIncomplete: whenIncomplete)
    }
}
