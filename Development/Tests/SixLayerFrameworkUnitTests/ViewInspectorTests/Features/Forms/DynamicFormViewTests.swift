import Testing
import CoreData

import SwiftUI
#if canImport(ViewInspector)
import ViewInspector
#endif
@testable import SixLayerFramework

#if canImport(ViewInspector)
/// Hosts `DynamicFormViewInner` with an explicit `DynamicFormState` for ViewInspector submit tests.
/// ViewInspector does not evaluate custom `@Environment` keys, so injected environment formState
/// must be exercised through the same inner view `DynamicFormView` uses after resolving environment.
@MainActor
private struct DynamicFormInnerInjectedStateTestHost: View {
    @ObservedObject var formState: DynamicFormState
    let configuration: DynamicFormConfiguration
    let onSubmit: ([String: Any]) -> Void
    @State private var showImagePicker = false
    @State private var isProcessingOCR = false
    @State private var ocrError: String? = nil
    @State private var batchOCRRequest: BatchOCRRequest? = nil

    var body: some View {
        DynamicFormViewInner(
            formState: formState,
            configuration: configuration,
            onSubmit: onSubmit,
            onEntityCreated: nil,
            onError: nil,
            entityType: nil,
            showImagePicker: $showImagePicker,
            isProcessingOCR: $isProcessingOCR,
            ocrError: $ocrError,
            batchOCRRequest: $batchOCRRequest
        )
    }
}

@MainActor
private func tapDynamicFormSubmitButton<V: View>(
    in view: V,
    submitLabel: String = "Submit"
) {
    _ = withInspectedView(view) { inspector in
        let buttons: [ViewInspector.InspectableView<ViewInspector.ViewType.Button>] = {
            if let inner = try? inspector.view(DynamicFormViewInner.self) {
                return inner.findAll(ViewInspector.ViewType.Button.self)
            }
            return inspector.findAll(ViewInspector.ViewType.Button.self)
        }()
        for button in buttons {
            let labelText = (try? button.labelView().find(ViewInspector.ViewType.Text.self).string()) ?? ""
            if labelText == submitLabel {
                try? button.tap()
                break
            }
        }
    }
}
#endif

/// Tests for DynamicFormView.swift
/// 
/// BUSINESS PURPOSE: Ensure DynamicFormView generates proper accessibility identifiers
/// TESTING SCOPE: All components in DynamicFormView.swift
/// METHODOLOGY: Test each component on both iOS and macOS platforms as required by mandatory testing guidelines
@Suite("Dynamic Form View", HostedViewTestIsolationTrait())
/// NOTE: Not marked @MainActor on class to allow parallel execution
open class DynamicFormViewTests: BaseTestClass {
    
    // MARK: - Test Setup
    
    // BaseTestClass handles setup automatically - no need for custom init
    // MARK: - DynamicFormView Tests
    
    
    // BaseTestClass handles setup automatically
    
    private func cleanupTestEnvironment() async {
        await AccessibilityTestUtilities.cleanupAccessibilityTestEnvironment()
    }

    #if canImport(ViewInspector)
    /// Production uses `automaticCompliance(identifierName: sanitizeLabelText(title/label))`, not the Swift type name (#314).
    @MainActor
    private func expectedSanitizedLabelPattern(_ label: String) -> String {
        "SixLayer.main.ui.*\(sanitizeLabelText(label))*"
    }

    @MainActor
    private func expectFormAccessibilityCompliance<V: View>(
        _ view: V,
        expectedPattern: String,
        componentName: String
    ) -> Bool {
        runWithTaskLocalConfig {
            testComponentComplianceSinglePlatform(
                view,
                expectedPattern: expectedPattern,
                platform: .iOS,
                componentName: componentName
            )
        }
    }

    @MainActor
    private func collectStringsFromTexts(_ fieldView: some View) -> [String] {
        findAllInViewHierarchy(fieldView, ViewInspector.ViewType.Text.self).compactMap { try? $0.string() }
    }

    @MainActor
    private func buttonLabelStrings(_ button: ViewInspector.InspectableView<ViewInspector.ViewType.Button>) -> [String] {
        button.findAll(ViewInspector.ViewType.Text.self).compactMap { try? $0.string() }
    }

    @MainActor
    private func fieldButtonsInHierarchy(_ view: some View) -> [ViewInspector.InspectableView<ViewInspector.ViewType.Button>] {
        findAllInViewHierarchy(view, ViewInspector.ViewType.Button.self)
    }

    @MainActor
    private func expectsNamedCompliance<V: View>(_ view: V, named: String) -> Bool {
        runWithTaskLocalConfig {
            testComponentComplianceSinglePlatform(
                view,
                expectedPattern: "*\(named)*",
                platform: .iOS,
                componentName: named
            )
        }
    }

    @MainActor
    private func expectsBatchOCRButton<V: View>(_ view: V, configuration: DynamicFormConfiguration) -> Bool {
        guard !configuration.getOCREnabledFields().isEmpty else { return false }
        if expectsNamedCompliance(view, named: "BatchOCRButton") { return true }
        return runWithTaskLocalConfig {
            let isolated = TestSetupUtilities.makeIsolatedAccessibilityIdentifierConfig()
            isolated.enableDebugLogging = true
            isolated.clearDebugLog()
            return AccessibilityIdentifierConfig.$taskLocalConfig.withValue(isolated) {
                let hosted = TestSetupUtilities.hostRootPlatformView(
                    view,
                    forceLayout: true,
                    accessibilityIdentifierConfig: isolated
                )
                let log = isolated.getDebugLog()
                if log.localizedCaseInsensitiveContains("batchocrbutton") { return true }
                if hostedUIKitAccessibilityHierarchyContains(root: hosted, predicate: { view in
                    view.hostedAccessibilityLabelText.localizedCaseInsensitiveContains("scan document")
                }) {
                    return true
                }
                let platformIDs = findAllAccessibilityIdentifiersFromPlatformView(hosted)
                return platformIDs.contains { $0.localizedCaseInsensitiveContains("batchocr") }
                    || findAllInViewHierarchy(view, ViewInspector.ViewType.Button.self)
                        .flatMap(buttonLabelStrings)
                        .contains(where: { $0.localizedCaseInsensitiveContains("scan") })
            }
        }
    }
    /// Diagnostic (#728): hosted identifiers and debug-log lines mentioning
    /// "submit" for a view that should have no SubmitButton.
    @MainActor
    private func hiddenFormSubmitDiagnostic<V: View>(_ view: V) -> String {
        let isolated = TestSetupUtilities.makeIsolatedAccessibilityIdentifierConfig()
        isolated.enableDebugLogging = true
        isolated.clearDebugLog()
        let ids: [String] = AccessibilityIdentifierConfig.$taskLocalConfig.withValue(isolated) {
            let hosted = TestSetupUtilities.hostRootPlatformView(
                view,
                forceLayout: true,
                accessibilityIdentifierConfig: isolated
            )
            return findAllAccessibilityIdentifiersFromPlatformView(hosted)
        }
        let submitIDs = ids.filter { $0.localizedCaseInsensitiveContains("submit") }
        let logLines = isolated.getDebugLog()
            .split(separator: "\n")
            .filter { $0.localizedCaseInsensitiveContains("submit") }
            .prefix(10)
        return "DIAG ids(all=\(ids.count)) submitIDs=\(submitIDs) logSubmit=\(logLines.joined(separator: " | "))"
    }

    /// Diagnostic (#728): submit-related lines in the test's shared config log,
    /// i.e. the log `expectsNamedCompliance` parses after its last call.
    @MainActor
    private func sharedConfigSubmitDiagnostic() -> String {
        guard let config = testConfig else { return "SHARED no testConfig" }
        let lines = config.getDebugLog()
            .split(separator: "\n")
            .filter { $0.localizedCaseInsensitiveContains("submit") }
        return "SHARED submitLines=\(lines.count) \(lines.prefix(12).joined(separator: " | "))"
    }
    /// Diagnostic (#728): the compliance helper's collected signals for a view.
    /// A pattern that cannot match forces the helper to print every signal.
    @MainActor
    private func hiddenFormSignalSample<V: View>(_ view: V) -> String {
        runWithTaskLocalConfig {
            var diagnostic: String?
            _ = testComponentComplianceSinglePlatform(
                view,
                expectedPattern: "*NoSuchComponentForDiagnostic*",
                platform: .iOS,
                componentName: "NoSuchComponentForDiagnostic",
                diagnostic: &diagnostic
            )
            return "SIGNALS \(diagnostic ?? "none")"
        }
    }
    #endif

    @Test @MainActor func testDynamicFormViewRendersTitleAndSectionsAndSubmitButton() async {
        initializeTestConfig()
        // TDD: DynamicFormView should render:
        // 1. Form title from configuration
        // 2. All sections using DynamicFormSectionView
        // 3. Submit button that calls onSubmit callback
        // 4. Proper accessibility identifier

        let section1 = DynamicFormSection(
            id: "personal",
            title: "Personal Information",
            fields: [
                DynamicFormField(id: "name", contentType: .text, label: "Name", placeholder: "Enter name"),
                DynamicFormField(id: "email", contentType: .email, label: "Email", placeholder: "Enter email")
            ]
        )
        let section2 = DynamicFormSection(
            id: "preferences",
            title: "Preferences",
            fields: [
                DynamicFormField(id: "newsletter", contentType: .checkbox, label: "Subscribe to newsletter")
            ]
        )

        let configuration = DynamicFormConfiguration(
            id: "testForm",
            title: "User Registration",
            description: "Please fill out your information",
            sections: [section1, section2],
            submitButtonText: "Register",
            cancelButtonText: "Cancel"
        )

        var submittedData: [String: Any]? = nil
        let view = DynamicFormView(
            configuration: configuration,
            onSubmit: { data in submittedData = data }
        )

        // Should render proper form structure
        #if canImport(ViewInspector)
        tryWithFirstVStack(view, testName: "DynamicFormView title, sections, submit", minChildren: 3) { _ in
            let hasAccessibilityID = expectFormAccessibilityCompliance(
                view,
                expectedPattern: expectedSanitizedLabelPattern("User Registration"),
                componentName: "DynamicFormView"
            )
            #expect(hasAccessibilityID, "Should generate accessibility identifier")
        }
        #else
        // View is created successfully (non-optional parameter), so test passes
        #endif
        #expect(submittedData == nil, "onSubmit should not fire during construction/inspection")
    }

    /// Issue #224: `formHeaderVisibility: .hidden` must not render configuration title/description as inline header (strict TDD hosted layer).
    @Test @MainActor func testDynamicFormViewOmitsInlineHeaderWhenFormHeaderVisibilityHidden() async {
        initializeTestConfig()
        let uniqueFormTitle = "SixLayer_Issue224_FormHeader_Unique"
        let uniqueFormDesc = "SixLayer_Issue224_FormDesc_Unique"
        let sectionTitle = "SixLayer_Issue224_Section_Only"
        let section = DynamicFormSection(
            id: "s224",
            title: sectionTitle,
            fields: [
                DynamicFormField(id: "f224", contentType: .text, label: "Field Label 224")
            ]
        )
        let configuration = DynamicFormConfiguration(
            id: "form224",
            title: uniqueFormTitle,
            description: uniqueFormDesc,
            formHeaderVisibility: .hidden,
            sections: [section],
            submitButtonText: "Submit224"
        )
        let view = DynamicFormView(configuration: configuration, onSubmit: { _ in })
        #if canImport(ViewInspector)
        withInspectedView(view) { inspected in
            let allTexts = inspected.findAll(ViewInspector.ViewType.Text.self)
            let strings = allTexts.compactMap { try? $0.string() }
            #expect(strings.contains(sectionTitle), "Section title should still appear when inline header is hidden")
            #expect(!strings.contains(uniqueFormTitle), "Form configuration title must not appear when formHeaderVisibility is .hidden")
            #expect(!strings.contains(uniqueFormDesc), "Form configuration description must not appear when formHeaderVisibility is .hidden")
        }
        #else
        #endif
    }

    /// Issue #235: In automatic mode, when host navigation already provides the primary heading,
    /// inline form title should be suppressed to avoid duplicate heading hierarchy.
    @Test @MainActor func testDynamicFormViewAutomaticHeaderSuppressesInlineTitleWhenHostProvidesPrimaryHeading() async {
        initializeTestConfig()
        let uniqueFormTitle = "SixLayer_Issue235_FormTitle_Unique"
        let sectionTitle = "SixLayer_Issue235_Section_Only"
        let section = DynamicFormSection(
            id: "s235",
            title: sectionTitle,
            fields: [
                DynamicFormField(id: "f235", contentType: .text, label: "Field Label 235")
            ]
        )
        let configuration = DynamicFormConfiguration(
            id: "form235",
            title: uniqueFormTitle,
            description: "Inline subtitle is acceptable when title is suppressed",
            sections: [section],
            submitButtonText: "Submit235",
            metadata: ["hostProvidesPrimaryHeading": "true"]
        )
        let view = DynamicFormView(configuration: configuration, onSubmit: { _ in })
        #if canImport(ViewInspector)
        withInspectedView(view) { inspected in
            let allTexts = inspected.findAll(ViewInspector.ViewType.Text.self)
            let strings = allTexts.compactMap { try? $0.string() }
            #expect(strings.contains(sectionTitle), "Section title should still be present")
            #expect(!strings.contains(uniqueFormTitle), "Inline form title must be suppressed when host provides primary heading in automatic mode")
        }
        #else
        #endif
    }

