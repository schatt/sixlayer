//
//  CoreMLStepRecipeBuilders.swift
//  SixLayerFramework
//
//  Thin, inspectable CoreML step-sequence factories (#790).
//  Stubbed deliberately wrong for red; green implementation follows.
//

import CoreGraphics
import Foundation

extension CoreMLStepSequence {
    /// N=1 full-OCR recipe. Caller owns the supply (URL / model / runner).
    public static func singleStep(
        id: String = "full-read",
        name: String = "Full OCR",
        supply: CoreMLStepSupply,
        kind: CoreMLStepKindID? = .fullOCR,
        outputType: CoreMLArtifactTypeID = .ocrResult,
        outputRole: CoreMLStepOutputRole = .ocrResultMerge,
        whenIncomplete: CoreMLStepIncompleteAction = .fail
    ) -> CoreMLStepSequence {
        // Deliberate stub: empty sequence so structure assertions fail at runtime.
        _ = (id, name, supply, kind, outputType, outputRole, whenIncomplete)
        return CoreMLStepSequence(steps: [], whenIncomplete: whenIncomplete)
    }

    /// Panel → read (+ optional extras) Display OCR recipe from client supplies.
    public static func displayOCR(
        panel: CoreMLStep,
        readID: String = "read",
        readName: String = "Read panel",
        readSupply: CoreMLStepSupply,
        readKind: CoreMLStepKindID? = .text,
        readOutputType: CoreMLArtifactTypeID = .ocrText,
        readOutputRole: CoreMLStepOutputRole = .decodeSlot(.segmentText),
        additionalSteps: [CoreMLStep] = [],
        whenIncomplete: CoreMLStepIncompleteAction = .fail
    ) -> CoreMLStepSequence {
        _ = (panel, readID, readName, readSupply, readKind, readOutputType, readOutputRole, additionalSteps)
        return CoreMLStepSequence(steps: [], whenIncomplete: whenIncomplete)
    }

    /// Visible ssocr-as-steps recipe (panel locate + crop decode). Structure stays public.
    public static func ssocrAsSteps(
        panelID: String = "panel",
        panelName: String = "Locate digit panel",
        readID: String = "read",
        readName: String = "Read seven-segment digits",
        panelLocator: DisplayOCRPanelLocator,
        decode: @escaping @Sendable (CGImage) async throws -> OCRResult,
        whenIncomplete: CoreMLStepIncompleteAction = .fail
    ) -> CoreMLStepSequence {
        _ = (panelID, panelName, readID, readName, panelLocator, decode)
        return CoreMLStepSequence(steps: [], whenIncomplete: whenIncomplete)
    }
}
