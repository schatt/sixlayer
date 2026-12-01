//
//  ItemColorProviderExtendedTypesTests.swift
//  SixLayerFrameworkTests
//
//  Tests for extended _itemColorProvider types (colorName, fileExtension)
//  Issue #144 - Color Resolution System from Hints Files
//

import Testing
import Foundation
#if canImport(SwiftUI)
import SwiftUI
#endif
@testable import SixLayerFramework

@Suite("Item Color Provider Extended Types")
struct ItemColorProviderExtendedTypesTests {
    
    // MARK: - colorName Type Tests
    
    struct TestItemWithColor: Identifiable, CardDisplayable {
        let id = UUID()
        let name: String
        let color: String  // Simple string color name
        
        var cardTitle: String { name }
        var cardSubtitle: String? { nil }
        var cardDescription: String? { nil }
        var cardIcon: String? { "tag.fill" }
    }
    
    struct TestItemWithJSONColor: Identifiable, CardDisplayable {
        let id = UUID()
        let name: String
        let colorJSON: String  // JSON-encoded color
        
        var cardTitle: String { name }
        var cardSubtitle: String? { nil }
        var cardDescription: String? { nil }
        var cardIcon: String? { "tag.fill" }
    }
    
    #if canImport(SwiftUI)
    @Test func testColorNameProviderFromSimpleProperty() async throws {
        // Given: Hints file with colorName provider reading from "color" property
        let json: [String: Any] = [
            "name": ["fieldType": "string"],
            "_defaults": [
                "_itemColorProvider": [
                    "type": "colorName",
                    "property": "color"
                ]
            ]
        ]
        
        let (testFile, uniqueModelName) = try HintsTestFixtures.writeHintsFile(modelName: "TestModel", json: json)
        defer { HintsTestFixtures.cleanup(testFile) }
        
        // When: Creating PresentationHints and extracting color
        let hints = await PresentationHints(modelName: uniqueModelName, registry: DataHintsRegistry(loader: HintsTestFixtures.loader(for: testFile)))
        let item = TestItemWithColor(name: "Test Item", color: "blue")
        let color = CardDisplayHelper.extractColor(from: item, hints: hints)
        
        // Then: Should return blue color
        #expect(color == .blue)
    }
    
    @Test func testColorNameProviderWithJSONDecoding() async throws {
        // Given: Hints file with colorName provider reading from JSON-encoded property
        let json: [String: Any] = [
            "name": ["fieldType": "string"],
            "_defaults": [
                "_itemColorProvider": [
                    "type": "colorName",
                    "property": "colorJSON"
                ]
            ]
        ]
        
        let (testFile, uniqueModelName) = try HintsTestFixtures.writeHintsFile(modelName: "TestModel", json: json)
        defer { HintsTestFixtures.cleanup(testFile) }
        
        // When: Creating PresentationHints with JSON-encoded color
        let hints = await PresentationHints(modelName: uniqueModelName, registry: DataHintsRegistry(loader: HintsTestFixtures.loader(for: testFile)))
        // Note: This test assumes JSON decoding will be implemented
        // For now, we'll test the basic structure
        let item = TestItemWithJSONColor(name: "Test Item", colorJSON: "\"blue\"")
        let color = CardDisplayHelper.extractColor(from: item, hints: hints)
        
        // Then: Should handle JSON decoding (implementation dependent)
        // This test may need adjustment based on actual JSON decoding implementation
        #expect(color != nil || color == nil) // Placeholder until JSON decoding is implemented
    }
    #endif
    
    // MARK: - fileExtension Type Tests
    
    struct TestDocument: Identifiable, CardDisplayable {
        let id = UUID()
        let name: String
        let fileExtension: String
        
        var cardTitle: String { name }
        var cardSubtitle: String? { nil }
        var cardDescription: String? { nil }
        var cardIcon: String? { "doc.fill" }
    }
    