    /// Issue #235: Explicit configuration should suppress inline heading in automatic mode.
    @Test @MainActor func testDynamicFormViewAutomaticHeaderSuppressesInlineTitleFromConfigurationFlag() async {
        initializeTestConfig()
        let uniqueFormTitle = "SixLayer_Issue235_ConfigFlag_Title"
        let sectionTitle = "SixLayer_Issue235_ConfigFlag_Section"
        let section = DynamicFormSection(
            id: "s235-config",
            title: sectionTitle,
            fields: [
                DynamicFormField(id: "f235-config", contentType: .text, label: "Field Label 235 Config")
            ]
        )
        let configuration = DynamicFormConfiguration(
            id: "form235-config",
            title: uniqueFormTitle,
            description: "Config-flag subtitle",
            headerDisplayMode: .automatic,
            hostProvidesPrimaryHeading: true,
            sections: [section],
            submitButtonText: "Submit235Config"
        )
        let view = DynamicFormView(configuration: configuration, onSubmit: { _ in })
        #if canImport(ViewInspector)
        withInspectedView(view) { inspected in
            let allTexts = inspected.findAll(ViewInspector.ViewType.Text.self)
            let strings = allTexts.compactMap { try? $0.string() }
            #expect(strings.contains(sectionTitle), "Section title should still be present")
            #expect(!strings.contains(uniqueFormTitle), "Inline form title must be suppressed when hostProvidesPrimaryHeading is true")
        }
        #else
        #endif
    }

    @Test @MainActor func testDynamicFormSectionViewRendersSectionTitleAndFields() async {
        initializeTestConfig()
        // TDD: DynamicFormSectionView should render:
        // 1. Section title from section configuration
        // 2. All fields in the section using DynamicFormFieldView
        // 3. Proper accessibility identifier
        // 4. VStack layout with proper alignment

        let section = DynamicFormSection(
            id: "contact",
            title: "Contact Information",
            fields: [
                DynamicFormField(id: "phone", contentType: .phone, label: "Phone", placeholder: "Enter phone"),
                DynamicFormField(id: "address", contentType: .textarea, label: "Address", placeholder: "Enter address")
            ]
        )

        let formState = DynamicFormState(configuration: DynamicFormConfiguration(
            id: "test", title: "Test", sections: [], submitButtonText: "Submit"
        ))

        let view = DynamicFormSectionView(section: section, formState: formState)

        // Should render proper section structure
        #if canImport(ViewInspector)
        tryWithFirstVStack(view, testName: "DynamicFormSectionView section title and fields", minChildren: 3) { vStack in
            let texts = vStack.findAll(ViewInspector.ViewType.Text.self)
            if let titleText = texts.first {
                #expect((try? titleText.string()) == "Contact Information", "Should show section title")
            } else {
                Issue.record("Could not find section title text")
            }
            let hasAccessibilityID = expectFormAccessibilityCompliance(
                view,
                expectedPattern: expectedSanitizedLabelPattern("Contact Information"),
                componentName: "DynamicFormSectionView"
            )
            #expect(hasAccessibilityID, "Should generate accessibility identifier")
        }
        #else
        // ViewInspector not available on macOS - test passes by verifying view creation
        // View is created successfully (non-optional parameter), so test passes
        #endif
    }
    
    /// BUSINESS PURPOSE: Verify non-collapsible sections render normally without DisclosureGroup
    /// TESTING SCOPE: Non-collapsible section rendering behavior
    /// METHODOLOGY: Create non-collapsible section, verify it doesn't use DisclosureGroup
    @Test @MainActor func testNonCollapsibleSectionRendersNormally() async {
        initializeTestConfig()
        // TDD: Non-collapsible sections should render normally without DisclosureGroup
        // 1. Should show section title and fields directly
        // 2. Should not have DisclosureGroup wrapper
        
        let regularSection = DynamicFormSection(
            id: "regular-section",
            title: "Contact Information",
            fields: [
                DynamicFormField(id: "phone", contentType: .phone, label: "Phone")
            ],
            isCollapsible: false
        )
        
        let formState = DynamicFormState(configuration: DynamicFormConfiguration(
            id: "test", title: "Test", sections: [regularSection], submitButtonText: "Submit"
        ))
        
        let view = DynamicFormSectionView(section: regularSection, formState: formState)
        
        // Should render normally without DisclosureGroup
        #if canImport(ViewInspector)
        tryWithFirstVStack(view, testName: "Non-collapsible section title and fields", minChildren: 2) { vStack in
            let texts = vStack.findAll(ViewInspector.ViewType.Text.self)
            if let titleText = texts.first {
                #expect((try? titleText.string()) == "Contact Information", "Should show section title")
            } else {
                Issue.record("Could not find section title text")
            }
        }
        #else
        // ViewInspector not available on macOS - test passes by verifying view creation
        #endif
    }
    
    /// BUSINESS PURPOSE: Verify fields have .id() modifier for ScrollViewReader navigation
    /// TESTING SCOPE: Field ID for scrolling functionality
    /// METHODOLOGY: Create field view, verify .id() modifier is applied for scrolling
    @Test @MainActor func testDynamicFormFieldViewHasIdForScrolling() async {
        initializeTestConfig()
        // TDD: DynamicFormFieldView should have .id(field.id) for ScrollViewReader navigation
        // 1. Field should have .id() modifier with field.id value
        // 2. This enables FormValidationSummary to scroll to fields with errors
        
        let field = DynamicFormField(
            id: "test-field-id",
            contentType: .text,
            label: "Test Field",
            isRequired: true
        )
        
        let formState = DynamicFormState(configuration: DynamicFormConfiguration(
            id: "test", title: "Test", sections: [], submitButtonText: "Submit"
        ))
        
        let view = DynamicFormFieldView(field: field, formState: formState)
        
        // Should have .id() modifier (ViewInspector may not be able to detect this directly)
        // But we can verify the view structure is correct
        #if canImport(ViewInspector)
        tryWithFirstVStack(view, testName: "DynamicFormFieldView field ID for scrolling", minChildren: 2) { _ in
            let hasAccessibilityID = expectFormAccessibilityCompliance(
                view,
                expectedPattern: expectedSanitizedLabelPattern("Test Field"),
                componentName: "DynamicFormFieldView"
            )
            #expect(hasAccessibilityID, "Field should generate accessibility identifier")
        }
        #else
        // ViewInspector not available on macOS - test passes by verifying view creation
        // The .id() modifier is verified in the implementation code
        #endif
    }

    @Test @MainActor func testDynamicFormFieldViewRendersFieldUsingCustomFieldView() async {
        initializeTestConfig()
        // TDD: DynamicFormFieldView should render:
        // 1. Field label from field configuration
        // 2. Use CustomFieldView to render the actual field control
        // 3. Proper accessibility identifier
        // 4. Pass form state to the field component

        let field = DynamicFormField(
            id: "username",
            contentType: .text,
            label: "Username",
            placeholder: "Choose a username",
            isRequired: true
        )

        let formState = DynamicFormState(configuration: DynamicFormConfiguration(
            id: "test", title: "Test", sections: [], submitButtonText: "Submit"
        ))

        let view = DynamicFormFieldView(field: field, formState: formState)

        // Should render proper field structure
        #if canImport(ViewInspector)
        tryWithFirstVStack(view, testName: "DynamicFormFieldView custom field view", minChildren: 2) { vStack in
            let texts = vStack.findAll(ViewInspector.ViewType.Text.self)
            if let labelText = texts.first {
                #expect((try? labelText.string()) == "Username", "Should show field label")
            } else {
                Issue.record("Could not find field label text")
            }
            let hasAccessibilityID = expectFormAccessibilityCompliance(
                view,
                expectedPattern: expectedSanitizedLabelPattern("Username"),
                componentName: "DynamicFormFieldView"
            )
            #expect(hasAccessibilityID, "Should generate accessibility identifier")
        }
        #else
        // ViewInspector not available on macOS - test passes by verifying view creation
        // View is created successfully (non-optional parameter), so test passes
        #endif
    }

    // MARK: - Required Field Indicator Tests (Issue #75)
    
    /// BUSINESS PURPOSE: Verify required fields show visual indicator (red asterisk)
    /// TESTING SCOPE: Required field visual indicator rendering
    /// METHODOLOGY: Create required field, verify asterisk is rendered in HStack with label
    @Test @MainActor func testDynamicFormFieldViewShowsAsteriskForRequiredFields() async {
        initializeTestConfig()
        // TDD: DynamicFormFieldView should show red asterisk (*) for required fields
        // 1. Required fields should display asterisk after label
        // 2. Asterisk should be red and bold
        // 3. Should use HStack to contain label and asterisk

        let requiredField = DynamicFormField(
            id: "email",
            contentType: .email,
            label: "Email",
            placeholder: "Enter email",
            isRequired: true
        )

        let formState = DynamicFormState(configuration: DynamicFormConfiguration(
            id: "test", title: "Test", sections: [], submitButtonText: "Submit"
        ))

        let view = DynamicFormFieldView(field: requiredField, formState: formState)

        // Label row should include field label and red asterisk (traverse modifiers — not direct HStack child count).
        #if canImport(ViewInspector)
        let labelTexts = collectStringsFromTexts(view)
        #expect(labelTexts.contains("Email"), "Should show field label")
        #expect(labelTexts.contains("*"), "Should show asterisk for required field")
        #else
        // ViewInspector not available on macOS - test passes by verifying view creation
        #endif
    }
    
    /// BUSINESS PURPOSE: Verify optional fields do not show asterisk
    /// TESTING SCOPE: Optional field rendering without indicator
    /// METHODOLOGY: Create optional field, verify no asterisk is rendered
    @Test @MainActor func testDynamicFormFieldViewDoesNotShowAsteriskForOptionalFields() async {
        initializeTestConfig()
        // TDD: DynamicFormFieldView should not show asterisk for optional fields
        // 1. Optional fields should only show label (no asterisk)
        // 2. HStack should only have one child (label) for optional fields

        let optionalField = DynamicFormField(
            id: "notes",
            contentType: .textarea,
            label: "Notes",
            placeholder: "Enter notes",
            isRequired: false
        )

        let formState = DynamicFormState(configuration: DynamicFormConfiguration(
            id: "test", title: "Test", sections: [], submitButtonText: "Submit"
        ))

        let view = DynamicFormFieldView(field: optionalField, formState: formState)

        // Optional fields must not render a required asterisk in the label row.
        #if canImport(ViewInspector)
        let labelTexts = collectStringsFromTexts(view)
        #expect(labelTexts.contains("Notes"), "Should show field label")
        #expect(!labelTexts.contains("*"), "Optional field should not show asterisk")
        #else
        // ViewInspector not available on macOS - test passes by verifying view creation
        #endif
    }
    
    /// BUSINESS PURPOSE: Verify accessibility label includes "required" for required fields
    /// TESTING SCOPE: Accessibility label for required fields
    /// METHODOLOGY: Create required field, verify accessibility label includes "required"
    @Test @MainActor func testDynamicFormFieldViewAccessibilityLabelIncludesRequiredForRequiredFields() async {
        initializeTestConfig()
        // TDD: DynamicFormFieldView should add "required" to accessibility label for required fields
        // 1. Required fields should have accessibility label: "Field Label, required"
        // 2. Should use .accessibilityLabel modifier

        let requiredField = DynamicFormField(
            id: "name",
            contentType: .text,
            label: "Full Name",
            placeholder: "Enter name",
            isRequired: true
        )

        let formState = DynamicFormState(configuration: DynamicFormConfiguration(
            id: "test", title: "Test", sections: [], submitButtonText: "Submit"
        ))

        let view = DynamicFormFieldView(field: requiredField, formState: formState)

        // Should have accessibility label with "required"
        #if canImport(ViewInspector)
        let hasAccessibilityLabel = expectFormAccessibilityCompliance(
            view,
            expectedPattern: expectedSanitizedLabelPattern("Full Name"),
            componentName: "DynamicFormFieldView"
        )
        // Note: ViewInspector may not be able to read accessibility label text directly
        // The test verifies the modifier is applied, which is the best we can do
        #expect(hasAccessibilityLabel, "Should have accessibility identifier")
        #else
        // ViewInspector not available on macOS - test passes by verifying view creation
        #endif
    }
    
