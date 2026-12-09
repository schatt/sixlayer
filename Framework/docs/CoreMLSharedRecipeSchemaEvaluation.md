# Shared Codable CoreML Recipe Schema — Evaluation (#792)

## Verdict

**Defer shipping a SixLayer-owned shared Codable recipe schema.**

On-disk manifests stay **client-owned**. Clients continue to map their own
persistence into runtime `CoreMLStepSequence` / `CoreMLStep` values. Revisit
only when **at least two independent clients** need wire-compatible persisted
recipes (`CoreMLSharedRecipeSchemaEvaluation.isSharedSchemaJustified`).

This document records the evaluation required by #792. It does **not** introduce
Codable recipe types or a framework loader.

## Current inventory (precondition)

| Client / surface | Persists shared step recipes? | Needs wire-compatible manifests with another client? |
|---|---|---|
| SixLayer runtime (`CoreMLStepSequence`) | No (in-memory / code-built) | N/A |
| display-ocr-lab | No CoreML step-manifest persistence found | No |
| Other apps (e.g. CarManager) | No known shared step-manifest consumers | No |

**Compatible-persistence client count today: 0.** Gate (≥2) is not met.

## Why runtime types are not Codable as-is

`CoreMLStepSupply` includes:

- `.url(URL)` — serializable in principle (with path policy below)
- `.model(MLModel)` — in-memory; not a portable on-disk value
- `.runner(CoreMLStepRunner)` — closure; not serializable

A shared on-disk schema can therefore cover **model URL + kind (+ metadata)**
only. Runners remain client code that bind after load.

## Constraints any future shared schema must satisfy

Locked in `CoreMLSharedRecipeSchemaEvaluation` and its unit tests:

### Schema versioning

- Integer `schemaVersion` on every document.
- Readers accept only versions in an explicit supported range
  (`acceptsSchemaVersion(fileVersion:readerSupports:)`).
- Unsupported (including future) versions fail closed — no best-effort decode.

### Unknown kinds / artifact types

- Unknown model kind IDs and artifact type IDs **fail closed** (same posture as
  the #773 runtime shell). Do not skip or rewrite unknown steps silently.

### URL portability

- Persist model locations as **paths relative to the recipe document root**
  (or, later, security-scoped bookmark data — not absolute host paths).
- Absolute filesystem paths must not be treated as portable across machines or
  sandboxes.

### Security of external model paths

- Resolve relative paths under the recipe base directory
  (`resolveModelURL(relativePath:recipeBaseDirectory:)`).
- Reject empty paths, absolute/`~` paths, and any resolution that escapes the
  recipe root (`..` segments).
- Never load arbitrary absolute paths from untrusted manifests.

### Migration

- Crossing schema versions requires an **explicit** migration
  (`requiresExplicitMigration(from:to:)`).
- No silent reinterpretation of step semantics between versions.

### Persistable supply surface

- Only `.modelURL` supplies are persistable in a shared schema.
- `.inMemoryModel` and `.runner` stay outside the shared wire format.

## Recommendation and leftovers

| Decision | Bucket |
|---|---|
| Do not ship framework Codable recipe types / loader now | **In scope for #792** (evaluation complete) |
| Implement shared schema + loader when ≥2 clients need it | **Follow-up** — open a new issue only when the gate is met; do not pre-file speculative work |

No child issues. No in-scope leftovers for this evaluation.

## References

- Runtime guide: [CoreMLStepSequenceGuide.md](CoreMLStepSequenceGuide.md)
- Evaluation API: `Framework/Sources/Core/Models/CoreMLSharedRecipeSchemaEvaluation.swift`
- Tests: `Development/Tests/SixLayerFrameworkUnitTests/Features/OCR/CoreMLSharedRecipeSchema792Tests.swift`
- Parent epic: #773
