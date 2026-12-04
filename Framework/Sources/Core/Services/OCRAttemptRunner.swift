//
//  OCRAttemptRunner.swift
//  SixLayerFramework
//
//  Bounded async TaskGroup fan-out for OCR attempt ledgers (#771).
//

import Foundation

/// Runs OCR attempt children concurrently with a worker budget.
///
/// Children return rows; the parent merges — no shared mutable ledger.
/// Cancel keeps finished rows and fills never-completed inputs with
/// ``cancelledRecord`` (partial ledger, not empty `attempts`).
public enum OCRAttemptRunner: Sendable {

    /// Map each input to an ``OCRAttemptRecord`` with at most
    /// ``OCRConcurrencyLimit/resolvedWorkerCount`` concurrent tasks.
    /// Results are in input order.
    ///
    /// Stubbed for #771 deliberate red: returns an empty array.
    public static func mapAttempts<Input: Sendable>(
        _ inputs: [Input],
        limit: OCRConcurrencyLimit = .allCores,
        cancelledRecord: @Sendable (Input) -> OCRAttemptRecord,
        operation: @Sendable (Input) async -> OCRAttemptRecord
    ) async -> [OCRAttemptRecord] {
        _ = (limit, cancelledRecord, operation)
        return []
    }
}