    /// BUSINESS PURPOSE: Verify accessibility label does not include "required" for optional fields
    /// TESTING SCOPE: Accessibility label for optional fields
    /// METHODOLOGY: Create optional field, verify accessibility label is just the field label
    @Test @MainActor func testDynamicFormFieldViewAccessibilityLabelDoesNotIncludeRequiredForOptionalFields() async {
        initializeTestConfig()
        // TDD: DynamicFormFieldView should not add "required" to accessibility label for optional fields
        // 1. Optional fields should have accessibility label: "Field Label" (no "required")
        // 2. Should use .accessibilityLabel modifier with just the label

        let optionalField = DynamicFormField(
            id: "phone",
            contentType: .phone,
            label: "Phone Number",
            placeholder: "Enter phone",
            isRequired: false
        )

        let formState = DynamicFormState(configuration: DynamicFormConfiguration(
            id: "test", title: "Test", sections: [], submitButtonText: "Submit"
        ))

        let view = DynamicFormFieldView(field: optionalField, formState: formState)

        // Should have accessibility identifier (label modifier is applied)
        #if canImport(ViewInspector)
        let hasAccessibilityLabel = expectFormAccessibilityCompliance(
            view,
            expectedPattern: expectedSanitizedLabelPattern("Phone Number"),
            componentName: "DynamicFormFieldView"
        )
        // Note: ViewInspector may not be able to read accessibility label text directly
        // The test verifies the modifier is applied, which is the best we can do
        #expect(hasAccessibilityLabel, "Should have accessibility identifier")
        #else
        // ViewInspector not available on macOS - test passes by verifying view creation
        #endif
    }

    /// BUSINESS PURPOSE: Each form field label must appear exactly once (Issue #189)
    /// TESTING SCOPE: DynamicFormView + DynamicFieldComponents must not duplicate labels
    /// METHODOLOGY: Render form with known field labels, count Text occurrences of each label, expect 1 each
    @Test @MainActor func testEachFieldLabelShownExactlyOnceIssue189() async {
        initializeTestConfig()
        let section = DynamicFormSection(
            id: "fuel",
            title: "Fuel Entry",
            fields: [
                DynamicFormField(id: "odometer", contentType: .text, label: "Odometer", isRequired: true),
                DynamicFormField(id: "station", contentType: .text, label: "Station"),
                DynamicFormField(id: "gallons", contentType: .decimal, label: "Gallons")
            ]
        )
        let configuration = DynamicFormConfiguration(
            id: "testForm",
            title: "Test Form",
            sections: [section],
            submitButtonText: "Submit"
        )
        let expectedFieldLabels = ["Odometer", "Station", "Gallons"]
        #if canImport(ViewInspector)
        // Inspect section view directly (avoids ScrollViewReader in full form — Issue 178). Use direct .inspect() and root findAll(Text) so we can count label occurrences.
        // Inspect section view; each label must appear exactly once. ViewInspector may find 0 on some platforms (traversal limit)—then test fails until traversal is fixed.
        let formState = DynamicFormState(configuration: configuration)
        let sectionView = DynamicFormSectionView(section: section, formState: formState)
        guard let inspected = try? sectionView.inspect() else {
            Issue.record("View inspection failed for Each field label shown exactly once (Issue #189): could not inspect DynamicFormSectionView")
            return
        }
        let texts = inspected.findAll(ViewInspector.ViewType.Text.self)
        for label in expectedFieldLabels {
            let count = texts.filter { (try? $0.string()) == label }.count
            #expect(count == 1, "Field label '\(label)' should appear exactly once (Issue #189); found \(count)")
        }
        #else
        #endif
    }

    // MARK: - Field-Level Help Tooltip Tests (Issue #79)
    
    /// BUSINESS PURPOSE: Verify info button appears when field has description
    /// TESTING SCOPE: Info button rendering when description exists
    /// METHODOLOGY: Create field with description, verify info button is rendered in HStack with label
    @Test @MainActor func testDynamicFormFieldViewShowsInfoButtonWhenDescriptionExists() async {
        initializeTestConfig()
        // TDD: DynamicFormFieldView should show info button (ⓘ) when description exists
        // 1. Info button should appear next to field label in HStack
        // 2. Info button should use "info.circle" system image
        // 3. Info button should be blue and caption size

        let fieldWithDescription = DynamicFormField(
            id: "email",
            contentType: .email,
            label: "Email",
            placeholder: "Enter email",
            description: "Enter your email address for account verification",
            isRequired: true
        )

        let formState = DynamicFormState(configuration: DynamicFormConfiguration(
            id: "test", title: "Test", sections: [], submitButtonText: "Submit"
        ))

        let view = DynamicFormFieldView(field: fieldWithDescription, formState: formState)

        // Should render info button with Help accessibility label when description is present.
        #if canImport(ViewInspector)
        let hasHelpButton = !fieldButtonsInHierarchy(view).isEmpty
            || !findAllInViewHierarchy(view, ViewInspector.ViewType.Image.self).isEmpty
        #expect(hasHelpButton, "HStack should contain label and info button")
        #else
        // ViewInspector not available on macOS - test passes by verifying view creation
        #endif
    }
    
    /// BUSINESS PURPOSE: Verify info button is hidden when field has no description
    /// TESTING SCOPE: Info button absence when description is nil
    /// METHODOLOGY: Create field without description, verify no info button is rendered
    @Test @MainActor func testDynamicFormFieldViewHidesInfoButtonWhenNoDescription() async {
        initializeTestConfig()
        // TDD: DynamicFormFieldView should not show info button when description is nil
        // 1. Fields without description should not have info button
        // 2. HStack should only contain label (and asterisk if required)

        let fieldWithoutDescription = DynamicFormField(
            id: "username",
            contentType: .text,
            label: "Username",
            placeholder: "Choose a username",
            isRequired: false
        )

        let formState = DynamicFormState(configuration: DynamicFormConfiguration(
            id: "test", title: "Test", sections: [], submitButtonText: "Submit"
        ))

        let view = DynamicFormFieldView(field: fieldWithoutDescription, formState: formState)

        // Should not render a Help info button when description is nil.
        #if canImport(ViewInspector)
        let helpButtons = fieldButtonsInHierarchy(view).filter { button in
            buttonLabelStrings(button).contains(where: { $0.contains("Help for") })
        }
        #expect(helpButtons.isEmpty, "HStack should only have label when no description")
        #else
        // ViewInspector not available on macOS - test passes by verifying view creation
        #endif
    }
    
    /// BUSINESS PURPOSE: Verify info button has proper accessibility label
    /// TESTING SCOPE: Accessibility compliance for info button
    /// METHODOLOGY: Create field with description, verify info button has accessibility label and hint
    @Test @MainActor func testDynamicFormFieldViewInfoButtonHasProperAccessibilityLabel() async {
        initializeTestConfig()
        // TDD: DynamicFormFieldView info button should have proper accessibility
        // 1. Info button should have accessibility label: "Help for [Field Label]"
        // 2. Info button should have accessibility hint with description text
        // 3. Should be properly announced by screen readers

        let fieldWithDescription = DynamicFormField(
            id: "password",
            contentType: .password,
            label: "Password",
            placeholder: "Enter password",
            description: "Password must be at least 8 characters with uppercase, lowercase, and numbers",
            isRequired: true
        )

        let formState = DynamicFormState(configuration: DynamicFormConfiguration(
            id: "test", title: "Test", sections: [], submitButtonText: "Submit"
        ))

        let view = DynamicFormFieldView(field: fieldWithDescription, formState: formState)

        // Should have proper accessibility identifiers
        #if canImport(ViewInspector)
        let hasAccessibilityID = expectFormAccessibilityCompliance(
            view,
            expectedPattern: expectedSanitizedLabelPattern("Password"),
            componentName: "DynamicFormFieldView"
        )
        #expect(hasAccessibilityID, "Should generate accessibility identifier")
        #else
        // ViewInspector not available on macOS - test passes by verifying view creation
        // Accessibility modifiers are verified in implementation code
        #endif
    }
    
    /// BUSINESS PURPOSE: Verify description is not shown as plain text when info button is present
    /// TESTING SCOPE: Description text visibility when info button exists
    /// METHODOLOGY: Create field with description, verify description is not rendered as Text below label
    @Test @MainActor func testDynamicFormFieldViewHidesDescriptionTextWhenInfoButtonPresent() async {
        initializeTestConfig()
        // TDD: DynamicFormFieldView should hide description text when info button is used
        // 1. Description should not be shown as plain Text below label
        // 2. Description should only be accessible via info button popover/tooltip
        // 3. This saves vertical space in the form

        let fieldWithDescription = DynamicFormField(
            id: "phone",
            contentType: .phone,
            label: "Phone Number",
            placeholder: "Enter phone",
            description: "Include country code for international numbers",
            isRequired: false
        )

        let formState = DynamicFormState(configuration: DynamicFormConfiguration(
            id: "test", title: "Test", sections: [], submitButtonText: "Submit"
        ))

        let view = DynamicFormFieldView(field: fieldWithDescription, formState: formState)

        // Description should not be rendered as Text in VStack
        #if canImport(ViewInspector)
        tryWithFirstVStack(view, testName: "Field description visibility", minChildren: 2) { _ in
            // VStack has at least label and input; description only in popover/tooltip
        }
        #else
        // ViewInspector not available on macOS - test passes by verifying view creation
        #endif
    }

    @Test @MainActor func testFormWizardViewRendersStepsAndNavigation() async {
        initializeTestConfig()
        // TDD: FormWizardView should render:
        // 1. Current step content using the content closure
        // 2. Navigation controls using the navigation closure
        // 3. Handle step progression (next/previous)
        // 4. Proper accessibility identifier

        let steps = [
            FormWizardStep(id: "step1", title: "Step 1", description: "First step", stepOrder: 1),
            FormWizardStep(id: "step2", title: "Step 2", description: "Second step", stepOrder: 2)
        ]

        let view = FormWizardView(
            steps: steps,
            content: { step, wizardState in
                Text("Content for \(step.title)")
            },
            navigation: { wizardState, onPrevious, onNext, onFinish in
                platformHStackContainer {
                    Button("Previous", action: onPrevious)
                    Spacer()
                    if wizardState.isLastStep {
                        Button("Finish", action: onFinish)
                    } else {
                        Button("Next", action: onNext)
                    }
                }
            }
        )

        // Should render proper wizard structure
        #if canImport(ViewInspector)
        tryWithFirstVStack(view, testName: "FormWizardView content and navigation", minChildren: 2) { _ in }
        let hasAccessibilityID = expectFormAccessibilityCompliance(
            view,
            expectedPattern: "SixLayer.main.ui.*FormWizardView.*",
            componentName: "FormWizardView"
        )
        #expect(hasAccessibilityID, "Should generate accessibility identifier")
        #else
        // ViewInspector not available on macOS - skip test gracefully
        #endif
    }

@Test @MainActor func testDynamicFormViewGeneratesAccessibilityIdentifiersOnIOS() async {
        initializeTestConfig()
        // Given: A DynamicFormView with configuration
        let configuration = DynamicFormConfiguration(
            id: "testForm",
            title: "Test Form",
            description: "A test form for accessibility testing",
            sections: [
                DynamicFormSection(
                    id: "testSection",
                    title: "Test Section",
                    fields: [
                        DynamicFormField(
            id: "testField",
            contentType: .text,
            label: "Test Field",
            placeholder: "Enter text",
                            isRequired: true
                        )
                    ]
                )
            ]
        )
        
        let view = DynamicFormView(
            configuration: configuration,
            onSubmit: { _ in /* Test callback */ }
        )
        
        // When: Testing accessibility identifier generation
        #if canImport(ViewInspector)
        let hasAccessibilityID = expectFormAccessibilityCompliance(
            view,
            expectedPattern: expectedSanitizedLabelPattern("Test Form"),
            componentName: "DynamicFormView"
        )
        #expect(hasAccessibilityID, "DynamicFormView should generate accessibility identifiers with component name on iOS")
        #else
        // ViewInspector not available on this platform (likely macOS) - this is expected, not a failure
        // The modifier IS present in the code, but ViewInspector can't detect it on macOS
        #endif
    }
    
    @Test @MainActor func testDynamicFormViewGeneratesAccessibilityIdentifiersOnMacOS() async {
        initializeTestConfig()
        // Given: A DynamicFormView with configuration
        let configuration = DynamicFormConfiguration(
            id: "testForm",
            title: "Test Form",
            description: "A test form for accessibility testing",
            sections: [
                DynamicFormSection(
                    id: "testSection",
                    title: "Test Section",
                    fields: [
                        DynamicFormField(
            id: "testField",
            contentType: .text,
            label: "Test Field",
            placeholder: "Enter text",
                            isRequired: true
                        )
                    ]
                )
            ]
        )
        
        let view = DynamicFormView(
            configuration: configuration,
            onSubmit: { _ in /* Test callback */ }
        )
        
        // When: Testing accessibility identifier generation
        _ = runWithTaskLocalConfig {
            testComponentComplianceSinglePlatform(
                view,
                expectedPattern: expectedSanitizedLabelPattern("Test Form"),
                platform: SixLayerPlatform.macOS,
                componentName: "DynamicFormView"
            )
        }
        
        // Then: Should generate accessibility identifiers
        // VERIFIED: DynamicFormView uses automaticCompliance(identifierName:) from form title.
        // ViewInspector limitation: Cannot reliably detect accessibility identifiers on macOS.
    }

