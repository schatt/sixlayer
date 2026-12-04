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
    public static func mapAttempts<Input: Sendable>(
        _ inputs: [Input],
        limit: OCRConcurrencyLimit = .allCores,
        cancelledRecord: @escaping @Sendable (Input) -> OCRAttemptRecord,
        operation: @escaping @Sendable (Input) async -> OCRAttemptRecord
    ) async -> [OCRAttemptRecord] {
        guard !inputs.isEmpty else { return [] }
        let workerLimit = limit.resolvedWorkerCount
        var results = [OCRAttemptRecord?](repeating: nil, count: inputs.count)

        await withTaskGroup(of: (Int, OCRAttemptRecord).self) { group in
            var nextIndex = 0
            var inFlight = 0

            func enqueueAvailable() {
                while inFlight < workerLimit, nextIndex < inputs.count {
                    if Task.isCancelled { return }
                    let index = nextIndex
                    nextIndex += 1
                    inFlight += 1
                    let input = inputs[index]
                    group.addTask {
                        let record = await operation(input)
                        return (index, record)
                    }
                }
            }

            enqueueAvailable()
            for await (index, record) in group {
                inFlight -= 1
                results[index] = record
                if Task.isCancelled {
                    group.cancelAll()
                } else {
                    enqueueAvailable()
                }
            }
        }

        return inputs.enumerated().map { index, input in
            results[index] ?? cancelledRecord(input)
        }
    }
}
