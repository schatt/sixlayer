# SixLayer Framework v9.0.0 Release Documentation

**Release Date**: December 15, 2026
**Release Type**: Major
**Previous Release**: v8.8.2
**Status**: Prepared (docs); tagging is the `--release` gate

---

## 🎯 Release Summary

v9.0.0 is a **major** release. The public OCR seam moves from a context-owned panel locator to `OCRProcessingMode.step`: clients supply a `CoreMLStepSequence`, and `OCRContext.panelLocator` is gone. The same tag records the OCR attempt ledger, field-segment binding, cancellation on seven-segment decode, numeric trap fixes, hints-search injection, secondary-platform compile fixes, and `digitPanelRegions(in:)` for a one-line price beside the sale panel (#708).

`digitPanelRegions(in:)` landed after the 2026-12-14 unit-test stamp at `fc724c27c0c29377d37fe380dd882101af23357b`. `Development/scripts/release-process.sh` runs the macOS and iOS unit suites again before it tags.

---

## ⚠️ Breaking changes

Call sites that still compile against v8.8.2 need the migrations below. Behavior that only changed for non-finite numbers is listed with the bug fixes, not here.

### `OCRContext.panelLocator` is removed (#799, #791, #780)

`OCRContext` no longer stores a panel locator, no longer accepts `panelLocator:` on its initializer, and `OCRService` no longer forwards a context locator into `.ssocr`. Issue #791 first deprecated that field and added `panelRegionStepSequence` so a trained locator could enter OCR as an ordinary `.step` slot with `step:panel` provenance. Issue #780 is the same deprecation decision, tracked earlier in the milestone. Issue #799 then deleted the shim.

Before:

```swift
var context = OCRContext(processingMode: .ssocr, panelLocator: locator)
```

After:

```swift
var context = OCRContext(
    processingMode: .step,
    stepSequence: panelRegionStepSequence(panelLocator: locator)
)
```

`SevenSegmentOCR.decode(panelLocator:)` and the step-recipe `panelLocator` parameters stay. Pass the locator into the decode primitive or into a step recipe, not into `OCRContext`. display-ocr-lab still constructs the old initializer; that consumer update is display-ocr-lab#129, not this tag.

### Hints no longer load from `~/Documents/Hints` by default (#715)

`FileBasedDataHintsLoader` is stateless. The production default search is the bundle only. An app that still wants the Documents folder passes that directory in `searchDirectories`. Tests no longer write `TestModel_*.hints` into the user Documents folder. This is a behavior change for any consumer that relied on the old Documents fallback. CarManager is the in-tree consumer that was called out when the change landed.

### `ExportActionOptions.showsCopyPath` is removed (#509)

The flag was stored and never read. `ExportActionOptions` is now `showsShare` and `showsPrint` only. A call site that names `showsCopyPath` does not compile. `.init()`, `showsShare`, and `showsPrint` are unchanged. Share remains `UIActivityViewController` on iOS and `NSSharingServicePicker` on macOS. There is no copy-path clipboard action in this tag.

### `OCRResult.filtered(by:)` is removed (#771)

The confidence filter that returned a new result and cleared `fieldSegments` is gone. Hosts that need a subset of attempts read `OCRResult.attempts` and apply their own threshold. Rows are always emitted; `OCRContext.attemptDetail` only controls how heavy each row is.

### `OCRFieldSegment.confidence` has no default (#756)

The initializer is `init(text:boundingBox:confidence:)`. Confidence is required. A missing argument used to look like certainty (`1.0`). Callers that built a segment without a score must pass the score they actually have.

---

## 🆕 Core ML step OCR (#773)

Epic #773 adds `OCRProcessingMode.step` as a flat peer of `.ssocr` and `.fast` / `.standard` / `.accurate` / `.neural`. The client owns a `CoreMLStepSequence`. `OCRService` runs that sequence when the mode is `.step` and ignores `stepSequence` on every other mode. Array order is canonical. A later slot write wins. Incomplete fills record `fill:<mode>` attempts. Docs: `Framework/docs/CoreMLStepSequenceGuide.md`.

The milestone tracked this work twice. #774, #775, #776, and #777 are the earlier children (closed 2026-12-06). #785, #786, #787, and #788 are the children the epic final record names as landed. The API below is the landed one, not two stacks.

- **#785 / #774** — `OCRProcessingMode.step`, `OCRContext.stepSequence`, `CoreMLStepSequence` / `CoreMLStep`, supplies, kinds, typed inputs, decode slots, and cancellation between steps. URL, in-memory `MLModel`, and runner supplies normalize to one internal runner path. Honest provenance uses `step:<id>`.
- **#786 / #775** — `DisplayOCRPanelLocator.coreMLStep` and `coreMLStepSupply` so a trained panel model is a step supply, not a side channel on the context.
- **#787 / #776** — Step kinds and typed inter-step I/O. Output roles and artifact types are checked before a model load, and a runtime artifact must match `step.outputType`.
- **#788 / #777** — Full Display OCR recipes compared through the same sequence runtime, including N=1 and multi-slot recipes. `OCRResult.stepArtifacts` and `OCRResult.stepSlotProvenance` expose what each slot wrote.

Follow-ups that closed after the epic, again with an earlier tracker of the same title:

- **#789 / #778** — Clients register model adapters. `CoreMLStepModelAdapterRegistry` (`.shared`, `register` / `unregister` / `isRegistered` / `outputType(for:)` / `reset()`), `CoreMLStepLoadedModel`, and `CoreMLStepModelAdapterRegistryError` (`reservedBuiltInKind`, `kindAlreadyRegistered`, `kindNotRegistered`). Built-in kinds cannot be replaced.
- **#790 / #779** — Framework recipe builders in `CoreMLStepRecipeBuilders.swift`: `CoreMLStepSequence.singleStep`, `displayOCR`, and `ssocrAsSteps`.
- **#792 / #781** — Shared Codable recipe schema version 1: `CoreMLSharedRecipeManifest`, `CoreMLSharedRecipeStep`, and `CoreMLSharedRecipeSchema` encode/decode. `makeSequence(from:recipeBaseDirectory:)` builds a `CoreMLStepSequence`. Unsupported schema versions, unknown kinds, absolute or `..` paths, and `fillFromMode: .step` fail closed. Same-version migrate is a no-op. A missing cross-version migrator fails closed.
- **#793 / #782** — Hosts without Core ML. `CoreMLStepHostCapability.supportsModelExecution` / `requiresModelExecution` and `CoreMLStepSequenceError.coreMLUnavailable`. URL and model supplies call `requireModelExecution(stepID:)` during normalize.
- **#794 / #783** — Parallel and branching graphs were evaluated and not built. Production execution stays the sequential `for` loop. The guide section is “Execution model (evaluated #794)”.
- **#795 / #784** — One seven-segment decode as a single step: `CoreMLStep.ssocr(id:name:panelLocator:deskew:concurrency:attemptDetail:)` and `CoreMLStepSequence.ssocrSingleStep(...)` in `CoreMLStepRecipes.swift`.
- **#797 / #796** — When `whenIncomplete: .fillFromMode(...)` writes structured fields, `stepSlotProvenance[.structuredFields]` is set (`CoreMLStepSlot.structuredFields`). Built-in model crops use `preferredPanelInputID` (`"panel"`, otherwise the lexicographically first `.panelRect`) instead of whichever panel rect appeared first. #796 described the gap; #797 is the change that landed.

---

## 🆕 OCR results, attempts, and pump reads

- **#756** — `OCRResult` keeps scalar `confidence` and `processingTime`, and adds an attempt breakdown so one number is not asked to mean “no text”, “cancelled”, and “low score” at once. Created fields use `OCRConfidenceComposition.product` (confidence of Y is the product of its dependencies). Decimal correction multiplies the bound field by `adjustedFieldMultiplier` (0.85). Seven-segment producers fill the breakdown, including `inputFailed`.
- **#771** — The breakdown is the attempt ledger. Async decode and `OCRAttemptRunner` emit rows for dual-pass, deskew probes, mask/flat/lattice, locate, frame search, the chosen strategy, and multi-frame `frame:N`. Hierarchy is encoded in `id` (`kind:param` plus `/`). At most one `chosen` row per sibling level. Losers are still filled. No pass means no row. `OCRContext.attemptDetail` and `concurrencyLimit` are the public knobs. Nested multi-frame dual-pass uses `.cores(1)` so frame fan-out owns the concurrency budget.
- **#769** — Vision producers fill `OCRResult.attempts`: `OCRService` and the safety-wrapper Vision path, including empty `.noText` rows (`text: nil`, not `""`). Row id is `vision:<processingMode>` (`vision:fast`, `vision:accurate`, `vision:neural`, `vision:standard`) with `chosen: true`. Vision errors still throw. Structured extraction copies `attempts` onto the rebuilt result. Summary detail drops boxes; detailed keeps them.
- **#800** — Vision `processStructuredExtraction` returns pipeline `fieldSegments` when the structured outcome produced any, including calculation-created fields. The ssocr and `.step` paths already kept their own segments. The Vision branch uses `structuredExtractionOutcome` and copies `pipeline.fieldSegments`.
- **#720** — `OCRResult.fieldSegments` names the seven-segment row that produced each field (raw text and bounding box, before decimal correction). A field can appear here after range validation removed it from `structuredData`. Box space matches that decode. On the localized digit-panel path the box is the panel crop, not the full frame.
- **#748** — `SevenSegmentOCR.decode` observes task cancellation. A cancelled host does not keep decoding. A cancelled empty shape is materialized only when the call returns that shape; cancellation itself stays on `Task`.
- **#761** — `SevenSegmentOCR.decode(frames:)` uses `concurrentPerform` in a way that checks cancellation, so a cancelled multi-frame host stops burning CPU on the remaining frames.
- **#724** — When frame search replaces the crop read, `chosenPanelRect` is the whole frame instead of a stale crop rectangle. Digit-free or mostly-off locator regions are rejected. Usable pixel regions are clamped. The compiled Core ML cache key includes the source fingerprint, and a missing model is distinct from a corrupt one.
- **#755** — Landed with #724. Vision unit-square boxes that overhang the image are real (lab fixtures exceed 1 on maxX/maxY). The locator clamps in Vision’s domain. A box must be at least half inside; pixel regions still use a 75% inside fraction. `rawVisionBoxHandler` is a public `@TaskLocal` so a lab or test can see the box before the clamp without `@testable`.
- **#721** — Seven-segment reads of real pump photos (scenario 1 and scenario 7 sale and volume) match the suite again. Deskew candidate pick uses digit-sequence identity rather than decimal-weighted quality. Orphan trailing digits are dropped after the lattice/legacy merge. Synthetic stem, pitch, haze, and valley cases stay hard expectations under `withKnownIssue`.
- **#742** — The report that scenarios 1 and 7 no longer read on `next` was traced to a temporary unconditional `return legacy` probe. That probe was already gone, and scenario 1 and 7 were green after #721. No further product change shipped on #742.

---

## 🐛 Numeric traps and form tests

- **#710** — `platformGaugeInput`, `DynamicGaugeField`, `DynamicRangeField`, and stepper value text no longer trap on `Int(Double)` for NaN, infinity, huge values, or inverted bounds. A non-finite gauge value draws at the lower bound and shows an em dash. A non-finite bound falls back per bound to 0 or 100. Inverted bounds are ordered (`DynamicGaugeField` previously became `0...100`). A non-finite range field stores 0. Finite range values clamp to 0...100.
- **#711** — `RenderingMetrics.record` and `MemoryMetrics.record` use the same non-finite policy. NaN keeps the previous sample. Infinity and out-of-range values saturate. `FixedWidthInteger.init?(saturatingTruncating:)` is the conversion that does not trap.
- **#713** — `GenericCatalogRowCopy.formatValue` prints finite whole values as before. Non-finite and out-of-range values print via `String(Double)` instead of trapping. The gauge, range, and metrics decisions above were recorded on this issue as well because the three fixes landed together.
- **#725** — The data-quality headline in `DataFrameOverviewSection` used `Int(score ?? 0 * 100)`, so any score below 1 displayed `0%`. The score is scaled to a percent before rounding through `platformWholeNumberText`. A nil score reads `0%`. NaN and infinity read an em dash. A score of 0.859 now shows `86%`.
- **#728** — `DynamicFormViewTests.testShowsSubmitButton_bothDirections_keepsOCRChrome()` failed on both platforms because `inferredExplicitName` treated synthetic identifiers from `.automaticCompliance(named:)` as a match for any pattern that named the component. Absence checks now use `includeSyntheticSignals: false` (rendered and debug-log identifiers only).
- **#709** — `IntelligentFormNumberPresentationTests` is compiled into the iOS and macOS unit targets. The “not discovered” report came from a stale Xcode test index in one session and was not reproduced on a clean build. No `project.yml` exclusion and no product change.

---

## 🐛 Hints loading (#714)

`OCRService.init(hintsLoader:)` replaces the inline loader constructions. `FileBasedDataHintsLoader.init(searchDirectories:)` is checked before the bundle, and `hasHints` honors it. Lookup order when directories are injected: those directories, then bundle `Hints/`, then bundle root, then Documents `Hints/` if the caller included it. `isSafeHintsName` rejects empty names, `/`, `\`, NUL, and `..` for every lookup location, not only injected ones. Issue #715 then made the production default bundle-only, which is the breaking change above.

---

## 🐛 Secondary platforms, catalogs, and CI

- **#805** — `LivePhotoMotion.frames(fromMovieAt:count:)` compiles on watchOS. `AVAssetImageGenerator` stays on platforms that have it. A positive frame count on watchOS throws `LivePhotoFrameError.extractionUnavailable`. `count == 0` still returns an empty array on every platform. Movie-writing tests stay off watchOS because `AVAssetWriter` is also unavailable there.
- **#804** — `DisplayOCRLabelHarnessView` compiles for tvOS. `FileDocument` and `.fileExporter` stay on iOS, macOS, and visionOS. `DisplayOCRLabelDocument` exists only on those platforms. tvOS and watchOS deliver the label package through `onExport` only. tvOS does not attach `DragGesture`. watchOS does not use `.pickerStyle(.segmented)`.
- **#803** — The three `applySuggestions` status strings are string-catalog keys. The public method returns the `InternationalizationService` lookup and takes `locale` (default `.current`). Format keys use `%@` for row count, then box count. The English value equals the key so English still substitutes arguments. Other languages are `needs_review`.
- **#801** — `DisplayOCRLabelHarnessView` strings that were interpolated in source and never entered the catalog are catalog keys now.
- **#802** — The CI watchOS simulator default was Apple Watch Series 11. The installed runtime is Series 12. The default destination matches the installed simulator.

---

## 📎 Milestone bookkeeping

- **#712** — Closed as the v8.8.2 release-process issue (release docs and the release-script run for that patch). It is in the v9.0.0 milestone list. The product changes it describes shipped in v8.8.2, not as new v9.0.0 behavior. See [RELEASE_v8.8.2.md](RELEASE_v8.8.2.md).

---

## 🆕 Extra digit panels (#708)

`SevenSegmentOCR.digitPanelRegions(in:)` lists the sale panel plus other sealed pockets in frame pixels, top to bottom. A one-line price can sit above the sale, so the sale rect from `digitPanelRegion(in:)` may not be first. Extra rects are sealed pockets whose flat read is one row of 3–5 digits and whose hole is wider than it is tall. The price crop is that hole expanded by twice the dark ring measured around it. There is no height cap, width band, or fixed pad taken from one photo. Those extra rects are not ranked back into `digitPanelBounds()`, so the sale pick is unchanged. `decode(localizeDigitPanel:)` still reads only the sale panel. Callers that want the price decode `digitPanelRegions(in:)` and decode the other rects themselves.

This is proven on scenario 6, where the separate region is the labeled price `4.849`. It does not change scenario 6's sale read. It does not cover the 4284×5712 lab frame (`37.38` / `6.976`) or a price window wider than the tile overlap. Those remain follow-ups #808 and #810.

## 🧪 Not in this tag

The original full-frame pump in the #708 report (4284×5712, sale `37.38` and gallons `6.976`, price strip never read) is not what this tag proves. `digitPanelRegions(in:)` does not decode that frame, and it does not list a price that straddles a tile boundary by more than the overlap. Do not treat a call to `decode(localizeDigitPanel:)` as a multi-region price read.

---

## 🧭 Client checklist

A client on v8.8.2 should compile against this tag and then run its OCR and hints tests. Search for `panelLocator:` on `OCRContext` and move that value into `panelRegionStepSequence` or `SevenSegmentOCR.decode`. Search for `showsCopyPath` and delete the argument. Search for `OCRResult.filtered` and replace it with a host-side read of `attempts`. Any `OCRFieldSegment` literal that omitted `confidence` needs an explicit score. If the app loaded `.hints` files from the Documents folder without passing `searchDirectories`, pass that directory or move the files into the bundle `Hints/` directory. Modes other than `.step` ignore `stepSequence`, so a recipe left on a `.ssocr` context does nothing until `processingMode` is `.step`.

Secondary-platform hosts should treat watchOS movie-frame extraction as unavailable (`LivePhotoFrameError.extractionUnavailable`) and should not expect `DisplayOCRLabelDocument` or `.fileExporter` on tvOS or watchOS. Those platforms still receive the label package through `onExport`. Catalog keys added for suggestion status and the label harness are English source strings; other languages stay `needs_review` until translated. A host that needs a one-line price beside the sale panel calls `digitPanelRegions(in:)` and decodes those rects. `decode(localizeDigitPanel:)` still returns only the sale panel.

## 📚 References

- Previous: [RELEASE_v8.8.2.md](RELEASE_v8.8.2.md)
- Agent notes: [AI_AGENT_v9.0.0.md](AI_AGENT_v9.0.0.md)
- Guide: [Framework/docs/CoreMLStepSequenceGuide.md](../Framework/docs/CoreMLStepSequenceGuide.md)
- Epic: [Issue #773](https://github.com/schatt/sixlayer/issues/773)
- Breaking removal: [Issue #799](https://github.com/schatt/sixlayer/issues/799)
- Extra digit panels: [Issue #708](https://github.com/schatt/sixlayer/issues/708)