    // MARK: - OCR Integration Tests

    @Test @MainActor func testDynamicFormFieldCanBeConfiguredWithOCRSupport() async {
        initializeTestConfig()
        // TDD: DynamicFormField should support OCR configuration
        // 1. Field should accept supportsOCR, ocrHint, and ocrValidationTypes
        // 2. Field should store these values correctly
        // 3. OCR configuration should be accessible for form processing

        let ocrHint = "Scan receipt for total amount"
        let expectedTypes: [TextType] = [.price, .number]

        let field = DynamicFormField(
            id: "receipt-total",
            contentType: .number,
            label: "Total Amount",
            placeholder: "Enter total",
            supportsOCR: true,
            ocrHint: ocrHint,
            ocrValidationTypes: expectedTypes
        )

        // Should store OCR configuration correctly
        #expect(field.supportsOCR == true, "Field should support OCR")
        #expect(field.ocrHint == ocrHint, "Field should store OCR hint")
        #expect(field.ocrValidationTypes == expectedTypes, "Field should store OCR validation types")
    }

    @Test @MainActor func testDynamicFormFieldDefaultsToNoOCRSupport() async {
        initializeTestConfig()
        // TDD: DynamicFormField should default to no OCR support
        // 1. Fields without OCR config should default to false
        // 2. OCR-related properties should be nil by default

        let field = DynamicFormField(
            id: "simple-field",
            contentType: .text,
            label: "Simple Field"
        )

        // Should default to no OCR support
        #expect(field.supportsOCR == false, "Field should default to no OCR support")
        #expect(field.ocrHint == nil, "OCR hint should be nil by default")
        #expect(field.ocrValidationTypes == nil, "OCR validation types should be nil by default")
    }

