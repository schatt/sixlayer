//
//  DisplayOCRSuggestionStatus803Tests.swift
//  SixLayerFrameworkUnitTests
//
//  applySuggestions status notices go through the string catalog (#803).
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("Display OCR suggestion status (#803)")
struct DisplayOCRSuggestionStatus803Tests {
    private let box = CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.15)

    private func localize(_ key: String, _ arguments: [String]) -> String {
        "L10N|\(key)|\(arguments.joined(separator: ","))"
    }

    @Test func emptyDecodeNoticeUsesLocalizer() {
        var draft = DisplayOCRLabelDraft()
        draft.addRowBox(box)
        let generation = draft.generation

        let notice = draft.applySuggestions([], requestGeneration: generation, localize: localize)

        #expect(notice == "L10N|Decode returned no rows; boxes and text kept|")
    }

    @Test func mismatchNoticePassesRowAndBoxCounts() {
        var draft = DisplayOCRLabelDraft()
        draft.addRowBox(box)
        draft.addRowBox(CGRect(x: 0.1, y: 0.6, width: 0.6, height: 0.15))
        let generation = draft.generation

        let notice = draft.applySuggestions(["32.88"], requestGeneration: generation, localize: localize)

        #expect(notice == "L10N|OCR found %@ row(s) for %@ box(es); check pairing|1,2")
    }

    @Test func matchedNoticePassesRowCount() {
        var draft = DisplayOCRLabelDraft()
        draft.addRowBox(box)
        let generation = draft.generation

        let notice = draft.applySuggestions(["32.88"], requestGeneration: generation, localize: localize)

        #expect(notice == "L10N|Decoded %@ row(s)|1")
    }

    @Test func publicEmptyNoticeUsesGermanCatalog() {
        var draft = DisplayOCRLabelDraft()
        draft.addRowBox(box)
        let generation = draft.generation

        let notice = draft.applySuggestions(
            [],
            requestGeneration: generation,
            locale: Locale(identifier: "de")
        )

        #expect(notice == "Dekodierung lieferte keine Zeilen; Boxen und Text bleiben erhalten")
    }

    @Test func publicMismatchNoticeUsesGermanCatalog() {
        var draft = DisplayOCRLabelDraft()
        draft.addRowBox(box)
        draft.addRowBox(CGRect(x: 0.1, y: 0.6, width: 0.6, height: 0.15))
        let generation = draft.generation

        let notice = draft.applySuggestions(
            ["32.88"],
            requestGeneration: generation,
            locale: Locale(identifier: "de")
        )

        #expect(notice == "OCR hat 1 Zeile(n) für 2 Box(en) gefunden; Paarung prüfen")
    }

    @Test func publicMatchedNoticeUsesGermanCatalog() {
        var draft = DisplayOCRLabelDraft()
        draft.addRowBox(box)
        let generation = draft.generation

        let notice = draft.applySuggestions(
            ["32.88"],
            requestGeneration: generation,
            locale: Locale(identifier: "de")
        )

        #expect(notice == "1 Zeile(n) dekodiert")
    }
}
