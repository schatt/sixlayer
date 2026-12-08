# Core ML OCR Step Sequences

`OCRProcessingMode.step` runs a client-owned `CoreMLStepSequence`. Array order is
execution order. Every step declares its prior inputs, artifact type, and final
role. SixLayer does not choose model files or recipes for the app.

Use a non-empty sequence only with `.step`:

```swift
let context = OCRContext(
    processingMode: .step,
    stepSequence: sequence
)
let strategy = OCRStrategy(processingMode: .step)
let result = try await OCRService().processImage(
    image,
    context: context,
    strategy: strategy
)
```

Missing, empty, duplicated, forward-referencing, and type-mismatched sequences
fail closed. A runner should call `input.checkCancellation()` during long work.
SixLayer also stops before scheduling the next step after cancellation.

## Current ssocr behavior as visible steps

This copy/paste example localizes the panel and then runs the existing
seven-segment reader on that crop. The app owns the two-step recipe.

```swift
enum AppOCRStepError: Error {
    case panelNotFound
    case panelArtifactMissing
    case panelCropFailed
}

let ssocrSequence = CoreMLStepSequence(
    steps: [
        CoreMLStep(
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
        ),
        CoreMLStep(
            id: "read",
            name: "Read seven-segment digits",
            supply: .runner { input in
                try input.checkCancellation()
                guard case .panelRect(let panel)? = input.artifacts["panel"] else {
                    throw AppOCRStepError.panelArtifactMissing
                }
                let cropRect = CGRect(
                    x: panel.x * Double(input.image.width),
                    y: panel.y * Double(input.image.height),
                    width: panel.width * Double(input.image.width),
                    height: panel.height * Double(input.image.height)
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
            inputs: ["panel"],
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
model URL or an already-loaded model. The built-in text adapter reads the
referenced panel artifact and sends the panel crop to the model.

```swift
let modelReadStep = CoreMLStep(
    id: "read",
    name: "Read with client model",
    supply: .url(readModelURL),       // client-owned URL; no framework filename
    kind: .text,
    outputType: .ocrText,
    inputs: ["panel"],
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
    inputs: ["panel"],
    outputRole: .decodeSlot(.segmentText)
)
```

The `.text` adapter expects one Core ML image input, one string output named
`extractedText`, `text`, or `recognizedText`, and optionally a numeric
`confidence`, `score`, or `probability` output.

## One-step full OCR

A model that produces the entire read is an N=1 recipe, not a separate mode.

```swift
let singleStepSequence = CoreMLStepSequence(
    steps: [
        CoreMLStep(
            id: "full-read",
            name: "Full OCR",
            supply: .url(fullOCRModelURL),
            kind: .fullOCR,
            outputType: .ocrResult,
            outputRole: .ocrResultMerge
        )
    ]
)
```

The `.fullOCR` adapter has the same image/text/confidence output convention and
wraps those outputs in `OCRResult`. Use a runner when the client model has a
different schema or needs richer result mapping.

## Multi-step Core ML template

The panel step can remain an app runner while a Core ML reader consumes its
artifact. Add independent contributors in the same way:

```swift
let multiStepSequence = CoreMLStepSequence(
    steps: [
        panelStep, // the runner-backed "panel" step from the ssocr example
        CoreMLStep(
            id: "read",
            name: "Read panel",
            supply: .model(loadedReadModel),
            kind: .text,
            outputType: .ocrText,
            inputs: ["panel"],
            outputRole: .decodeSlot(.segmentText)
        ),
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

## Explicit fill and honest provenance

Use fill only when another peer mode should supply missing output:

```swift
let partialSequence = CoreMLStepSequence(
    steps: featureOnlySteps,
    whenIncomplete: .fillFromMode(.ssocr)
)
```

The fill appears as `fill:ssocr` in `result.attempts`; it is never reported as a
step-only win. `.fillFromMode(.step)` is invalid. Use `.none` to return partial
slots or `.fail` (the default) to reject a sequence with no result contribution.

## Client-owned comparisons

Clients can build two sequences with identical ids and roles but different
`.url(...)` or `.model(...)` values, run each through `OCRService`, and compare
their results. SixLayer deliberately has no A/B orchestration or training API.
