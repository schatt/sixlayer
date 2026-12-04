//
//  OCRAttemptRunner771Tests.swift
//  SixLayerFrameworkUnitTests
//
//  Bounded async attempt fan-out (#771).
//

import Foundation
import Testing
@testable import SixLayerFramework

@Suite("OCRAttemptRunner (#771)")
struct OCRAttemptRunner771Tests {

    @Test func mapAttempts_returnsOneRecordPerInput_inOrder() async {
        let inputs = ["a", "b", "c"]
        let rows = await OCRAttemptRunner.mapAttempts(
            inputs,
            limit: .cores(2),
            cancelledRecord: { id in
                OCRAttemptRecord(id: id, text: nil, confidence: 0, outcome: .cancelled)
            },
            operation: { id in
                OCRAttemptRecord(id: id, text: id, confidence: 1, outcome: .success, chosen: false)
            }
        )

        #expect(rows.map(\.id) == ["a", "b", "c"])
        #expect(rows.allSatisfy { $0.outcome == .success })
        #expect(rows.allSatisfy { $0.text == $0.id })
    }

    @Test func mapAttempts_respectsCoreBudget() async {
        let lock = NSLock()
        var inFlight = 0
        var peak = 0
        let inputs = Array(0..<8)

        _ = await OCRAttemptRunner.mapAttempts(
            inputs,
            limit: .cores(2),
            cancelledRecord: { i in
                OCRAttemptRecord(id: "\(i)", text: nil, confidence: 0, outcome: .cancelled)
            },
            operation: { i in
                lock.lock()
                inFlight += 1
                peak = max(peak, inFlight)
                lock.unlock()
                try? await Task.sleep(nanoseconds: 30_000_000)
                lock.lock()
                inFlight -= 1
                lock.unlock()
                return OCRAttemptRecord(id: "\(i)", text: nil, confidence: 1, outcome: .success)
            }
        )

        #expect(peak <= 2)
        #expect(peak >= 1)
    }

    @Test func mapAttempts_onCancel_keepsFinishedAndMarksRemainderCancelled() async {
        let started = NSLock()
        var startedCount = 0
        let gate = AsyncGate()

        let task = Task {
            await OCRAttemptRunner.mapAttempts(
                Array(0..<4),
                limit: .cores(2),
                cancelledRecord: { i in
                    OCRAttemptRecord(id: "item:\(i)", text: nil, confidence: 0, outcome: .cancelled)
                },
                operation: { i in
                    started.lock()
                    startedCount += 1
                    let n = startedCount
                    started.unlock()
                    if n <= 2 {
                        await gate.wait()
                        return OCRAttemptRecord(
                            id: "item:\(i)",
                            text: "ok",
                            confidence: 1,
                            outcome: .success
                        )
                    }
                    return OCRAttemptRecord(
                        id: "item:\(i)",
                        text: nil,
                        confidence: 0,
                        outcome: .cancelled
                    )
                }
            )
        }

        // Wait until two workers are blocked on the gate, then cancel.
        for _ in 0..<50 {
            started.lock()
            let n = startedCount
            started.unlock()
            if n >= 2 { break }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        task.cancel()
        await gate.open()
        let rows = await task.value

        #expect(rows.count == 4)
        let successes = rows.filter { $0.outcome == .success }
        let cancelled = rows.filter { $0.outcome == .cancelled }
        #expect(successes.count >= 1)
        #expect(cancelled.count >= 1)
        #expect(successes.count + cancelled.count == 4)
        #expect(!rows.isEmpty)
    }
}

/// Releases waiters when `open()` is called.
private actor AsyncGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { cont in
            waiters.append(cont)
        }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters = []
        for cont in pending { cont.resume() }
    }
}
