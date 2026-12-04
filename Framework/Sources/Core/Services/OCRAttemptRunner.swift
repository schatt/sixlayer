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

    /// Run `operation` for each input with at most
    /// ``OCRConcurrencyLimit/resolvedWorkerCount`` concurrent tasks.
    /// Results are in input order; `nil` means the input never completed
    /// (cancel before finish).
    public static func mapBounded<Input: Sendable, Output: Sendable>(
        _ inputs: [Input],
        limit: OCRConcurrencyLimit = .allCores,
        operation: @escaping @Sendable (Input) async -> Output
    ) async -> [Output?] {
        guard !inputs.isEmpty else { return [] }
        let workerLimit = limit.resolvedWorkerCount
        var results = [Output?](repeating: nil, count: inputs.count)

        await withTaskGroup(of: (Int, Output).self) { group in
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
                        let value = await operation(input)
                        return (index, value)
                    }
                }
            }

            enqueueAvailable()
            for await (index, value) in group {
                inFlight -= 1
                results[index] = value
                if Task.isCancelled {
                    group.cancelAll()
                } else {
                    enqueueAvailable()
                }
            }
        }

        return results
    }

    /// Map each input to an ``OCRAttemptRecord`` with at most
    /// ``OCRConcurrencyLimit/resolvedWorkerCount`` concurrent tasks.
    /// Results are in input order. Incomplete inputs use ``cancelledRecord``.
    public static func mapAttempts<Input: Sendable>(
        _ inputs: [Input],
        limit: OCRConcurrencyLimit = .allCores,
        cancelledRecord: @escaping @Sendable (Input) -> OCRAttemptRecord,
        operation: @escaping @Sendable (Input) async -> OCRAttemptRecord
    ) async -> [OCRAttemptRecord] {
        let outputs = await mapBounded(inputs, limit: limit, operation: operation)
        return inputs.enumerated().map { index, input in
            outputs[index] ?? cancelledRecord(input)
        }
    }
}