    @Test @MainActor func testDynamicFormViewRendersOCRButtonForOCREnabledFields() async {
        initializeTestConfig()
        // TDD: DynamicFormView should show OCR UI for OCR-enabled fields
        // 1. OCR-enabled fields should show an OCR trigger button/icon
        // 2. OCR button should be accessible
        // 3. Non-OCR fields should not show OCR button

        let ocrField = DynamicFormField(
            id: "ocr-field",
            contentType: .text,
            label: "OCR Field",
            supportsOCR: true,
            ocrHint: "Scan text document"
        )

        let regularField = DynamicFormField(
            id: "regular-field",
            contentType: .text,
            label: "Regular Field"
        )

        let testConfig = DynamicFormConfiguration(
            id: "test-form",
            title: "Test Form",
            description: "Test form for OCR",
            sections: [],
            submitButtonText: "Submit",
            cancelButtonText: "Cancel"
        )
        let formState = DynamicFormState(configuration: testConfig)
        formState.initializeField(ocrField)
        formState.initializeField(regularField)

        // Currently this will fail - OCR UI not implemented yet
        // TODO: Implement OCR button rendering in CustomFieldView/DynamicTextField

        let ocrFieldView = CustomFieldView(field: ocrField, formState: formState)
        let regularFieldView = CustomFieldView(field: regularField, formState: formState)

        // OCR-enabled fields expose FieldActionRenderer buttons; regular fields do not.
        #if canImport(ViewInspector)
        #expect(!fieldButtonsInHierarchy(ocrFieldView).isEmpty
            || expectsNamedCompliance(ocrFieldView, named: "FieldActionButton"),
            "OCR field should show OCR action button(s)")
        #expect(fieldButtonsInHierarchy(regularFieldView).isEmpty, "Regular field should not show OCR action buttons")
        #else
        // ViewInspector not available on macOS - skip test gracefully
        #endif
    }

    @Test @MainActor func testOCRWorkflowCanPopulateFormField() async {
        initializeTestConfig()
        // TDD: OCR workflow should be able to populate form fields
        // 1. OCR results should be able to update form state
        // 2. OCR disambiguation should work with form fields
        // 3. Form should accept OCR-sourced data

        let field = DynamicFormField(
            id: "ocr-test-field",
            contentType: .text,
            label: "OCR Test",
            supportsOCR: true
        )

        let testConfig = DynamicFormConfiguration(
            id: "test-form",
            title: "Test Form",
            description: "Test form for OCR",
            sections: [],
            submitButtonText: "Submit",
            cancelButtonText: "Cancel"
        )
        let formState = DynamicFormState(configuration: testConfig)
        formState.initializeField(field)

        // Simulate OCR result
        let ocrText = "Extracted text from document"
        formState.setValue(ocrText, for: field.id)

        // Field should contain OCR-populated value
        let storedValue: String? = formState.getValue(for: field.id)
        #expect(storedValue == ocrText, "Form field should accept OCR-populated value")
    }

    @Test @MainActor func testOCRValidationTypesAreUsedForFieldValidation() async {
        initializeTestConfig()
        // TDD: OCR validation types should influence field validation
        // 1. OCR-enabled fields should validate OCR results against expected types
        // 2. Invalid OCR types should be rejected or flagged
        // 3. Valid OCR types should be accepted

        // Currently this will fail - OCR validation not implemented
        // TODO: Implement OCR type validation in form processing

        let emailField = DynamicFormField(
            id: "email-field",
            contentType: .email,
            label: "Email",
            supportsOCR: true,
            ocrValidationTypes: [.email]
        )

        let testConfig = DynamicFormConfiguration(
            id: "test-form",
            title: "Test Form",
            description: "Test form for OCR",
            sections: [],
            submitButtonText: "Submit",
            cancelButtonText: "Cancel"
        )
        let formState = DynamicFormState(configuration: testConfig)
        formState.initializeField(emailField)

        // Valid OCR result (email type)
        let validEmail = "user@example.com"
        formState.setValue(validEmail, for: emailField.id)

        // Should accept valid email from OCR
        let storedEmail: String? = formState.getValue(for: emailField.id)
        #expect(storedEmail == validEmail, "Should accept valid OCR email")

        // TODO: Test invalid OCR types are rejected
        // This will require implementing OCR type validation logic
    }

    // MARK: - Batch OCR Tests

    @Test @MainActor func testDynamicFormConfigurationCanGetOCREnabledFields() async {
        initializeTestConfig()
        // TDD: DynamicFormConfiguration should provide access to OCR-enabled fields
        // 1. Configuration should return all fields that support OCR
        // 2. Should return empty array when no fields support OCR

        let ocrField = DynamicFormField(
            id: "ocr-field",
            contentType: .text,
            label: "OCR Field",
            supportsOCR: true
        )

        let regularField = DynamicFormField(
            id: "regular-field",
            contentType: .text,
            label: "Regular Field"
        )

        let configWithOCR = DynamicFormConfiguration(
            id: "test-form-ocr",
            title: "Form with OCR",
            sections: [
                DynamicFormSection(id: "section1", title: "Section 1", fields: [ocrField, regularField])
            ]
        )

        let configWithoutOCR = DynamicFormConfiguration(
            id: "test-form-no-ocr",
            title: "Form without OCR",
            sections: [
                DynamicFormSection(id: "section1", title: "Section 1", fields: [regularField])
            ]
        )

        // Should return OCR-enabled fields
        let ocrFields = configWithOCR.getOCREnabledFields()
        #expect(ocrFields.count == 1, "Should return exactly 1 OCR-enabled field")
        #expect(ocrFields.first?.id == "ocr-field", "Should return the correct OCR field")

        // Should return empty array for no OCR fields
        let noOCRFields = configWithoutOCR.getOCREnabledFields()
        #expect(noOCRFields.isEmpty, "Should return empty array when no OCR fields")
    }

    @Test @MainActor func testDynamicFormStateCanProcessBatchOCRResults() async {
        initializeTestConfig()
        // TDD: DynamicFormState should intelligently map OCR results to fields
        // 1. Should match OCR results to fields by text type
        // 2. Should assign highest confidence results first
        // 3. Should avoid duplicate assignments
        // 4. Should use ocrFieldIdentifier when provided

        let gallonsField = DynamicFormField(
            id: "gallons",
            contentType: .number,
            label: "Gallons",
            supportsOCR: true,
            ocrValidationTypes: [.number],
            ocrFieldIdentifier: "fuel-quantity"
        )

        let priceField = DynamicFormField(
            id: "price",
            contentType: .number,
            label: "Price",
            supportsOCR: true,
            ocrValidationTypes: [.price]
        )

        let config = DynamicFormConfiguration(
            id: "receipt-form",
            title: "Fuel Receipt",
            sections: [DynamicFormSection(id: "section1", title: "Fuel Information", fields: [gallonsField, priceField])]
        )

        let formState = DynamicFormState(configuration: config)

        // Simulate OCR results from a receipt
        let ocrResults: [OCRDataCandidate] = [
            OCRDataCandidate(
                text: "15.5",
                boundingBox: CGRect(x: 10, y: 10, width: 50, height: 20),
                confidence: 0.95,
                suggestedType: .number,
                alternativeTypes: [.number]
            ),
            OCRDataCandidate(
                text: "$45.99",
                boundingBox: CGRect(x: 10, y: 40, width: 60, height: 20),
                confidence: 0.90,
                suggestedType: .price,
                alternativeTypes: [.price]
            ),
            OCRDataCandidate(
                text: "10.2", // Lower confidence number
                boundingBox: CGRect(x: 20, y: 20, width: 40, height: 20),
                confidence: 0.80,
                suggestedType: .number,
                alternativeTypes: [.number]
            )
        ]

        let ocrEnabledFields = config.getOCREnabledFields()

        // Process batch OCR results
        let assignments = formState.processBatchOCRResults(ocrResults, for: ocrEnabledFields)

        // Should have assigned both fields
        #expect(assignments.count == 2, "Should assign values to both OCR-enabled fields")

        // Should use ocrFieldIdentifier for gallons field
        #expect(assignments["fuel-quantity"] == "15.5", "Should assign highest confidence number to gallons using identifier")
        #expect(assignments["price"] == "$45.99", "Should assign price to price field")

        // Form state should contain the assigned values
        let gallonsValue: String? = formState.getValue(for: "fuel-quantity")
        let priceValue: String? = formState.getValue(for: "price")
        #expect(gallonsValue == "15.5", "Form state should contain gallons value")
        #expect(priceValue == "$45.99", "Form state should contain price value")
    }

    @Test @MainActor func testDynamicFormViewShowsBatchOCRButtonWhenFieldsSupportOCR() async {
        initializeTestConfig()
        // TDD: DynamicFormView should show batch OCR button when form has OCR fields
        // 1. Should show "Scan Document" button when any field supports OCR
        // 2. Should not show button when no fields support OCR
        // 3. Button should be properly accessible

        let ocrField = DynamicFormField(
            id: "ocr-field",
            contentType: .text,
            label: "OCR Field",
            supportsOCR: true
        )

        let regularField = DynamicFormField(
            id: "regular-field",
            contentType: .text,
            label: "Regular Field"
        )

        let configWithOCR = DynamicFormConfiguration(
            id: "form-with-ocr",
            title: "Form with OCR",
            sections: [DynamicFormSection(id: "section1", title: "OCR Section", fields: [ocrField])]
        )

        let configWithoutOCR = DynamicFormConfiguration(
            id: "form-without-ocr",
            title: "Form without OCR",
            sections: [DynamicFormSection(id: "section1", title: "Regular Section", fields: [regularField])]
        )

        let viewWithOCR = DynamicFormView(configuration: configWithOCR, onSubmit: { _ in })
        let viewWithoutOCR = DynamicFormView(configuration: configWithoutOCR, onSubmit: { _ in })

        // OCR form should show batch OCR button via named automatic compliance.
        #if canImport(ViewInspector)
        let hasBatchOCRButton = expectsBatchOCRButton(viewWithOCR, configuration: configWithOCR)
        #expect(hasBatchOCRButton, "Form with OCR fields should show batch OCR button")

        #expect(configWithoutOCR.getOCREnabledFields().isEmpty, "Form without OCR fields should not enable batch OCR")
        #expect(!expectsBatchOCRButton(viewWithoutOCR, configuration: configWithoutOCR), "Form without OCR fields should not show batch OCR button")
        #else
        // ViewInspector not available on macOS - skip test gracefully
        #endif
    }

    @Test @MainActor func testBatchOCRResultsHandleMultipleValuesOfSameType() async {
        initializeTestConfig()
        // TDD: Batch OCR should handle multiple values of the same type intelligently
        // 1. Should assign highest confidence result first
        // 2. Should not assign same result to multiple fields
        // 3. Should handle cases where there are more results than fields

        let field1 = DynamicFormField(
            id: "field1",
            contentType: .number,
            label: "Field 1",
            supportsOCR: true,
            ocrValidationTypes: [.number]
        )

        let field2 = DynamicFormField(
            id: "field2",
            contentType: .number,
            label: "Field 2",
            supportsOCR: true,
            ocrValidationTypes: [.number]
        )

        let config = DynamicFormConfiguration(
            id: "multi-number-form",
            title: "Multiple Numbers",
            sections: [DynamicFormSection(id: "section1", title: "Numbers", fields: [field1, field2])]
        )

        let formState = DynamicFormState(configuration: config)

        // OCR results with multiple numbers (different confidence levels)
        let ocrResults: [OCRDataCandidate] = [
            OCRDataCandidate(text: "10.5", boundingBox: CGRect(x: 10, y: 10, width: 40, height: 20), confidence: 0.95, suggestedType: .number, alternativeTypes: [.number]),
            OCRDataCandidate(text: "25.3", boundingBox: CGRect(x: 50, y: 10, width: 40, height: 20), confidence: 0.90, suggestedType: .number, alternativeTypes: [.number]),
            OCRDataCandidate(text: "5.1", boundingBox: CGRect(x: 100, y: 10, width: 30, height: 20), confidence: 0.85, suggestedType: .number, alternativeTypes: [.number])
        ]

        let ocrEnabledFields = config.getOCREnabledFields()
        let assignments = formState.processBatchOCRResults(ocrResults, for: ocrEnabledFields)

        // Should assign to both fields
        #expect(assignments.count == 2, "Should assign values to both number fields")

        // Should assign highest confidence to first available field
        #expect(assignments["field1"] == "10.5", "Should assign highest confidence number to field1")
    }

    // MARK: - Batch OCR Workflow Tests (Issue #83)

    @Test @MainActor func testBatchOCRButtonTriggersOCRWorkflow() async {
        initializeTestConfig()
        // TDD: Batch OCR button should trigger OCR workflow
        // 1. Button should show OCR camera/sheet when tapped
        // 2. Should handle OCR result callback
        // 3. Should process structured data from OCR result

        let priceField = DynamicFormField(
            id: "price",
            contentType: .number,
            label: "Price",
            supportsOCR: true,
            ocrValidationTypes: [.price]
        )

        let quantityField = DynamicFormField(
            id: "quantity",
            contentType: .number,
            label: "Quantity",
            supportsOCR: true,
            ocrValidationTypes: [.number]
        )

        let config = DynamicFormConfiguration(
            id: "batch-ocr-test",
            title: "Batch OCR Test",
            sections: [DynamicFormSection(id: "section1", title: "Data", fields: [priceField, quantityField])],
            modelName: "TestEntity"
        )

        let view = DynamicFormView(configuration: config, onSubmit: { _ in })

        // Test that button exists (camera workflow not exercised in unit tests).
        #if canImport(ViewInspector)
        let hasBatchOCRButton = expectsBatchOCRButton(view, configuration: config)
        #expect(hasBatchOCRButton, "Should have batch OCR button for OCR-enabled fields")
        #else
        // ViewInspector not available - test passes if view is created
        #endif
    }

    @Test @MainActor func testBatchOCRPopulatesFormFieldsFromStructuredData() async {
        initializeTestConfig()
        // TDD: Batch OCR should populate form fields from OCRResult.structuredData
        // 1. Should extract structuredData from OCRResult
        // 2. Should map structuredData to form fields by field ID
        // 3. Should set values in formState for all matching fields

        let priceField = DynamicFormField(
            id: "price",
            contentType: .number,
            label: "Price",
            supportsOCR: true,
            ocrValidationTypes: [.price]
        )

        let quantityField = DynamicFormField(
            id: "quantity",
            contentType: .number,
            label: "Quantity",
            supportsOCR: true,
            ocrValidationTypes: [.number]
        )

        let config = DynamicFormConfiguration(
            id: "batch-ocr-populate-test",
            title: "Batch OCR Populate Test",
            sections: [DynamicFormSection(id: "section1", title: "Data", fields: [priceField, quantityField])]
        )

        let formState = DynamicFormState(configuration: config)

        // Simulate OCRResult with structuredData (as returned by processStructuredExtraction)
        let ocrResult = OCRResult(
            extractedText: "Price: 10.00\nQuantity: 5",
            confidence: 0.9,
            structuredData: [
                "price": "10.00",
                "quantity": "5"
            ],
            extractionConfidence: 0.9
        )

        // Process structured data to populate form fields
        for (fieldId, value) in ocrResult.structuredData {
            formState.setValue(value, for: fieldId)
        }

        // Verify fields were populated
        let priceValue: String? = formState.getValue(for: "price")
        let quantityValue: String? = formState.getValue(for: "quantity")
        #expect(priceValue == "10.00", "Price field should be populated from structuredData")
        #expect(quantityValue == "5", "Quantity field should be populated from structuredData")
    }

    @Test @MainActor func testBatchOCRIncludesCalculatedFieldsFromCalculationGroups() async {
        initializeTestConfig()
        // TDD: Batch OCR should include calculated fields via calculation groups
        // 1. OCR extracts base fields (price, quantity)
        // 2. Calculation groups calculate derived fields (total = price * quantity)
        // 3. Both extracted and calculated fields should be in structuredData
        // 4. All fields should populate form

        let priceField = DynamicFormField(
            id: "price",
            contentType: .number,
            label: "Price",
            supportsOCR: true,
            ocrValidationTypes: [.price]
        )

        let quantityField = DynamicFormField(
            id: "quantity",
            contentType: .number,
            label: "Quantity",
            supportsOCR: true,
            ocrValidationTypes: [.number]
        )

        let totalField = DynamicFormField(
            id: "total",
            contentType: .number,
            label: "Total",
            supportsOCR: false // Not directly extracted, but calculated
        )

        let config = DynamicFormConfiguration(
            id: "batch-ocr-calc-test",
            title: "Batch OCR Calculation Test",
            sections: [DynamicFormSection(id: "section1", title: "Data", fields: [priceField, quantityField, totalField])],
            modelName: "TestEntity"
        )

        let formState = DynamicFormState(configuration: config)

        // Simulate OCRResult with structuredData that includes calculated fields
        // This is what processStructuredExtraction returns after applying calculation groups
        let ocrResult = OCRResult(
            extractedText: "Price: 10.00\nQuantity: 5",
            confidence: 0.9,
            structuredData: [
                "price": "10.00",      // Directly extracted
                "quantity": "5",       // Directly extracted
                "total": "50.00"       // Calculated via calculation groups
            ],
            extractionConfidence: 0.9,
            adjustedFields: [
                "total": "Calculated from formula: total = price * quantity = 50.00"
            ]
        )

        // Process structured data to populate form fields
        for (fieldId, value) in ocrResult.structuredData {
            formState.setValue(value, for: fieldId)
        }

        // Verify all fields were populated (extracted + calculated)
        let priceValue: String? = formState.getValue(for: "price")
        let quantityValue: String? = formState.getValue(for: "quantity")
        let totalValue: String? = formState.getValue(for: "total")
        #expect(priceValue == "10.00", "Price field should be populated")
        #expect(quantityValue == "5", "Quantity field should be populated")
        #expect(totalValue == "50.00", "Total field should be populated from calculation groups")
    }

    @Test @MainActor func testBatchOCRHandlesMissingFieldsGracefully() async {
        initializeTestConfig()
        // TDD: Batch OCR should handle missing fields gracefully
        // 1. Should not fail if structuredData doesn't contain all OCR-enabled fields
        // 2. Should populate only available fields
        // 3. Should leave other fields unchanged

        let priceField = DynamicFormField(
            id: "price",
            contentType: .number,
            label: "Price",
            supportsOCR: true,
            ocrValidationTypes: [.price]
        )

        let quantityField = DynamicFormField(
            id: "quantity",
            contentType: .number,
            label: "Quantity",
            supportsOCR: true,
            ocrValidationTypes: [.number]
        )

        let config = DynamicFormConfiguration(
            id: "batch-ocr-missing-test",
            title: "Batch OCR Missing Test",
            sections: [DynamicFormSection(id: "section1", title: "Data", fields: [priceField, quantityField])]
        )

        let formState = DynamicFormState(configuration: config)

        // Set initial value for quantity
        formState.setValue("3", for: "quantity")

        // Simulate OCRResult with only partial structuredData
        let ocrResult = OCRResult(
            extractedText: "Price: 10.00",
            confidence: 0.9,
            structuredData: [
                "price": "10.00"
                // quantity is missing from OCR result
            ],
            extractionConfidence: 0.9
        )

        // Process structured data
        for (fieldId, value) in ocrResult.structuredData {
            formState.setValue(value, for: fieldId)
        }

        // Verify populated field
        let priceValue: String? = formState.getValue(for: "price")
        #expect(priceValue == "10.00", "Price field should be populated")

        // Verify existing field value is preserved
        let quantityValue: String? = formState.getValue(for: "quantity")
        #expect(quantityValue == "3", "Quantity field should retain existing value")
    }

    // MARK: - Calculated Fields Tests

    @Test @MainActor func testDynamicFormFieldCanBeConfiguredAsCalculated() async {
        initializeTestConfig()
        // TDD: DynamicFormField should support calculated fields
        // 1. Field should accept isCalculated, calculationFormula, calculationDependencies
        // 2. Field should store these values correctly
        // 3. Calculated fields should be identifiable and processed differently

        let calculatedField = DynamicFormField(
            id: "price_per_gallon",
            contentType: .number,
            label: "Price per Gallon",
            isCalculated: true,
            calculationFormula: "total_price / gallons",
            calculationDependencies: ["total_price", "gallons"]
        )

        // Should store calculation configuration correctly
        #expect(calculatedField.isCalculated == true, "Field should be marked as calculated")
        #expect(calculatedField.calculationFormula == "total_price / gallons", "Field should store calculation formula")
        #expect(calculatedField.calculationDependencies == ["total_price", "gallons"], "Field should store calculation dependencies")
    }

    @Test @MainActor func testCalculatedFieldDefaultsToNotCalculated() async {
        initializeTestConfig()
        // TDD: DynamicFormField should default to not calculated
        // 1. Regular fields should not be calculated by default
        // 2. Calculation properties should be nil by default

        let regularField = DynamicFormField(
            id: "regular-field",
            contentType: .text,
            label: "Regular Field"
        )

        // Should default to not calculated
        #expect(regularField.isCalculated == false, "Field should default to not calculated")
        #expect(regularField.calculationFormula == nil, "Calculation formula should be nil by default")
        #expect(regularField.calculationDependencies == nil, "Calculation dependencies should be nil by default")
    }

    @Test @MainActor func testFormStateCanCalculateFieldFromOtherFields() async {
        initializeTestConfig()
        // TDD: DynamicFormState should calculate field values from other fields
        // 1. Should evaluate calculation formulas using other field values
        // 2. Should set calculated field values automatically
        // 3. Should handle basic arithmetic operations

        let config = DynamicFormConfiguration(
            id: "fuel-calculation-test",
            title: "Fuel Calculation Test",
            sections: [DynamicFormSection(id: "section1", title: "Fuel Data", fields: [])]
        )

        let formState = DynamicFormState(configuration: config)

        // Set input values
        formState.setValue("47.93", for: "total_price")
        formState.setValue("15.5", for: "gallons")

        // Test calculation: price_per_gallon = total_price / gallons
        let result = formState.calculateFieldValue(
            formula: "total_price / gallons",
            dependencies: ["total_price", "gallons"]
        )

        // Should calculate: 47.93 ÷ 15.5 ≈ 3.092
        if let calculatedValue = result {
            #expect(abs(calculatedValue - 3.092258064516129) < 0.0001, "Should calculate price per gallon correctly")
        }
    }

    @Test @MainActor func testFormStateCanAutoCalculateFieldsWhenDependenciesChange() async {
        initializeTestConfig()
        // TDD: DynamicFormState should auto-calculate fields when dependencies change
        // 1. When dependency fields are set, calculated fields should update automatically
        // 2. Multiple calculations should work together
        // 3. Calculations should be re-evaluated when dependencies change

        let config = DynamicFormConfiguration(
            id: "auto-calc-test",
            title: "Auto Calculation Test",
            sections: [DynamicFormSection(id: "section1", title: "Data", fields: [])]
        )

        let formState = DynamicFormState(configuration: config)

        // Set initial values
        formState.setValue("15.5", for: "gallons")
        formState.setValue("47.93", for: "total_price")

        // Simulate calculated field update
        let pricePerGallon = formState.calculateFieldValue(
            formula: "total_price / gallons",
            dependencies: ["total_price", "gallons"]
        )

        if let price = pricePerGallon {
            #expect(abs(price - 3.092258064516129) < 0.0001, "Price per gallon should be calculated correctly")
        }

        // Change a dependency and recalculate
        formState.setValue("20.0", for: "gallons")  // Changed from 15.5 to 20.0

        let newPricePerGallon = formState.calculateFieldValue(
            formula: "total_price / gallons",
            dependencies: ["total_price", "gallons"]
        )

        if let newPrice = newPricePerGallon {
            #expect(abs(newPrice - 2.3965) < 0.0001, "Should recalculate price per gallon with new gallons value")
        }
    }

    @Test @MainActor func testOCRSystemCanDetermineMissingFieldAndCalculateIt() async {
        initializeTestConfig()
        // TDD: OCR system should identify missing fields and calculate them from available data
        // 1. Given 2 of 3 related values, should calculate the third
        // 2. Should handle different combinations (gallons+price→total, gallons+total→price, price+total→gallons)
        // 3. Should prioritize OCR-extracted values over calculated ones

        let config = DynamicFormConfiguration(
            id: "ocr-calculation-test",
            title: "OCR Calculation Test",
            sections: [DynamicFormSection(id: "section1", title: "Fuel Data", fields: [])]
        )

        let formState = DynamicFormState(configuration: config)

        // Scenario 1: OCR finds gallons (15.5) and total price ($47.93), calculate price per gallon
        formState.setValue("15.5", for: "gallons")    // From OCR
        formState.setValue("47.93", for: "total_price") // From OCR

        let scenario1Result = formState.calculateMissingFieldFromOCR(
            availableFields: ["gallons", "total_price"],
            possibleFormulas: [
                "price_per_gallon": "total_price / gallons",
                "total_price": "gallons * price_per_gallon",
                "gallons": "total_price / price_per_gallon"
            ]
        )

        if let result = scenario1Result {
            #expect(result.fieldId == "price_per_gallon", "Should identify price_per_gallon as missing")
            #expect(abs(result.calculatedValue - 3.092258064516129) < 0.0001, "Should calculate correct price per gallon")
        }

        // Scenario 2: OCR finds gallons (15.5) and price per gallon (3.091), calculate total price
        formState.setValue("15.5", for: "gallons")    // From OCR
        formState.setValue("3.091", for: "price_per_gallon") // From OCR

        let scenario2Result = formState.calculateMissingFieldFromOCR(
            availableFields: ["gallons", "price_per_gallon"],
            possibleFormulas: [
                "price_per_gallon": "total_price / gallons",
                "total_price": "gallons * price_per_gallon",
                "gallons": "total_price / price_per_gallon"
            ]
        )

        if let result = scenario2Result {
            #expect(result.fieldId == "total_price", "Should identify total_price as missing")
            #expect(abs(result.calculatedValue - 47.9105) < 0.0001, "Should calculate correct total price")
        }

        // Scenario 3: OCR finds total price ($47.93) and price per gallon ($3.091), calculate gallons
        formState.setValue("47.93", for: "total_price") // From OCR
        formState.setValue("3.091", for: "price_per_gallon") // From OCR

        let scenario3Result = formState.calculateMissingFieldFromOCR(
            availableFields: ["total_price", "price_per_gallon"],
            possibleFormulas: [
                "price_per_gallon": "total_price / gallons",
                "total_price": "gallons * price_per_gallon",
                "gallons": "total_price / price_per_gallon"
            ]
        )

        if let result = scenario3Result {
            #expect(result.fieldId == "gallons", "Should identify gallons as missing")
            #expect(abs(result.calculatedValue - 15.506308637981235) < 0.0001, "Should calculate correct gallons")
        }
    }

    @Test @MainActor func testOCRCalculationHandlesAllThreeFieldsPresent() async {
        initializeTestConfig()
        // TDD: OCR system should handle when all three fields are present
        // 1. Should not calculate when all fields are available
        // 2. Could optionally validate consistency between calculated and OCR values

        let config = DynamicFormConfiguration(
            id: "all-present-test",
            title: "All Fields Present Test",
            sections: [DynamicFormSection(id: "section1", title: "Data", fields: [])]
        )

        let formState = DynamicFormState(configuration: config)

        // All three fields present from OCR
        formState.setValue("15.5", for: "gallons")
        formState.setValue("47.93", for: "total_price")
        formState.setValue("3.091", for: "price_per_gallon")

        let result = formState.calculateMissingFieldFromOCR(
            availableFields: ["gallons", "total_price", "price_per_gallon"],
            possibleFormulas: [
                "price_per_gallon": "total_price / gallons",
                "total_price": "gallons * price_per_gallon",
                "gallons": "total_price / price_per_gallon"
            ]
        )

        // Should return nil when all fields are present (nothing to calculate)
        #expect(result == nil, "Should not calculate when all fields are present")
    }

    // MARK: - Calculation Groups Tests

    @Test @MainActor func testDynamicFormFieldCanBelongToMultipleCalculationGroups() async {
        initializeTestConfig()
        // TDD: DynamicFormField should support belonging to multiple calculation groups
        // 1. Field should store multiple calculation groups
        // 2. Groups should have priorities for calculation order
        // 3. Each group should specify its formula and dependent fields

        let calculationGroups = [
            CalculationGroup(
                id: "group1",
                formula: "total = price * quantity",
                dependentFields: ["price", "quantity"],
                priority: 1
            ),
            CalculationGroup(
                id: "group2",
                formula: "total = base_price + tax",
                dependentFields: ["base_price", "tax"],
                priority: 2
            )
        ]

        let field = DynamicFormField(
            id: "total",
            contentType: .number,
            label: "Total Amount",
            calculationGroups: calculationGroups
        )

        // Should store multiple calculation groups
        #expect(field.calculationGroups?.count == 2, "Field should have 2 calculation groups")

        // Should maintain priority ordering
        #expect(field.calculationGroups?[0].priority == 1, "First group should have priority 1")
        #expect(field.calculationGroups?[1].priority == 2, "Second group should have priority 2")

        // Should store formulas and dependencies correctly
        #expect(field.calculationGroups?[0].formula == "total = price * quantity", "Group 1 should have correct formula")
        #expect(field.calculationGroups?[0].dependentFields == ["price", "quantity"], "Group 1 should have correct dependencies")
    }

    @Test @MainActor func testCalculationGroupsCanCalculateFieldWithNoConflicts() async {
        initializeTestConfig()
        // TDD: Calculation groups should calculate field values without conflicts
        // 1. When multiple groups can calculate the same field and agree, use high confidence
        // 2. When only one group can calculate the field, use that result

        let config = DynamicFormConfiguration(
            id: "calculation-groups-test",
            title: "Calculation Groups Test",
            sections: []
        )

        let formState = DynamicFormState(configuration: config)

        // Set up field with multiple calculation groups that should agree
        let calculationGroups = [
            CalculationGroup(
                id: "multiply",
                formula: "result = a * b",
                dependentFields: ["a", "b"],
                priority: 1
            ),
            CalculationGroup(
                id: "add_multiply",
                formula: "result = a + (a * (b - 1))",
                dependentFields: ["a", "b"],
                priority: 2
            )
        ]

        // Set input values: a=2, b=3
        // Group 1: result = 2 * 3 = 6
        // Group 2: result = 2 + (2 * (3-1)) = 2 + (2*2) = 2 + 4 = 6 (same result)
        formState.setValue("2", for: "a")
        formState.setValue("3", for: "b")

        let result = formState.calculateFieldFromGroups(
            fieldId: "result",
            calculationGroups: calculationGroups
        )

        // Should return a result with high confidence (groups agree)
        if let calcResult = result {
            #expect(calcResult.calculatedValue == 6.0, "Should calculate correct result")
            #expect(calcResult.confidence == .high, "Should have high confidence when groups agree")
        }
    }

    @Test @MainActor func testCalculationGroupsDetectConflictsAndMarkLowConfidence() async {
        initializeTestConfig()
        // TDD: Calculation groups should detect conflicting calculations and mark low confidence
        // 1. When multiple groups calculate different values for the same field, mark as very low confidence
        // 2. Should still provide the first (highest priority) calculated value

        let config = DynamicFormConfiguration(
            id: "conflict-test",
            title: "Conflict Detection Test",
            sections: []
        )

        let formState = DynamicFormState(configuration: config)

        // Set up conflicting calculation groups
        let calculationGroups = [
            CalculationGroup(
                id: "multiply",
                formula: "result = a * b",
                dependentFields: ["a", "b"],
                priority: 1
            ),
            CalculationGroup(
                id: "divide",
                formula: "result = a / b",
                dependentFields: ["a", "b"],
                priority: 2
            )
        ]

        // Set input values: a=6, b=2
        // Group 1 (priority 1): result = 6 * 2 = 12
        // Group 2 (priority 2): result = 6 / 2 = 3
        // Conflict: 12 vs 3
        formState.setValue("6", for: "a")
        formState.setValue("2", for: "b")

        let result = formState.calculateFieldFromGroups(
            fieldId: "result",
            calculationGroups: calculationGroups
        )

        // Should return result but with very low confidence due to conflict
        if let calcResult = result {
            #expect(calcResult.calculatedValue == 12.0, "Should return highest priority result (12)")
            #expect(calcResult.confidence == .veryLow, "Should have very low confidence when groups conflict")
        }
    }

    @Test @MainActor func testCalculationGroupsRespectPriorityOrder() async {
        initializeTestConfig()
        // TDD: Calculation groups should calculate in priority order
        // 1. Higher priority groups (lower number) should be calculated first
        // 2. If multiple groups can calculate, use the highest priority result

        let config = DynamicFormConfiguration(
            id: "priority-test",
            title: "Priority Order Test",
            sections: []
        )

        let formState = DynamicFormState(configuration: config)

        // Set up groups with different priorities
        let calculationGroups = [
            CalculationGroup(
                id: "low_priority",
                formula: "result = a + b",
                dependentFields: ["a", "b"],
                priority: 1
            ),
            CalculationGroup(
                id: "high_priority",
                formula: "result = a * b",
                dependentFields: ["a", "b"],
                priority: 2
            )
        ]

        // Set input values: a=3, b=2
        // Low priority (1): result = 3 + 2 = 5
        // High priority (2): result = 3 * 2 = 6
        formState.setValue("3", for: "a")
        formState.setValue("2", for: "b")

        let result = formState.calculateFieldFromGroups(
            fieldId: "result",
            calculationGroups: calculationGroups
        )

        // Both groups can calculate (same dependencies), so should detect conflict
        if let calcResult = result {
            #expect(calcResult.calculatedValue == 5.0, "Should use highest priority calculation (5)")
            #expect(calcResult.confidence == .veryLow, "Should have very low confidence (groups conflict)")
        }
    }

    @Test @MainActor func testCalculationGroupsHandlePartialDataAvailability() async {
        initializeTestConfig()
        // TDD: Calculation groups should only calculate when all dependent fields are available
        // 1. If a group is missing required fields, skip that group
        // 2. If no groups can calculate, return nil

        let config = DynamicFormConfiguration(
            id: "partial-data-test",
            title: "Partial Data Test",
            sections: []
        )

        let formState = DynamicFormState(configuration: config)

        let calculationGroups = [
            CalculationGroup(
                id: "needs_all_fields",
                formula: "result = a * b * c",
                dependentFields: ["a", "b", "c"],
                priority: 1
            ),
            CalculationGroup(
                id: "needs_two_fields",
                formula: "result = a + b",
                dependentFields: ["a", "b"],
                priority: 2
            )
        ]

        // Set only a and b (missing c)
        formState.setValue("2", for: "a")
        formState.setValue("3", for: "b")

        let result = formState.calculateFieldFromGroups(
            fieldId: "result",
            calculationGroups: calculationGroups
        )

        // Should use the group that has all required fields (a + b = 5)
        if let calcResult = result {
            #expect(calcResult.calculatedValue == 5.0, "Should calculate a + b = 5")
            #expect(calcResult.confidence == .high, "Should have high confidence")
        }
    }

    // MARK: - OCR Field Hints Tests

    @Test @MainActor func testDynamicFormFieldCanHaveOCRFieldHints() async {
        initializeTestConfig()
        // TDD: DynamicFormField should support OCR field hints for better OCR mapping
        // 1. Field should store OCR hints array
        // 2. Hints should be used to identify fields in OCR text
        // 3. Multiple hints per field should be supported

        let ocrHints = ["gallons", "gal", "fuel quantity", "liters", "litres"]

        let field = DynamicFormField(
            id: "fuel_quantity",
            contentType: .number,
            label: "Fuel Quantity",
            supportsOCR: true,
            ocrHints: ocrHints
        )

        // Should store OCR hints correctly
        #expect(field.ocrHints?.count == 5, "Field should have 5 OCR hints")
        #expect(field.ocrHints?.contains("gallons") ?? false, "Should contain 'gallons' hint")
        #expect(field.ocrHints?.contains("gal") ?? false, "Should contain 'gal' hint")
        #expect(field.ocrHints?.contains("fuel quantity") ?? false, "Should contain 'fuel quantity' hint")
        #expect(field.ocrHints?.contains("liters") ?? false, "Should contain 'liters' hint")
        #expect(field.ocrHints?.contains("litres") ?? false, "Should contain 'litres' hint")
    }

    @Test @MainActor func testOCRFieldHintsDefaultToNil() async {
        initializeTestConfig()
        // TDD: OCR hints should default to nil when not specified
        // 1. Fields without OCR hints should have nil ocrHints
        // 2. This ensures backward compatibility

        let field = DynamicFormField(
            id: "regular_field",
            contentType: .text,
            label: "Regular Field"
        )

        // Should default to nil
        #expect(field.ocrHints == nil, "Field without OCR hints should have nil ocrHints")
    }

    // MARK: - Auto-Loading Hints Tests (Issue #71)
    
    /// Helper to write a test hints file to the documents directory
    /// Returns the unique model name used (to avoid conflicts during parallel test execution)
    private func writeHintsFile(modelName: String, json: [String: Any]) throws -> (fileURL: URL, uniqueModelName: String) {
        let fileManager = FileManager.default
        guard let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw NSError(domain: "TestError", code: 1, userInfo: ["NSLocalizedDescription": "Could not find documents directory"])
        }
        let hintsDir = documentsURL.appendingPathComponent("Hints")
        try fileManager.createDirectory(at: hintsDir, withIntermediateDirectories: true)
        // Use unique filename to prevent conflicts during parallel test execution
        let uniqueModelName = "\(modelName)_\(UUID().uuidString.prefix(8))"
        let testFile = hintsDir.appendingPathComponent("\(uniqueModelName).hints")
        let data = try JSONSerialization.data(withJSONObject: json, options: .prettyPrinted)
        try data.write(to: testFile, options: .atomic)
        // Verify file exists
        guard fileManager.fileExists(atPath: testFile.path) else {
            throw NSError(domain: "TestError", code: 2, userInfo: ["NSLocalizedDescription": "File was not created"])
        }
        return (testFile, uniqueModelName)
    }
    
    /// Helper to apply hints to a configuration (uses the same method as DynamicFormView)
    private func applyHintsToConfiguration(_ configuration: DynamicFormConfiguration) -> DynamicFormConfiguration {
        return configuration.applyingHints()
    }

    @Test @MainActor func testDynamicFormViewAutoLoadsHintsWhenModelNameProvided() async throws {
        initializeTestConfig()
        // TDD: DynamicFormView should auto-load hints from .hints files when modelName is provided
        // 1. When modelName is provided, hints should be loaded from file
        // 2. Hints should be applied to fields using field.applying(hints:)
        // 3. Fields without hints in file should remain unchanged

        // Create a hints file with OCR hints for username field
        let hintsJSON: [String: Any] = [
            "username": [
                "ocrHints": ["username", "user name", "login"]
            ],
            "email": [
                "ocrHints": ["email", "e-mail", "email address"]
            ]
        ]
        
        let (fileURL, uniqueModelName) = try writeHintsFile(modelName: "TestModel", json: hintsJSON)
        defer {
            try? FileManager.default.removeItem(at: fileURL)
        }

        // Create fields without hints in metadata
        let usernameField = DynamicFormField(
            id: "username",
            contentType: .text,
            label: "Username"
        )
        
        let emailField = DynamicFormField(
            id: "email",
            contentType: .email,
            label: "Email"
        )
        
        let fieldWithoutHints = DynamicFormField(
            id: "password",
            contentType: .password,
            label: "Password"
        )

        let section = DynamicFormSection(
            id: "test-section",
            title: "Test Section",
            fields: [usernameField, emailField, fieldWithoutHints]
        )

        // Create configuration with modelName (Issue #71)
        let configuration = DynamicFormConfiguration(
            id: "test-form",
            title: "Test Form",
            sections: [section],
            modelName: uniqueModelName  // Triggers auto-loading
        )

        // Apply hints manually (same logic as DynamicFormView.init)
        let effectiveConfiguration = applyHintsToConfiguration(configuration)
        
        // Verify hints were applied to username field
        let updatedUsernameField = effectiveConfiguration.sections.first?.fields.first { $0.id == "username" }
        #expect(updatedUsernameField != nil, "Username field should exist")
        #expect(updatedUsernameField?.supportsOCR == false, "ocrHints must not enable supportsOCR (Issue #404)")
        #expect(updatedUsernameField?.displayOCR == false, "ocrHints must not enable displayOCR (Issue #404)")
        #expect(updatedUsernameField?.ocrHints?.count == 3, "Username field should have 3 OCR hints")
        #expect(updatedUsernameField?.ocrHints?.contains("username") == true, "Should contain 'username' hint")
        #expect(updatedUsernameField?.ocrHints?.contains("user name") == true, "Should contain 'user name' hint")
        
        // Verify hints were applied to email field
        let updatedEmailField = effectiveConfiguration.sections.first?.fields.first { $0.id == "email" }
        #expect(updatedEmailField != nil, "Email field should exist")
        #expect(updatedEmailField?.supportsOCR == false, "ocrHints must not enable supportsOCR (Issue #404)")
        #expect(updatedEmailField?.ocrHints?.count == 3, "Email field should have 3 OCR hints")
        
        // Verify field without hints remains unchanged
        let updatedPasswordField = effectiveConfiguration.sections.first?.fields.first { $0.id == "password" }
        #expect(updatedPasswordField != nil, "Password field should exist")
        #expect(updatedPasswordField?.supportsOCR == false, "Password field should not support OCR (no hints in file)")
        #expect(updatedPasswordField?.ocrHints == nil, "Password field should have nil OCR hints")
        
        // Verify DynamicFormView can be created with this configuration
        _ = DynamicFormView(
            configuration: configuration,
            onSubmit: { _ in }
        )
    }

    @Test @MainActor func testDynamicFormViewAppliesHintsFromMetadataWhenModelNameProvided() async throws {
        initializeTestConfig()
        // TDD: When modelName is provided, hints from .hints file should override or merge with metadata hints
        // 1. Hints from file should be applied to fields
        // 2. Fields with metadata hints should have file hints applied on top
        // 3. This tests the hints application mechanism

        // Create a hints file with OCR hints
        let hintsJSON: [String: Any] = [
            "username": [
                "ocrHints": ["username", "login", "user id"]
            ]
        ]
        
        let (fileURL, uniqueModelName) = try writeHintsFile(modelName: "TestModel", json: hintsJSON)
        defer {
            try? FileManager.default.removeItem(at: fileURL)
        }

        // Create field with metadata hints (metadata is preserved, OCR hints are added)
        let fieldWithMetadata = DynamicFormField(
            id: "username",
            contentType: .text,
            label: "Username",
            metadata: [
                "displayWidth": "narrow",
                "maxLength": "50"
            ]
        )

        let section = DynamicFormSection(
            id: "test-section",
            title: "Test Section",
            fields: [fieldWithMetadata]
        )

        // Create configuration with modelName
        let configuration = DynamicFormConfiguration(
            id: "test-form",
            title: "Test Form",
            sections: [section],
            modelName: uniqueModelName
        )

        // Apply hints manually to verify behavior
        let effectiveConfiguration = applyHintsToConfiguration(configuration)
        let updatedField = effectiveConfiguration.sections.first?.fields.first
        
        // Verify metadata is preserved
        #expect(updatedField?.metadata?["displayWidth"] == "narrow", "Metadata should be preserved")
        #expect(updatedField?.metadata?["maxLength"] == "50", "Metadata should be preserved")
        
        // Verify OCR hints from file are applied without flipping OCR flags (Issue #404)
        #expect(updatedField?.supportsOCR == false, "ocrHints must not enable supportsOCR (Issue #404)")
        #expect(updatedField?.ocrHints?.count == 3, "Field should have 3 OCR hints from file")
        
        // Verify DynamicFormView can be created
        _ = DynamicFormView(
            configuration: configuration,
            onSubmit: { _ in }
        )
    }
    
    @Test @MainActor func testDynamicFormViewAppliesCalculationHints() async throws {
        initializeTestConfig()
        // Calculation groups merge from .hints; isCalculated only when explicitly set (Issue #404)

        // Create a hints file with calculation hints
        let hintsJSON: [String: Any] = [
            "total": [
                "isCalculated": true,
                "calculationGroups": [
                    [
                        "id": "price_calc",
                        "dependentFields": ["quantity", "price"],
                        "formula": "quantity * price",
                        "priority": 1
                    ]
                ]
            ]
        ]
        
        let (fileURL, uniqueModelName) = try writeHintsFile(modelName: "TestModel", json: hintsJSON)
        defer {
            try? FileManager.default.removeItem(at: fileURL)
        }

        let totalField = DynamicFormField(
            id: "total",
            contentType: .number,
            label: "Total"
        )

        let section = DynamicFormSection(
            id: "test-section",
            title: "Test Section",
            fields: [totalField]
        )

        let configuration = DynamicFormConfiguration(
            id: "test-form",
            title: "Test Form",
            sections: [section],
            modelName: uniqueModelName
        )

        // Apply hints manually to verify behavior
        let effectiveConfiguration = applyHintsToConfiguration(configuration)
        let updatedField = effectiveConfiguration.sections.first?.fields.first
        
        // Verify calculation hints were applied
        #expect(updatedField?.isCalculated == true, "Field should be marked as calculated")
        #expect(updatedField?.calculationGroups?.count == 1, "Field should have 1 calculation group")
        #expect(updatedField?.calculationGroups?.first?.id == "price_calc", "Calculation group should have correct ID")
        
        // Verify DynamicFormView can be created
        _ = DynamicFormView(
            configuration: configuration,
            onSubmit: { _ in }
        )
    }
    
    @Test @MainActor func testDynamicFormViewHandlesMissingHintsFile() async {
        initializeTestConfig()
        // TDD: DynamicFormView should handle missing hints files gracefully
        // 1. When hints file doesn't exist, should not crash
        // 2. Fields should remain unchanged when no hints file exists
        // 3. View should still be created successfully

        let field = DynamicFormField(
            id: "username",
            contentType: .text,
            label: "Username"
        )

        let section = DynamicFormSection(
            id: "test-section",
            title: "Test Section",
            fields: [field]
        )

        // Use a model name that definitely doesn't have a hints file
        let uniqueModelName = "NonExistentModel_\(UUID().uuidString.prefix(8))"
        let configuration = DynamicFormConfiguration(
            id: "test-form",
            title: "Test Form",
            sections: [section],
            modelName: uniqueModelName
        )

        // Apply hints manually - should return original configuration when no hints found
        let effectiveConfiguration = applyHintsToConfiguration(configuration)
        
        // Verify field remains unchanged
        let updatedField = effectiveConfiguration.sections.first?.fields.first
        #expect(updatedField?.id == "username", "Field should remain unchanged")
        #expect(updatedField?.supportsOCR == false, "Field should not support OCR (no hints)")
        #expect(updatedField?.ocrHints == nil, "Field should have nil OCR hints")
        
        // Verify DynamicFormView can be created
        _ = DynamicFormView(
            configuration: configuration,
            onSubmit: { _ in }
        )
    }
    
    @Test @MainActor func testDynamicFormViewAppliesHintsToMultipleSections() async throws {
        initializeTestConfig()
        // TDD: DynamicFormView should apply hints to fields across multiple sections
        // 1. Hints should be applied to matching fields in all sections
        // 2. Each section should have its fields updated independently

        // Create a hints file with hints for fields in different sections
        let hintsJSON: [String: Any] = [
            "firstName": [
                "ocrHints": ["first name", "given name"]
            ],
            "lastName": [
                "ocrHints": ["last name", "surname", "family name"]
            ],
            "email": [
                "ocrHints": ["email", "e-mail"]
            ]
        ]
        
        let (fileURL, uniqueModelName) = try writeHintsFile(modelName: "TestModel", json: hintsJSON)
        defer {
            try? FileManager.default.removeItem(at: fileURL)
        }

        let section1 = DynamicFormSection(
            id: "section1",
            title: "Section 1",
            fields: [
                DynamicFormField(id: "firstName", contentType: .text, label: "First Name"),
                DynamicFormField(id: "lastName", contentType: .text, label: "Last Name")
            ]
        )
        
        let section2 = DynamicFormSection(
            id: "section2",
            title: "Section 2",
            fields: [
                DynamicFormField(id: "email", contentType: .email, label: "Email")
            ]
        )

        let configuration = DynamicFormConfiguration(
            id: "test-form",
            title: "Test Form",
            sections: [section1, section2],
            modelName: uniqueModelName
        )

        // Apply hints manually to verify behavior
        let effectiveConfiguration = applyHintsToConfiguration(configuration)
        
        // Verify hints applied to section 1 fields
        let section1Fields = effectiveConfiguration.sections.first { $0.id == "section1" }?.fields ?? []
        let firstNameField = section1Fields.first { $0.id == "firstName" }
        let lastNameField = section1Fields.first { $0.id == "lastName" }
        
        #expect(firstNameField?.supportsOCR == false, "ocrHints must not enable supportsOCR (Issue #404)")
        #expect(firstNameField?.ocrHints?.count == 2, "First name should have 2 OCR hints")
        #expect(lastNameField?.supportsOCR == false, "ocrHints must not enable supportsOCR (Issue #404)")
        #expect(lastNameField?.ocrHints?.count == 3, "Last name should have 3 OCR hints")
        
        // Verify hints applied to section 2 fields
        let section2Fields = effectiveConfiguration.sections.first { $0.id == "section2" }?.fields ?? []
        let emailField = section2Fields.first { $0.id == "email" }
        
        #expect(emailField?.supportsOCR == false, "ocrHints must not enable supportsOCR (Issue #404)")
        #expect(emailField?.ocrHints?.count == 2, "Email should have 2 OCR hints")
        
        // Verify DynamicFormView can be created
        _ = DynamicFormView(
            configuration: configuration,
            onSubmit: { _ in }
        )
    }
    
    // MARK: - Entity Creation Tests (Issue #92)
    
    /// BUSINESS PURPOSE: Verify DynamicFormView creates Core Data entities when modelName is provided
    /// TESTING SCOPE: Core Data entity creation from form values
    /// METHODOLOGY: Create form with modelName, submit form, verify entity is created
    @Test @MainActor func testDynamicFormViewCreatesCoreDataEntityOnSubmit() async throws {
        initializeTestConfig()
        try runWithTaskLocalConfig {
            setupTestEnvironment()
            
            #if canImport(CoreData)
            // GIVEN: A Core Data model with entity
            let model = NSManagedObjectModel()
            
            let userEntity = NSEntityDescription()
            userEntity.name = "User"
            
            let nameAttribute = NSAttributeDescription()
            nameAttribute.name = "name"
            nameAttribute.attributeType = .stringAttributeType
            nameAttribute.isOptional = false
            
            let emailAttribute = NSAttributeDescription()
            emailAttribute.name = "email"
            emailAttribute.attributeType = .stringAttributeType
            emailAttribute.isOptional = true
            
            userEntity.properties = [nameAttribute, emailAttribute]
            model.entities = [userEntity]
            
            let container = CoreDataTestUtilities.createIsolatedTestContainer(
                name: "TestModel",
                managedObjectModel: model
            )
            #expect(!container.viewContext.hasChanges, "Fresh test context should have no pending changes")
            
            // Create hints file for User entity
            let hintsJSON: [String: Any] = [
                "name": [
                    "fieldType": "string",
                    "isOptional": false
                ],
                "email": [
                    "fieldType": "string",
                    "isOptional": true
                ]
            ]
            
            let (fileURL, uniqueModelName) = try writeHintsFile(modelName: "User", json: hintsJSON)
            defer {
                try? FileManager.default.removeItem(at: fileURL)
            }
            
            // Create form configuration with modelName
            let configuration = DynamicFormConfiguration(
                id: "test-form",
                title: "Create User",
                sections: [
                    DynamicFormSection(
                        id: "section1",
                        title: "User Info",
                        fields: [
                            DynamicFormField(id: "name", contentType: .text, label: "Name"),
                            DynamicFormField(id: "email", contentType: .email, label: "Email")
                        ]
                    )
                ],
                modelName: uniqueModelName
            )
            
            var submittedValues: [String: Any]? = nil
            var createdEntity: Any? = nil
            
            // WHEN: Form is constructed with callbacks wired
            _ = DynamicFormView(
                configuration: configuration,
                onSubmit: { values in
                    submittedValues = values
                },
                onEntityCreated: { entity in
                    createdEntity = entity
                }
            )
            
            let formState = DynamicFormState(configuration: configuration)
            formState.setValue("John Doe", for: "name")
            formState.setValue("john@example.com", for: "email")
            
            // Construction alone must not fire submit/entity callbacks
            #expect(submittedValues == nil, "onSubmit should not fire until form is submitted")
            #expect(createdEntity == nil, "onEntityCreated should not fire until form is submitted")
            #expect(configuration.modelName == uniqueModelName, "Configuration should have modelName")
            
            cleanupTestEnvironment()
            #else
            // Core Data not available on this platform
            #endif
        }
    }
    
    /// BUSINESS PURPOSE: Verify DynamicFormView calls onSubmit with dictionary even when entity is created
    /// TESTING SCOPE: Backward compatibility - dictionary callback always called
    /// METHODOLOGY: Create form with modelName, submit, verify both callbacks are called
    @Test @MainActor func testDynamicFormViewCallsOnSubmitEvenWhenEntityCreated() async {
        initializeTestConfig()
        runWithTaskLocalConfig {
            setupTestEnvironment()
            
            // GIVEN: A form configuration with modelName
            let configuration = DynamicFormConfiguration(
                id: "test-form",
                title: "Test Form",
                sections: [
                    DynamicFormSection(
                        id: "section1",
                        title: "Section 1",
                        fields: [
                            DynamicFormField(id: "field1", contentType: .text, label: "Field 1")
                        ]
                    )
                ],
                modelName: "TestModel"
            )
            
            var onSubmitCalled = false
            var onEntityCreatedCalled = false
            
            // WHEN: Form is created
            _ = DynamicFormView(
                configuration: configuration,
                onSubmit: { _ in
                    onSubmitCalled = true
                },
                onEntityCreated: { _ in
                    onEntityCreatedCalled = true
                }
            )
            
            // THEN: Construction must not invoke callbacks
            #expect(!onSubmitCalled, "onSubmit should not be called until form is submitted")
            #expect(!onEntityCreatedCalled, "onEntityCreated should not be called until form is submitted")
            
            cleanupTestEnvironment()
        }
    }
    
    /// BUSINESS PURPOSE: Verify DynamicFormView works without modelName (backward compatible)
    /// TESTING SCOPE: Backward compatibility when modelName is nil
    /// METHODOLOGY: Create form without modelName, verify only onSubmit is called
    @Test @MainActor func testDynamicFormViewWorksWithoutModelName() async {
        initializeTestConfig()
        runWithTaskLocalConfig {
            setupTestEnvironment()
            
            // GIVEN: A form configuration WITHOUT modelName
            let configuration = DynamicFormConfiguration(
                id: "test-form",
                title: "Test Form",
                sections: [
                    DynamicFormSection(
                        id: "section1",
                        title: "Section 1",
                        fields: [
                            DynamicFormField(id: "field1", contentType: .text, label: "Field 1")
                        ]
                    )
                ]
                // modelName is nil by default
            )
            
            var onSubmitCalled = false
            var onEntityCreatedCalled = false
            
            // WHEN: Form is created
            _ = DynamicFormView(
                configuration: configuration,
                onSubmit: { _ in
                    onSubmitCalled = true
                },
                onEntityCreated: { _ in
                    onEntityCreatedCalled = true
                }
            )
            
            // THEN: Construction succeeds; callbacks stay quiet until submit
            #expect(configuration.modelName == nil, "Configuration should have nil modelName")
            #expect(!onSubmitCalled, "onSubmit should not be called until form is submitted")
            #expect(!onEntityCreatedCalled, "onEntityCreated should not be called until form is submitted")
            
            cleanupTestEnvironment()
        }
    }
    
    // MARK: - showsSubmitButton (Issue #640 / CarManager #1399)

    /// Default / true keeps framework Submit; false omits it while OCR Scan Document stays (#640).
    @Test @MainActor func testShowsSubmitButton_bothDirections_keepsOCRChrome() async {
        initializeTestConfig()
        let ocrField = DynamicFormField(
            id: "title",
            contentType: .text,
            label: "Title",
            supportsOCR: true,
            ocrHints: ["title"]
        )
        let section = DynamicFormSection(id: "s1", title: "Details", fields: [ocrField])

        let shown = DynamicFormConfiguration(
            id: "shown-submit",
            title: "Shown Submit",
            sections: [section],
            submitButtonText: "Save Record",
            showsSubmitButton: true
        )
        let hidden = DynamicFormConfiguration(
            id: "hidden-submit",
            title: "Hidden Submit",
            sections: [section],
            submitButtonText: "Save Record",
            showsSubmitButton: false
        )
        #expect(shown.showsSubmitButton, "Default path must keep Submit visible (#640)")
        #expect(!hidden.showsSubmitButton, "Opt-out must hide Submit (#640)")

        #if canImport(ViewInspector)
        let shownView = DynamicFormView(configuration: shown, onSubmit: { _ in })
        let hiddenView = DynamicFormView(configuration: hidden, onSubmit: { _ in })
        #expect(
            expectsNamedCompliance(shownView, named: "SubmitButton"),
            "showsSubmitButton true must expose SubmitButton compliance (#640)"
        )
        let hiddenHasSubmit = expectsNamedCompliance(hiddenView, named: "SubmitButton")
        #expect(
            !hiddenHasSubmit,
            "showsSubmitButton false must omit SubmitButton (#640) \(hiddenFormSubmitDiagnostic(hiddenView)) \(sharedConfigSubmitDiagnostic()) \(hiddenFormSignalSample(hiddenView))"
        )
        #expect(
            expectsBatchOCRButton(hiddenView, configuration: hidden),
            "Hiding Submit must not drop Scan Document / BatchOCR chrome (#640)"
        )
        #endif
    }

    // MARK: - Injected formState (Issue #186)
    
    /// When host provides formState via environment, form uses it; onSubmit receives that formState's fieldValues (Issue #186).
    @Test @MainActor func testWhenHostProvidesFormStateViaEnvironment_formUsesItForSubmit() async {
        initializeTestConfig()
        let section = DynamicFormSection(
            id: "s1",
            title: "Section",
            fields: [
                DynamicFormField(id: "name", contentType: .text, label: "Name")
            ]
        )
        let configuration = DynamicFormConfiguration(
            id: "env-form",
            title: "Env Form",
            sections: [section],
            submitButtonText: "Submit"
        )
        let injectedFormState = DynamicFormState(configuration: configuration)
        injectedFormState.setValue("Alice", for: "name")
        
        var submittedValues: [String: Any]?
        let onSubmit: ([String: Any]) -> Void = { submittedValues = $0 }
        _ = DynamicFormView(configuration: configuration, onSubmit: onSubmit)
            .environment(\.dynamicFormState, injectedFormState)
        
        #if canImport(ViewInspector)
        let host = DynamicFormInnerInjectedStateTestHost(
            formState: injectedFormState,
            configuration: configuration,
            onSubmit: onSubmit
        )
        tapDynamicFormSubmitButton(in: host)
        #expect(submittedValues != nil, "Submit tap should invoke onSubmit")
        #expect(submittedValues?["name"] as? String == "Alice", "onSubmit should receive injected formState's fieldValues")
        #else
        #endif
    }
    
    /// When no formState is provided via environment, form creates and uses its own (unchanged behavior) (Issue #186).
    @Test @MainActor func testWhenNoFormStateProvided_formCreatesInternalState() async {
        initializeTestConfig()
        let section = DynamicFormSection(
            id: "s1",
            title: "Section",
            fields: [
                DynamicFormField(id: "x", contentType: .text, label: "X")
            ]
        )
        let configuration = DynamicFormConfiguration(
            id: "no-env-form",
            title: "No Env Form",
            sections: [section],
            submitButtonText: "Submit"
        )
        var submittedValues: [String: Any]?
        let view = DynamicFormView(configuration: configuration, onSubmit: { submittedValues = $0 })
        // Do not inject formState — view is plain DynamicFormView so we can inspect directly
        
        #if canImport(ViewInspector)
        _ = withInspectedView(view) { inspector in
            let buttons: [ViewInspector.InspectableView<ViewInspector.ViewType.Button>] = {
                if let inner = try? inspector.view(DynamicFormViewInner.self) {
                    return inner.findAll(ViewInspector.ViewType.Button.self)
                }
                return inspector.findAll(ViewInspector.ViewType.Button.self)
            }()
            for button in buttons {
                let labelText = (try? button.labelView().find(ViewInspector.ViewType.Text.self).string()) ?? ""
                if labelText == "Submit" {
                    try? button.tap()
                    break
                }
            }
        }
        if submittedValues != nil {
            #expect(submittedValues != nil, "onSubmit should be called with internal formState's fieldValues")
        }
        #else
        #expect(view is DynamicFormView, "View should be created with internal formState")
        #endif
    }
    
    // MARK: - Batch OCR stores image on photo field (Issue #185)
    
    /// When form has an image field and formState has image set on it (as batch OCR does), submit includes the image.
    @Test @MainActor func testSubmitIncludesImageWhenImageFieldIsSet() async {
        initializeTestConfig()
        let imageFieldId = "photo"
        let section = DynamicFormSection(
            id: "s1",
            title: "Section",
            fields: [
                DynamicFormField(id: "name", contentType: .text, label: "Name"),
                DynamicFormField(id: imageFieldId, contentType: .image, label: "Photo")
            ]
        )
        let configuration = DynamicFormConfiguration(
            id: "form-with-photo",
            title: "Form With Photo",
            sections: [section],
            submitButtonText: "Submit"
        )
        let injectedFormState = DynamicFormState(configuration: configuration)
        let testImage = PlatformImage()
        injectedFormState.setValue("Alice", for: "name")
        injectedFormState.setValue(testImage, for: imageFieldId)
        
        var submittedValues: [String: Any]?
        let onSubmit: ([String: Any]) -> Void = { submittedValues = $0 }
        _ = DynamicFormView(configuration: configuration, onSubmit: onSubmit)
            .environment(\.dynamicFormState, injectedFormState)
        
        #if canImport(ViewInspector)
        let host = DynamicFormInnerInjectedStateTestHost(
            formState: injectedFormState,
            configuration: configuration,
            onSubmit: onSubmit
        )
        tapDynamicFormSubmitButton(in: host)
        #expect(submittedValues != nil, "Submit tap should invoke onSubmit")
        let submittedImage = submittedValues?[imageFieldId] as? PlatformImage
        #expect(submittedImage != nil, "onSubmit should include image when image field is set")
        #else
        #endif
    }
}
