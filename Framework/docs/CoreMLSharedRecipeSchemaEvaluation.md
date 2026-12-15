# Shared Codable CoreML Recipe Schema (#792)

## Verdict

**Shipped:** SixLayer owns a shared Codable recipe schema (`CoreMLSharedRecipeManifest` /
`CoreMLSharedRecipeSchema`) that clients can encode, decode, and materialize into a
runtime `CoreMLStepSequence`.

Runners and in-memory `MLModel` values remain **code-only**. The on-disk schema
covers URL-backed model steps (recipe-relative paths) plus kind / output / role
metadata.

## API surface

| Type / API | Role |
|---|---|
| `CoreMLSharedRecipeManifest` | Codable document (`schemaVersion`, `artifactTypes`, `whenIncomplete`, `steps`) |
| `CoreMLSharedRecipeStep` | One URL-backed step (`modelRelativePath`, `kind`, `outputType`, inputs, role) |
| `CoreMLSharedRecipeSchema.encode` / `decode` | JSON round-trip; decode rejects unsupported versions |
| `CoreMLSharedRecipeSchema.makeSequence(from:recipeBaseDirectory:)` | Materialize runtime sequence with fail-closed gates |
| `CoreMLSharedRecipeSchema.migrate(_:to:)` | Explicit migration; v1→v1 is a no-op; other targets fail closed |
| `CoreMLSharedRecipeSchemaEvaluation.resolveModelURL` | Recipe-relative path containment |

Current version: **`schemaVersion = 1`** (`supportedSchemaVersions = 1...1`).

## Constraints (locked by tests)

### Schema versioning

- Integer `schemaVersion` on every document.
- Readers accept only versions in `supportedSchemaVersions`.
- Unsupported (including future) versions fail closed.

### Unknown kinds / artifact types

- Model kinds must be built-in (`.text`, `.fullOCR`) or registered in
  `CoreMLStepModelAdapterRegistry`.
- Artifact types must be built-in or listed in `manifest.artifactTypes`.
- Unknown values fail closed — never skipped.

### URL portability

- Persist model locations as **paths relative to the recipe document root**.
- Absolute host paths are not portable and are rejected on materialize.

### Security of external model paths

- Resolve under the recipe base directory.
- Reject empty paths, absolute/`~` paths, and `..` escapes that leave the root.

### Migration

- Crossing versions requires an explicit migration path.
- v1 has no cross-version migrators yet; targeting an unsupported version fails closed.

### Persistable supply surface

- Only model URL supplies appear in the shared schema.
- `.runner` / in-memory `.model` stay outside the wire format.

### Incomplete / fill modes

- `whenIncomplete` maps to `.fail`, `.none`, or `.fillFromMode(OCRProcessingMode)`.
- `fillFromMode("step")` (and unknown mode strings) fail closed.

## Example

```swift
let manifest = CoreMLSharedRecipeManifest(
    schemaVersion: 1,
    artifactTypes: [],
    whenIncomplete: .fail,
    steps: [
        CoreMLSharedRecipeStep(
            id: "read",
            name: "Read",
            modelRelativePath: "models/reader.mlmodelc",
            kind: "text",
            outputType: "ocrText",
            outputRole: .decodeSlot("segmentText")
        )
    ]
)

let data = try CoreMLSharedRecipeSchema.encode(manifest)
let loaded = try CoreMLSharedRecipeSchema.decode(data)
let sequence = try CoreMLSharedRecipeSchema.makeSequence(
    from: loaded,
    recipeBaseDirectory: recipeDirectoryURL
)
```

## Leftovers

| Item | Bucket |
|---|---|
| Cross-version migrators when v2 exists | **Follow-up** — open when a v2 schema is designed |
| Security-scoped bookmarks as an alternate portable path form | **Follow-up** — optional; relative paths cover the current Done bar |

## References

- Runtime guide: [CoreMLStepSequenceGuide.md](CoreMLStepSequenceGuide.md)
- Implementation: `Framework/Sources/Core/Models/CoreMLSharedRecipeSchema.swift`
- Path helpers: `Framework/Sources/Core/Models/CoreMLSharedRecipeSchemaEvaluation.swift`
- Tests: `Development/Tests/SixLayerFrameworkUnitTests/Features/OCR/CoreMLSharedRecipeSchema792Tests.swift`
- Parent epic: #773
