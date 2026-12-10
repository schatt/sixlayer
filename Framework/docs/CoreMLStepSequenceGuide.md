# Core ML OCR Step Sequences

`OCRProcessingMode.step` runs a client-owned `CoreMLStepSequence`. Array order is
execution order. Every step declares its prior inputs, artifact type, and final
role. SixLayer does not choose model files or recipes for the app.

Thin optional factories (`CoreMLStepSequence.singleStep`, `.displayOCR`,
`.ssocrAsSteps`) mirror the copy/paste recipes below. They return ordinary
sequences whose `.steps` stay public and editable, and they take client-owned
supplies or locators — never hardcode app model filenames. Prefer copy/paste
when you want the full recipe in the app; use a factory when you want the same
shape without drifting from these examples.

For a portable on-disk recipe (URL-backed model steps only), use the shared
Codable schema — see
[CoreMLSharedRecipeSchemaEvaluation.md](CoreMLSharedRecipeSchemaEvaluation.md)
(#792).

Use a non-empty sequence only with `.step`:

```swift
let context = OCRContext(
    processingMode: .step,
    stepSequence: sequence
)
let strategy = OCRStrategy(
    supportedTextTypes: [.general],
    supportedLanguages: [.english],
    processingMode: .step
)
let result = try await OCRService().processImage(
    image,
    context: context,
    strategy: strategy
)
```

Missing, empty, duplicated, forward-referencing, and type-mismatched sequences
fail closed. A runner should call `input.checkCancellation()` during long work.
SixLayer also stops before scheduling the next step after cancellation.

## Execution model (evaluated #794)

V1 stays an **ordered linear** sequence. Array order is both the dependency
topo-order clients must supply and the runtime schedule. Steps with no mutual
inputs still run one-at-a-time in that order so attempt IDs, slot provenance,
cancellation (“stop before the next step”), and fill-after-incomplete stay
deterministic.

### Measured recipes checked

From the #773 guide and `CoreMLStepSequence773Tests` / `CoreMLStepSequence794Tests`:

| Recipe shape | Graph need? |
| --- | --- |
| N=1 full / text / structured result | Chain of length 1 |
| Panel → digit / field reader | Strict chain (crop depends on panel) |
| Multi-slot writers (later write wins) | Ordered merge; independent *slots* still share one schedule |
| Custom artifact → consumer | Chain |
| Incomplete + `.fillFromMode` | Post-sequence fill, not a mid-graph branch |
| Client A/B model swap | Two separate sequences, not conditional edges |

No measured client recipe required DAG scheduling, mid-graph conditionals, or
framework-owned parallel steps. “Independent” contributors in the multi-step
template (for example printed labels beside a panel reader) remain expressible
as later array entries; clients who want true concurrency own that outside
`.step`.

### Recommendation

**Do not pursue** framework DAG / parallel / branching APIs now. Revisit only
when a measured recipe cannot meet latency or topology constraints with ordered
linear steps plus client-chosen alternate sequences. If that revisit happens,
preserve deterministic artifacts, cooperative cancellation, resource limits, and
honest provenance before any concurrent schedule lands.

## Typed inter-step I/O

Every input edge names both the prior step and the artifact type the consumer
expects:

```swift
inputs: [
    CoreMLStepInputReference("detect", type: .structuredData)
]
```

Validation runs before any model loads or runners execute. The referenced step
must appear earlier in the array, its declared `outputType` must exactly match
the input reference's `type`, and both types must be in the sequence's catalog.
At run time, `input.artifacts` remains keyed by prior step ID, so a runner can
retrieve only the dependencies it declared.

The built-in catalog contains `.panelRect`, `.ocrText`, `.recognizedTexts`,
`.structuredData`, and `.ocrResult`. A non-Display-OCR recipe can declare and
reuse its own named type:

```swift
let featureVector = CoreMLArtifactTypeID(rawValue: "app.feature-vector.v1")

let sequence = CoreMLStepSequence(
    steps: [
        CoreMLStep(
            id: "extract",
            name: "Extract features",
            supply: .runner { input in
                try input.checkCancellation()
                return .custom(type: featureVector, value: appFeatures(input.image))
            },
            outputType: featureVector,
            outputRole: .feedForward
        ),
        CoreMLStep(
            id: "classify",
            name: "Classify features",
            supply: .runner { input in
                guard case .custom(let type, _)? = input.artifacts["extract"],
                      type == featureVector else {
                    throw AppPipelineError.missingFeatures
                }
                return .structuredData(["class": "example"], confidence: 0.9)
            },
            outputType: .structuredData,
            inputs: [.init("extract", type: featureVector)],
            outputRole: .decodeSlot(.color)
        )
    ],
    artifactTypes: [featureVector],
    whenIncomplete: .none
)
```

Custom artifact types can be produced by runners or by client-registered model
adapters. Model supplies must declare a kind whose output mapping is known:
built-in `.text` → `.ocrText`, built-in `.fullOCR` → `.ocrResult`, or a kind
registered on `CoreMLStepModelAdapterRegistry` with a fixed `outputType`.
Unknown kinds and incompatible kind/output pairs fail before SixLayer reads
model bytes. Use a runner when you do not want to bind a kind to a model
adapter.

Structured-data artifacts can fill an app-named decode slot and materialize
directly into `OCRResult.structuredData`. This is useful for pump fields or
other non-Display-OCR schemas without adding framework-specific stage enums:

```swift
let pumpFields = CoreMLDecodeSlotID(rawValue: "pumpFields")

let fieldsStep = CoreMLStep(
    id: "fields",
    name: "Pump fields",
    supply: .runner { input in
        .structuredData(
            ["quantity": "10.000", "unitPrice": "3.499", "total": "34.99"],
            confidence: 0.91
        )
    },
    outputType: .structuredData,
    inputs: [.init("read", type: .ocrText)],
    outputRole: .decodeSlot(pumpFields)
)
```

Structured fields from several slots merge in sequence execution order. If
contributors write the same field—or a later step rewrites an earlier slot—the
later step wins and `stepSlotProvenance` names that slot's latest contributor.
A composed result containing text, structured fields, recognized labels, or
field segments reports `.success`; explicit failed and cancelled outcomes are
never upgraded.

## Current ssocr behavior as visible steps

This copy/paste example localizes the panel and then runs the existing
seven-segment reader on that crop. The app owns the two-step recipe.
`CoreMLStepSequence.ssocrAsSteps(panelLocator:decode:)` builds the same
inspectable two-step shape when you already have a `DisplayOCRPanelLocator`.

```swift
enum AppOCRStepError: Error {
    case panelNotFound
    case panelArtifactMissing
    case panelCropFailed
}

let panelStep = CoreMLStep(
    id: "panel",
    name: "Locate digit panel",
    supply: .runner { input in
        try input.checkCancellation()
        guard let rect = SevenSegmentOCR.digitPanelRegion(in: input.image) else {
            throw AppOCRStepError.panelNotFound
        }
        return .panelRect(
            DisplayOCRNormalizedBox(
                pixelRect: rect,
                imageWidth: input.image.width,
                imageHeight: input.image.height
            )
        )
    },
    outputType: .panelRect,
    outputRole: .decodeSlot(.panelRegion)
)

let ssocrSequence = CoreMLStepSequence(
    steps: [
        panelStep,
        CoreMLStep(
            id: "read",
            name: "Read seven-segment digits",
            supply: .runner { input in
                try input.checkCancellation()
                guard case .panelRect(let panel)? = input.artifacts["panel"] else {
                    throw AppOCRStepError.panelArtifactMissing
                }
                let cropRect = CGRect(
                    x: CGFloat(panel.x) * CGFloat(input.image.width),
                    y: CGFloat(panel.y) * CGFloat(input.image.height),
                    width: CGFloat(panel.width) * CGFloat(input.image.width),
                    height: CGFloat(panel.height) * CGFloat(input.image.height)
                ).integral
                guard let crop = input.image.cropping(to: cropRect) else {
                    throw AppOCRStepError.panelCropFailed
                }
                return .ocrResult(
                    await SevenSegmentOCR.decode(
                        cgImage: crop,
                        deskewMaximumDegrees: 3
                    )
                )
            },
            outputType: .ocrResult,
            inputs: [.init("panel", type: .panelRect)],
            outputRole: .ocrResultMerge
        )
    ],
    whenIncomplete: .fail
)
```

Later writes to the same decode slot win. Prefer non-overlapping slots. The
result keeps both the final artifacts and contributor ids:

```swift
let panelArtifact = result.stepArtifacts[.panelRegion]
let textContributor = result.stepSlotProvenance[.segmentText]
let attemptIDs = result.attempts.map(\.id) // "step:panel", "step:read", ...
```

## Swap one step for a client model

Keep the panel runner above and replace only `read`. Supply either the app's
model URL or an already-loaded model. The built-in text adapter crops via the
preferred panel input id: `"panel"` when that artifact is a `.panelRect`,
otherwise the lexicographically first `.panelRect` input among the step's
declared inputs.

```swift
let modelReadStep = CoreMLStep(
    id: "read",
    name: "Read with client model",
    supply: .url(readModelURL),       // client-owned URL; no framework filename
    kind: .text,
    outputType: .ocrText,
    inputs: [.init("panel", type: .panelRect)],
    outputRole: .decodeSlot(.segmentText)
)
```

For an in-memory model, only the supply changes:

```swift
let modelReadStep = CoreMLStep(
    id: "read",
    name: "Read with in-memory model",
    supply: .model(loadedReadModel),  // MLModel retained by the client
    kind: .text,
    outputType: .ocrText,
    inputs: [.init("panel", type: .panelRect)],
    outputRole: .decodeSlot(.segmentText)
)
```

The `.text` adapter expects one Core ML image input, one string output named
`extractedText`, `text`, or `recognizedText`, and optionally a numeric
`confidence`, `score`, or `probability` output.

## One-step full OCR

A model that produces the entire read is an N=1 recipe, not a separate mode.

```swift
let singleStepSequence = CoreMLStepSequence.singleStep(
    supply: .url(fullOCRModelURL),
    kind: .fullOCR
)
// Equivalent expanded form:
// CoreMLStepSequence(steps: [
//     CoreMLStep(
//         id: "full-read",
//         name: "Full OCR",
//         supply: .url(fullOCRModelURL),
//         kind: .fullOCR,
//         outputType: .ocrResult,
//         outputRole: .ocrResultMerge
//     )
// ])
```

The `.fullOCR` adapter has the same image/text/confidence output convention and
wraps those outputs in `OCRResult`. Use a runner when the client model has a
different schema or needs richer result mapping without registering a kind.

## Client-registered model adapters

Register a kind when several recipes should share the same model→artifact
mapping without embedding a runner closure in every step. The adapter receives a
`CoreMLStepLoadedModel` (live `MLModel` via `.model`) plus `CoreMLStepInput`
(image and prior artifacts). Call `input.checkCancellation()` in long-running
adapters.

```swift
let pumpKind = CoreMLStepKindID(rawValue: "client.pumpFields")

try CoreMLStepModelAdapterRegistry.shared.register(
    kind: pumpKind,
    outputType: .structuredData
) { loaded, input in
    try input.checkCancellation()
    let model = loaded.model
    // Client-owned prediction / feature mapping…
    return .structuredData(["quantity": "10.000"], confidence: 0.91)
}

let fieldsStep = CoreMLStep(
    id: "fields",
    name: "Pump fields",
    supply: .url(pumpModelURL),
    kind: pumpKind,
    outputType: .structuredData,
    outputRole: .decodeSlot(CoreMLDecodeSlotID(rawValue: "pumpFields"))
)
```

Collision rules: built-in `.text` / `.fullOCR` are reserved; registering the same
client kind twice fails until `unregister(kind:)`. Pass a private
`CoreMLStepModelAdapterRegistry` into `execute(modelAdapters:)` when tests or
hosts need isolation from `.shared`.

## Multi-step Core ML template

The panel step can remain an app runner while a Core ML reader consumes its
artifact. Add independent contributors in the same way. The thin
`CoreMLStepSequence.displayOCR(panel:readSupply:additionalSteps:)` factory
assembles the same panel → read (+ extras) shape:

```swift
let multiStepSequence = CoreMLStepSequence.displayOCR(
    panel: panelStep, // copy the complete runner-backed definition above
    readSupply: .model(loadedReadModel),
    readKind: .text,
    additionalSteps: [
        CoreMLStep(
            id: "labels",
            name: "Printed labels",
            supply: .runner { input in
                try input.checkCancellation()
                return .recognizedTexts(
                    try await appLabelReader(input.image)
                )
            },
            outputType: .recognizedTexts,
            outputRole: .decodeSlot(.printedLabels)
        )
    ],
    whenIncomplete: .fail
)
```

`panelStep`, model values/URLs, and `appLabelReader` are client inputs. SixLayer
does not embed DOL, CarManager, or other app model names.

## Non-Core ML hosts (Linux and stubs)

`.step` remains a cross-platform API surface. Runner-backed steps execute on
hosts without Core ML. URL and in-memory model supplies do not:

- Query `CoreMLStepHostCapability.supportsModelExecution` (and
  `sequence.requiresModelExecution`) before scheduling model work.
- When model execution is unavailable, normalize fails closed with
  `CoreMLStepSequenceError.coreMLUnavailable(stepID:)` for the model step.
  Mixed runner+model sequences fail the same way for the model step id; they
  do not silently switch to `.ssocr`, Vision, or another peer mode.
- A missing model file on a Core ML-capable host still throws
  `modelLoadFailed` — that is a load error, not a host-capability error.
- Explicit `whenIncomplete: .fillFromMode(...)` remains a client choice for
  incomplete slots; it is not used as a substitute when Core ML is absent.

## Explicit fill and honest provenance

Use fill only when another peer mode should supply missing output:

```swift
let partialSequence = CoreMLStepSequence(
    steps: featureOnlySteps,
    whenIncomplete: .fillFromMode(.ssocr)
)
```

The fill appears as `fill:ssocr` in `result.attempts`; it is never reported as a
step-only win. When fill contributes missing text, panel, labels, or structured
fields, `stepSlotProvenance` records the matching slot
(`.segmentText`, `.panelRegion`, `.printedLabels`, `.structuredFields`) with the
`fill:<mode>` contributor. `.fillFromMode(.step)` is invalid. Use `.none` to
return partial slots or `.fail` (the default) to reject a sequence with no
result contribution.

## Client-owned comparisons

Clients can build two sequences with identical ids and roles but different
`.url(...)` or `.model(...)` values, run each through `OCRService`, and compare
their results. SixLayer deliberately has no A/B orchestration or training API.

### Whole-ssocr as one step (#795)

For comparison matrices that need a uniform `.step` attempt id while still
running the production localize+decode path, use the N=1 recipe factory:

```swift
let ssocrBaseline = CoreMLStepSequence.ssocrSingleStep()
// or compose: CoreMLStep.ssocr(id: "baseline", name: "Baseline ssocr")

let context = OCRContext(processingMode: .step, stepSequence: ssocrBaseline)
let result = try await OCRService().processImage(image, context: context, strategy: stepStrategy)
// result.attempts.map(\.id) == ["step:ssocr"]
```

`CoreMLStep.ssocr` / `CoreMLStepSequence.ssocrSingleStep` call
`SevenSegmentOCR.decode` with `localizeDigitPanel: true` (same seam as peer
`.ssocr`), optional `panelLocator`, deskew, concurrency, and attempt detail.

Honest attempt contract: sequence `result.attempts` records `step:<id>` only.
Peer `.ssocr` keeps the full inner ladder when that fidelity matters. Prefer the
two-step panel → read recipe above when the matrix swaps only one stage.
## Migrating from `OCRContext.panelLocator` (#791)

`OCRContext.panelLocator` is a deprecated `.ssocr` compatibility shim. Panel
localization is an ordinary `.step` decode-slot contribution via
`DisplayOCRPanelLocator.coreMLStep` / `panelRegionStepSequence`, with honest
`stepSlotProvenance[.panelRegion]` (for example `step:panel`).

### Inventory (known consumers)

| Consumer | Path | Notes |
| --- | --- | --- |
| SixLayer `OCRService` | `.ssocr` → `SevenSegmentOCR.decode(..., panelLocator:)` | Internal wiring of the shim |
| SixLayer OCR image tests | `OCRSevenSegment576Tests` | Direct `SevenSegmentOCR.decode` with locator |
| display-ocr-lab | `OCRContext(..., panelLocator:)` / evaluation helpers | Primary external client; migrate before removal |
| CarManager | — | No `panelLocator` hits as of #791 inventory |

`SevenSegmentOCR.decode(panelLocator:)` remains a low-level primitive for cropped
reads and tests; the parallel public seam being retired is
`OCRContext.panelLocator` on `.ssocr`.

### Migration

```swift
let locator = DisplayOCRPanelLocator.coreML(modelAt: modelURL)!

// Deprecated (.ssocr shim):
// let context = OCRContext(processingMode: .ssocr, panelLocator: locator)

// Preferred (.step with honest provenance):
let context = OCRContext(
    processingMode: .step,
    stepSequence: locator.panelRegionStepSequence(
        id: "panel",
        name: "Locate digit panel"
    )
)
```

Compose additional read/label steps after the panel step (see examples above).
`result.stepSlotProvenance[.panelRegion]` names the contributing step.

### Availability / deprecation milestones

| Milestone | Status | Notes |
| --- | --- | --- |
| Equivalent `.step` panel path | **Available** (since #773) | `coreMLStep` / `coreMLStepSupply` / `panelRegionStepSequence` |
| Soft-deprecate `OCRContext.panelLocator` | **This change (#791)** | `@available(*, deprecated)` + this guide |
| Keep shim for client migration | **Current window** | display-ocr-lab and any other `.ssocr` + locator clients |
| Remove `OCRContext.panelLocator` | **Later major** (#799) | Only after known clients express equivalent behavior through `.step` |

Do not remove the shim in the same release that introduces the deprecation while
known clients still construct `OCRContext(..., panelLocator:)`.
