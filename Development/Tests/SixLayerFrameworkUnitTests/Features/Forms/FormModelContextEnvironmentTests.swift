//
//  FormModelContextEnvironmentTests.swift
//  SixLayerFrameworkUnitTests
//
//  Form views must not store `@Environment(\.modelContext)`. SwiftUI resolves that
//  key during view update, and the getter `try!`s an empty default store when the
//  host never installed a ModelContainer (#589).
//

import Foundation
import SwiftUI
import Testing
#if canImport(SwiftData)
import SwiftData
#endif
@testable import SixLayerFramework

private struct FormModelContextProbe589 {
    var title: String
}

@Suite("Form modelContext environment (#589)")
struct FormModelContextEnvironmentTests {

    @Test @MainActor func dynamicFormDoesNotStoreModelContext() {
        let configuration = DynamicFormConfiguration(id: "589-probe", title: "Probe")
        let formState = DynamicFormState(configuration: configuration)
        let view = DynamicFormViewInner(
            formState: formState,
            configuration: configuration,
            onSubmit: { _ in },
            onEntityCreated: nil,
            onError: nil,
            entityType: nil,
            showImagePicker: .constant(false),
            isProcessingOCR: .constant(false),
            ocrError: .constant(nil),
            batchOCRRequest: .constant(nil)
        )

        #expect(
            !viewTreeStoresAppleModelContext(view),
            "DynamicFormViewInner stores \\.modelContext"
        )
    }

    @Test @MainActor func entityAutoSaveDoesNotStoreModelContext() {
        let view = IntelligentFormView.withEntityAutoSave(
            content: Text("Form"),
            entity: "core-data-record",
            autoSaveInterval: 3600,
            isDraft: false,
            onEntitySaved: { _ in }
        )

        #expect(
            !viewTreeStoresAppleModelContext(view),
            "EntityAutoSaveWrapper stores \\.modelContext"
        )
    }

    @Test @MainActor func typeOnlyFormDoesNotStoreModelContext() throws {
        let modelName = DataIntrospectionEngine.hintsModelName(for: FormModelContextProbe589.self)
        let hintsFolder = try makeFullyDeclarativeHintsFolder(modelName: modelName)
        defer { HintsTestFixtures.removeRoot(ofHintsFolder: hintsFolder) }
        let registry = DataHintsRegistry(loader: FileBasedDataHintsLoader(searchDirectories: [hintsFolder]))

        let analysis = DataIntrospectionEngine.analyzeFromType(FormModelContextProbe589.self, hintsRegistry: registry)
        #expect(analysis != nil, "Probe must take the type-only form path")

        let view = IntelligentFormView.generateForm(for: FormModelContextProbe589.self, hintsRegistry: registry)
        #expect(
            viewTreeContainsTypeName(view, fragment: "TypeOnlyFormWrapper"),
            "Type-only generation did not build TypeOnlyFormWrapper"
        )
        #expect(
            !viewTreeStoresAppleModelContext(view),
            "TypeOnlyFormWrapper stores \\.modelContext"
        )
    }

    #if canImport(SwiftData)
    @Test @MainActor func unsetEnvironmentReturnsNoContext() throws {
        let environment = EnvironmentValues()
        #expect(SwiftDataContextAccess.installedContext(in: environment) == nil)
        #expect(throws: SwiftDataContextAccess.MissingContainer.self) {
            try SwiftDataContextAccess.requireInstalledContext(in: environment)
        }
    }

    @Test @MainActor func installedContainerIsTheHostContext() throws {
        let schema = Schema([])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        var environment = EnvironmentValues()
        environment.modelContext = container.mainContext

        let context = SwiftDataContextAccess.installedContext(in: environment)
        #expect(context === container.mainContext)
        #expect(context?.container === container)
    }
    #endif
}

/// Temp `Hints/` folder holding a fully declarative `{modelName}.hints` (never under Documents, #715).
private func makeFullyDeclarativeHintsFolder(modelName: String) throws -> URL {
    let folder = try HintsTestFixtures.makeHintsFolder()
    try HintsTestFixtures.writeHints(
        ["title": ["fieldType": "string", "isOptional": false]],
        named: modelName,
        in: folder
    )
    return folder
}

/// True when a stored `@Environment(\.modelContext)` is in the view value.
/// Declaring that property is enough for SwiftUI to resolve it on update (#589).
private func viewTreeStoresAppleModelContext(_ value: Any, depth: Int = 0) -> Bool {
    if depth > 14 { return false }
    if String(describing: type(of: value)) == "Environment<ModelContext>" {
        return true
    }
    let mirror = Mirror(reflecting: value)
    var count = 0
    for child in mirror.children {
        if count > 80 { break }
        count += 1
        if viewTreeStoresAppleModelContext(child.value, depth: depth + 1) {
            return true
        }
    }
    return false
}

private func viewTreeContainsTypeName(_ value: Any, fragment: String, depth: Int = 0) -> Bool {
    if depth > 14 { return false }
    if String(describing: type(of: value)).contains(fragment) {
        return true
    }
    let mirror = Mirror(reflecting: value)
    var count = 0
    for child in mirror.children {
        if count > 80 { break }
        count += 1
        if viewTreeContainsTypeName(child.value, fragment: fragment, depth: depth + 1) {
            return true
        }
    }
    return false
}
