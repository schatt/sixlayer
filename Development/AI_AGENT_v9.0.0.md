# AI Agent Guide - SixLayer Framework v9.0.0

**Version**: v9.0.0
**Release Date**: December 15, 2026
**Release type**: Major (on v8.8.2)
**Primary themes**: `OCRProcessingMode.step`, removal of `OCRContext.panelLocator`, OCR attempt ledger

## 🎯 What's in v9.0.0

- **OCR mode:** `OCRProcessingMode.step` runs a client-owned `CoreMLStepSequence` (#773, #785–#788). Other modes ignore `stepSequence`.
- **Breaking:** `OCRContext.panelLocator` and its initializer parameter are removed (#799). Use `panelRegionStepSequence` or `SevenSegmentOCR.decode(panelLocator:)`.
- **Results:** `OCRResult.attempts` is the ledger (#756, #771, #769). `OCRResult.filtered(by:)` is gone. `OCRFieldSegment.confidence` is required. `fieldSegments` names the segment behind a seven-segment field (#720) and Vision structured extraction keeps them (#800).
- **Hints:** production search is bundle-only unless the caller passes `searchDirectories` (#715). `OCRService.init(hintsLoader:)` accepts an injected loader (#714).
- **Export:** `ExportActionOptions` is `showsShare` and `showsPrint` only (#509).
- **Price panels:** `SevenSegmentOCR.digitPanelRegions(in:)` lists the sale panel plus one-line sealed prices, top to bottom (#708). `decode(localizeDigitPanel:)` still reads only the sale panel.

## Agent notes

1. Do **not** pass `panelLocator:` to `OCRContext`. That parameter does not exist. Put the locator on a `.step` sequence or on `SevenSegmentOCR.decode`.
2. Do **not** assume `.ssocr` still consults a context locator. `OCRService` does not forward one.
3. Do **not** revive `OCRResult.filtered(by:)` or a default `OCRFieldSegment` confidence of `1.0`.
4. Do **not** read hints from `~/Documents/Hints` unless the app passed that directory. The default is the bundle.
5. Do **not** name `showsCopyPath`. It was removed.
6. Recipe execution is sequential. Parallel and branching graphs were evaluated and not built (#794).
7. Hosts without Core ML fail closed with `CoreMLStepSequenceError.coreMLUnavailable` (#793). Do not stub a successful model run.
8. watchOS movie-frame extraction throws `LivePhotoFrameError.extractionUnavailable` for a positive count (#805). tvOS has no `DisplayOCRLabelDocument` (#804).
9. For a one-line price beside the sale, call `digitPanelRegions(in:)` and decode the other rects (#708). Do not expect `decode(localizeDigitPanel:)` to return that price. The 4284×5712 lab frame and a price wider than the tile overlap are follow-ups #808 and #810, not this tag.

## References

- [RELEASE_v9.0.0.md](RELEASE_v9.0.0.md)
- [AI_AGENT_v8.8.0.md](AI_AGENT_v8.8.0.md) — prior minor baseline
- [AI_AGENT.md](AI_AGENT.md) — version index
- [Framework/docs/CoreMLStepSequenceGuide.md](../Framework/docs/CoreMLStepSequenceGuide.md)