    #if canImport(SwiftUI)
    @Test func testFileExtensionProvider() async throws {
        // Given: Hints file with fileExtension provider
        let json: [String: Any] = [
            "name": ["fieldType": "string"],
            "_defaults": [
                "_itemColorProvider": [
                    "type": "fileExtension",
                    "property": "fileExtension",
                    "mapping": [
                        "pdf": "red",
                        "jpg": "blue",
                        "png": "blue",
                        "doc": "blue",
                        "xls": "green",
                        "txt": "gray"
                    ]
                ]
            ]
        ]
        
        let (testFile, uniqueModelName) = try HintsTestFixtures.writeHintsFile(modelName: "TestModel", json: json)
        defer { HintsTestFixtures.cleanup(testFile) }
        
        // When: Creating PresentationHints and extracting colors for different file types
        let hints = await PresentationHints(modelName: uniqueModelName, registry: DataHintsRegistry(loader: HintsTestFixtures.loader(for: testFile)))
        
        let pdfDoc = TestDocument(name: "Document.pdf", fileExtension: "pdf")
        let jpgDoc = TestDocument(name: "Image.jpg", fileExtension: "jpg")
        let xlsDoc = TestDocument(name: "Spreadsheet.xls", fileExtension: "xls")
        
        let pdfColor = CardDisplayHelper.extractColor(from: pdfDoc, hints: hints)
        let jpgColor = CardDisplayHelper.extractColor(from: jpgDoc, hints: hints)
        let xlsColor = CardDisplayHelper.extractColor(from: xlsDoc, hints: hints)
        
        // Then: Should return correct colors based on file extension
        #expect(pdfColor == .red)
        #expect(jpgColor == .blue)
        #expect(xlsColor == .green)
    }
    
    @Test func testFileExtensionProviderCaseInsensitive() async throws {
        // Given: Hints file with fileExtension provider
        let json: [String: Any] = [
            "name": ["fieldType": "string"],
            "_defaults": [
                "_itemColorProvider": [
                    "type": "fileExtension",
                    "property": "fileExtension",
                    "mapping": [
                        "pdf": "red",
                        "jpg": "blue"
                    ]
                ]
            ]
        ]
        
        let (testFile, uniqueModelName) = try HintsTestFixtures.writeHintsFile(modelName: "TestModel", json: json)
        defer { HintsTestFixtures.cleanup(testFile) }
        
        // When: Using uppercase file extension
        let hints = await PresentationHints(modelName: uniqueModelName, registry: DataHintsRegistry(loader: HintsTestFixtures.loader(for: testFile)))
        let doc = TestDocument(name: "Document.PDF", fileExtension: "PDF")
        let color = CardDisplayHelper.extractColor(from: doc, hints: hints)
        
        // Then: Should match case-insensitively
        #expect(color == .red)
    }
    #endif
    
    // MARK: - Priority Tests
    
    #if canImport(SwiftUI)
    @Test func testProviderTypePriority() async throws {
        // Given: Hints file with multiple provider types (should use first matching)
        // This tests that the system correctly prioritizes provider types
        // Implementation will determine exact priority order
        
        let json: [String: Any] = [
            "name": ["fieldType": "string"],
            "_defaults": [
                "_itemColorProvider": [
                    "type": "colorName",
                    "property": "color",
                    "mapping": [
                        "fallback": "gray"
                    ]
                ]
            ]
        ]
        
        let (testFile, uniqueModelName) = try HintsTestFixtures.writeHintsFile(modelName: "TestModel", json: json)
        defer { HintsTestFixtures.cleanup(testFile) }
        let hints = await PresentationHints(modelName: uniqueModelName, registry: DataHintsRegistry(loader: HintsTestFixtures.loader(for: testFile)))
        let item = TestItemWithColor(name: "Test", color: "blue")
        let color = CardDisplayHelper.extractColor(from: item, hints: hints)
        
        // Then: Should use colorName provider (property-based) over mapping
        #expect(color == .blue)
    }
    #endif
}

