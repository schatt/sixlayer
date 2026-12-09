//
//  CoreMLStepRecipeBuilders.swift
//  SixLayerFramework
//
//  Thin, inspectable CoreML step-sequence factories (#790).
//  Returned sequences expose public `.steps` so clients keep editable structure.
//  Callers own model supplies/URLs; factories never invent client filenames.
//

import CoreGraphics
import Foundation

/// Failures raised by thin recipe builders when a panel crop cannot be prepared.
public enum CoreMLStepRecipeError: Error, Equatable, Sendable {
    case panelArtifactMissing(stepID: String)
    case panelCropFailed
}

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
        CoreMLStepSequence(
            steps: [
                CoreMLStep(
                    id: id,
                    name: name,
                    supply: supply,
                    kind: kind,
                    outputType: outputType,
                    outputRole: outputRole
                )
            ],
            whenIncomplete: whenIncomplete
        )
    }

    /// Panel → read (+ optional extras) Display OCR recipe from client supplies.
    /// The returned `.steps` array is fully inspectable and rebuildable.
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
        let read = CoreMLStep(
            id: readID,
            name: readName,
            supply: readSupply,
            kind: readKind,
            outputType: readOutputType,
            inputs: [CoreMLStepInputReference(panel.id, type: .panelRect)],
            outputRole: readOutputRole
        )
        return CoreMLStepSequence(
            steps: [panel, read] + additionalSteps,
            whenIncomplete: whenIncomplete
        )
    }

    /// Visible ssocr-as-steps recipe (panel locate + crop decode).
    /// Pass `decode` for a client/test reader; omit it to use `SevenSegmentOCR.decode`.
    public static func ssocrAsSteps(
        panelID: String = "panel",
        panelName: String = "Locate digit panel",
        readID: String = "read",
        readName: String = "Read seven-segment digits",
        panelLocator: DisplayOCRPanelLocator,
        decode: (@Sendable (CGImage) async throws -> OCRResult)? = nil,
        deskewMaximumDegrees: Double = 3,
        whenIncomplete: CoreMLStepIncompleteAction = .fail
    ) -> CoreMLStepSequence {
        let panel = panelLocator.coreMLStep(id: panelID, name: panelName)
        let reader = decode
        let readSupply = CoreMLStepSupply.runner { input in
            try input.checkCancellation()
            guard case .panelRect(let panel)? = input.artifacts[panelID] else {
                throw CoreMLStepRecipeError.panelArtifactMissing(stepID: panelID)
            }
            let cropRect = CGRect(
                x: CGFloat(panel.x) * CGFloat(input.image.width),
                y: CGFloat(panel.y) * CGFloat(input.image.height),
                width: CGFloat(panel.width) * CGFloat(input.image.width),
                height: CGFloat(panel.height) * CGFloat(input.image.height)
            ).integral
            guard let crop = input.image.cropping(to: cropRect) else {
                throw CoreMLStepRecipeError.panelCropFailed
            }
            try input.checkCancellation()
            if let reader {
                return .ocrResult(try await reader(crop))
            }
            return .ocrResult(
                await SevenSegmentOCR.decode(
                    cgImage: crop,
                    deskewMaximumDegrees: deskewMaximumDegrees
                )
            )
        }
        return displayOCR(
            panel: panel,
            readID: readID,
            readName: readName,
            readSupply: readSupply,
            readKind: nil,
            readOutputType: .ocrResult,
            readOutputRole: .ocrResultMerge,
            whenIncomplete: whenIncomplete
        )
    }
}
