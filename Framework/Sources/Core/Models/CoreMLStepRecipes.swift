//
//  CoreMLStepRecipes.swift
//  SixLayerFramework
//
//  Thin recipe builders for common Core ML step sequences (#795).
//

import Foundation

public extension CoreMLStep {
    /// Production `.ssocr` path (localize digit panel + seven-segment decode)
    /// as one runner-backed step for uniform `.step` recipes.
    ///
    /// Matches ``OCRService``'s `.ssocr` call site on localize, deskew,
    /// concurrency, and attempt detail. ``OCRService`` does not pass a panel
    /// locator (#799). This recipe still accepts one so a `.step` matrix can
    /// inject a trained localizer into the same decode primitive.
    /// Sequence-level `result.attempts` still records `step:<id>` only; peer
    /// `.ssocr` keeps the full inner ladder when that fidelity matters.
    static func ssocr(
        id: String = "ssocr",
        name: String = "Seven-segment OCR",
        deskewMaximumDegrees: Double = 3,
        panelLocator: DisplayOCRPanelLocator? = nil,
        concurrencyLimit: OCRConcurrencyLimit = .allCores,
        attemptDetail: OCRAttemptDetail = .summary
    ) -> CoreMLStep {
        CoreMLStep(
            id: id,
            name: name,
            supply: .runner { input in
                try input.checkCancellation()
                return .ocrResult(
                    await SevenSegmentOCR.decode(
                        cgImage: input.image,
                        deskewMaximumDegrees: deskewMaximumDegrees,
                        localizeDigitPanel: true,
                        panelLocator: panelLocator,
                        concurrencyLimit: concurrencyLimit,
                        attemptDetail: attemptDetail
                    )
                )
            },
            outputType: .ocrResult,
            outputRole: .ocrResultMerge
        )
    }
}

public extension CoreMLStepSequence {
    /// N=1 recipe wrapping the full production `.ssocr` path as one step.
    ///
    /// Use for comparison matrices that need a uniform `.step` attempt id while
    /// still running the same localize+decode path as peer `.ssocr`. Prefer the
    /// documented two-step panel → read recipe when swapping only one stage.
    static func ssocrSingleStep(
        id: String = "ssocr",
        name: String = "Seven-segment OCR",
        deskewMaximumDegrees: Double = 3,
        panelLocator: DisplayOCRPanelLocator? = nil,
        concurrencyLimit: OCRConcurrencyLimit = .allCores,
        attemptDetail: OCRAttemptDetail = .summary,
        whenIncomplete: CoreMLStepIncompleteAction = .fail
    ) -> CoreMLStepSequence {
        CoreMLStepSequence(
            steps: [
                .ssocr(
                    id: id,
                    name: name,
                    deskewMaximumDegrees: deskewMaximumDegrees,
                    panelLocator: panelLocator,
                    concurrencyLimit: concurrencyLimit,
                    attemptDetail: attemptDetail
                )
            ],
            whenIncomplete: whenIncomplete
        )
    }
}
