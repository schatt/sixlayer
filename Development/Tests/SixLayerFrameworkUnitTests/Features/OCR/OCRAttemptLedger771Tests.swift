//
//  OCRAttemptLedger771Tests.swift
//  SixLayerFrameworkUnitTests
//
//  OCR attempt ledger contract (#771): attempts rename, chosen, detail,
//  concurrencyLimit, cancelled attempt outcome.
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("OCR attempt ledger (#771)")
struct OCRAttemptLedger771Tests {

    // MARK: - Attempt record surface

    @Test func attemptRecord_carriesChosenDecisionNoteAndMetrics() {
        let row = OCRAttemptRecord(
            id: "dualPass:3/lattice",
            text: "32.88",
            confidence: 0.95,
            duration: 0.02,
            outcome: .success,
            chosen: true,
            decisionNote: "higher quality than dualPass:0",
            metrics: ["quality": 12]
        )

        #expect(row.chosen == true)
        #expect(row.decisionNote == "higher quality than dualPass:0")
        #expect(row.metrics["quality"] == 12)
        #expect(row.boundingBoxes.isEmpty)
        #expect(row.fieldSegments.isEmpty)
        #expect(row.recognizedTexts.isEmpty)
    }

    @Test func attemptOutcome_includesCancelled() {
        let row = OCRAttemptRecord(
            id: "dualPass:3/deskew:-1",
            text: nil,
            confidence: 0,
            outcome: .cancelled,
            chosen: false
        )

        #expect(row.outcome == .cancelled)
        #expect(row.text == nil)
    }

    @Test func ocrResult_exposesAttempts_notBreakdown() {
        let lattice = OCRAttemptRecord(
            id: "lattice",
            text: "32.88",
            confidence: 1,
            duration: 0.01,
            outcome: .success,
            chosen: true
        )
        let result = OCRResult(
            extractedText: "32.88",
            confidence: 1,
            attempts: [lattice]
        )

        #expect(result.attempts.count == 1)
        #expect(result.attempts[0].id == "lattice")
        #expect(result.attempts[0].chosen == true)
    }

    @Test func siblingAttempts_allowOneChosenPerLevel() {
        let untilted = OCRAttemptRecord(
            id: "dualPass:0",
            text: "3125",
            confidence: 0.8,
            outcome: .success,
            chosen: false,
            decisionNote: "lost on quality"
        )
        let tilted = OCRAttemptRecord(
            id: "dualPass:3",
            text: "31.25",
            confidence: 0.9,
            outcome: .success,
            chosen: true,
            decisionNote: "single-decimal price"
        )
        let result = OCRResult(
            extractedText: "31.25",
            confidence: 0.9,
            attempts: [untilted, tilted]
        )

        let dualPassChosen = result.attempts.filter { $0.id.hasPrefix("dualPass:") && !$0.id.contains("/") }
        #expect(dualPassChosen.filter(\.chosen).count == 1)
        #expect(result.attempts.first { $0.id == "dualPass:0" }?.text == "3125")
        #expect(result.attempts.first { $0.id == "dualPass:0" }?.chosen == false)
    }

    // MARK: - OCRContext knobs

    @Test func context_defaultsAttemptDetailToSummary() {
        let context = OCRContext()

        #expect(context.attemptDetail == .summary)
    }

    @Test func context_defaultsConcurrencyLimitToAllCores() {
        let context = OCRContext()

        #expect(context.concurrencyLimit == .allCores)
    }

    @Test func concurrencyLimit_coresClampsToAtLeastOne() {
        #expect(OCRConcurrencyLimit.cores(0).resolvedWorkerCount >= 1)
        #expect(OCRConcurrencyLimit.cores(4).resolvedWorkerCount == 4)
    }

    @Test func concurrencyLimit_allCores_isPositive() {
        #expect(OCRConcurrencyLimit.allCores.resolvedWorkerCount >= 1)
    }

    // MARK: - Host gate replaces filtered(by:)

    @Test func hostGatesOnConfidence_withoutFilteredHelper() {
        let result = OCRResult(
            extractedText: "7.740",
            confidence: 0.1,
            fieldSegments: [
                "volume": OCRFieldSegment(
                    text: "7.740",
                    boundingBox: CGRect(x: 0.2, y: 0.4, width: 0.2, height: 0.1),
                    confidence: 0.9
                )
            ]
        )

        let accepted = result.confidence >= 0.5 ? result : nil
        #expect(accepted == nil)
        #expect(result.fieldSegments["volume"]?.text == "7.740")
    }
}
