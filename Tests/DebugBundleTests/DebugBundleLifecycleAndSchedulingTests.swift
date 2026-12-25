import Foundation
import XCTest
@testable import DebugBundle
import DebugBundleTestSupport

final class DebugBundleLifecycleAndSchedulingTests: XCTestCase {
    func testIdleClientNeverSchedulesFlushWakeups() async {
        let sleeper = CancellableTestSleeper()
        let transport = RecordingTransport()
        let client = makeIsolatedClient(
            config: DebugBundleConfig(projectToken: "token", service: "checkout-ios", batchSize: 10, flushInterval: 5),
            transport: transport,
            sleep: { interval in await sleeper.wait(interval: interval) },
            random: { 0 }
        )

        await client.waitForPendingCapture()
        try? await Task.sleep(nanoseconds: 30_000_000)

        let waitCalls = await sleeper.waitCallCount()
        XCTAssertEqual(waitCalls, 0)
        client.dispose()
    }

    func testOnDemandFlushStopsAfterQueueDrainsAndCancelsOnExplicitFlushAndDispose() async {
        let sleeper = CancellableTestSleeper()
        let transport = RecordingTransport()
        let client = makeIsolatedClient(
            config: DebugBundleConfig(projectToken: "token", service: "checkout-ios", batchSize: 10, flushInterval: 60),
            transport: transport,
            sleep: { interval in await sleeper.wait(interval: interval) },
            random: { 0 }
        )

        // 1. Enqueue one event -> schedules exactly one delayed flush; once flushed, stays idle.
        client.captureMessage("first-on-demand", level: .error)
        await sleeper.waitUntilHasWaiter()
        let firstWaitCalls = await sleeper.waitCallCount()
        XCTAssertEqual(firstWaitCalls, 1)

        await sleeper.advanceOneTick()
        let delivered = await waitForEventCount(on: transport, minimum: 1)
        XCTAssertEqual(delivered, 1)

        try? await Task.sleep(nanoseconds: 30_000_000)
        let afterDrainCalls = await sleeper.waitCallCount()
        XCTAssertEqual(afterDrainCalls, 1)

        // 2. Explicit flush cancels pending delayed flush without waiting for interval.
        client.captureMessage("cancel-on-flush", level: .error)
        await sleeper.waitUntilHasWaiter()
        await client.flush()
        let cancelAfterFlush = await sleeper.waitForCancellations(minimum: 1)
        XCTAssertEqual(cancelAfterFlush, 1)
        let deliveredAfterFlush = await transport.recordedBatches().flatMap { $0 }.count
        XCTAssertEqual(deliveredAfterFlush, 2)

        // 3. Dispose cancels pending delayed flush cleanly.
        client.captureMessage("cancel-on-dispose", level: .error)
        await sleeper.waitUntilHasWaiter()
        client.dispose()
        let cancelAfterDispose = await sleeper.waitForCancellations(minimum: 2)
        XCTAssertEqual(cancelAfterDispose, 2)
    }

    func testRetryableFailureReschedulesOnDemandFlushUntilQueueDrains() async {
        let sleeper = CancellableTestSleeper()
        let transport = RetryOnceTransport()
        var now = Date(timeIntervalSince1970: 1_000)
        let client = makeIsolatedClient(
            config: DebugBundleConfig(projectToken: "token", service: "checkout-ios", batchSize: 10, flushInterval: 60),
            transport: transport,
            clock: { now },
            sleep: { interval in await sleeper.wait(interval: interval) },
            random: { 0 }
        )

        client.captureMessage("retry-then-drain", level: .error)
        await sleeper.waitUntilHasWaiter()
        await sleeper.advanceOneTick()

        // First flush hits 503 -> queue stays non-empty -> reschedules a second one-shot flush.
        await sleeper.waitUntilHasWaiter()
        let callsAfterRetry = await sleeper.waitCallCount()
        XCTAssertEqual(callsAfterRetry, 2)

        now = now.addingTimeInterval(5)
        await sleeper.advanceOneTick()
        let totalAttempts = await transport.waitForAttempts(minimum: 2)
        XCTAssertEqual(totalAttempts, 2)

        // Queue is now empty -> no further wakeups scheduled.
        try? await Task.sleep(nanoseconds: 30_000_000)
        let finalCalls = await sleeper.waitCallCount()
        XCTAssertEqual(finalCalls, 2)
        client.dispose()
    }

    func testDefaultDeviceContextReportsAvailableMemoryRatherThanTotalPhysicalMemory() async throws {
        let available = debugBundleAvailableMemoryBytes()
        let physical = Int64(min(ProcessInfo.processInfo.physicalMemory, UInt64(Int64.max)))
        let freeBytes = try XCTUnwrap(available)
        XCTAssertGreaterThan(freeBytes, 0)
        XCTAssertLessThan(freeBytes, physical)

        let transport = RecordingTransport()
        let client = DebugBundleClient(
            config: DebugBundleConfig(projectToken: "token", service: "checkout-ios", flushInterval: 60),
            transport: transport,
            queueStore: InMemoryTestQueueStore(),
            remoteConfigClient: SilentRemoteConfigClient(),
            connectivityMonitor: AlwaysConnectedMonitor(),
            random: { 0 }
        )
        client.captureMessage("memory telemetry check", level: .error)
        await client.flush()
        client.dispose()

        let events = await transport.recordedBatches().flatMap { $0 }
        let event = try XCTUnwrap(events.first)
        let reported = try XCTUnwrap(event.device.freeMemoryBytes)
        XCTAssertGreaterThan(reported, 0)
        XCTAssertLessThan(reported, physical)
    }

    func testMemoryWarningObserverRecordsBreadcrumbAndCleansUpOnDispose() async throws {
        let center = NotificationCenter()
        let notificationName = Notification.Name("DebugBundleTestMemoryWarning")
        let transport = RecordingTransport()
        let client = makeIsolatedClient(
            config: DebugBundleConfig(projectToken: "token", service: "checkout-ios", flushInterval: 60),
            transport: transport,
            random: { 0 }
        )
        client.installMemoryWarningObserver(center: center, name: notificationName)
        client.recordScreen("Checkout", source: "manual")

        center.post(name: notificationName, object: nil)
        client.captureException(NSError(domain: "Memory", code: 1, userInfo: [NSLocalizedDescriptionKey: "oom risk"]))
        await client.flush()

        let events = await transport.recordedBatches().flatMap { $0 }
        let exception = try XCTUnwrap(events.first { $0.eventType == DebugBundleEventType.frontendException })
        let breadcrumbs = try XCTUnwrap(exception.payload["breadcrumbs"]?.arrayValue)
        let memoryBreadcrumb = try XCTUnwrap(breadcrumbs.first {
            $0.objectValue?["breadcrumb_type"] == .string("memory_warning")
        })
        XCTAssertEqual(memoryBreadcrumb.objectValue?["route"], .string("Checkout"))
        XCTAssertEqual(memoryBreadcrumb.objectValue?["data"]?.objectValue?["source"], .string("system_memory_warning"))

        // After dispose, posting notifications no longer records breadcrumbs.
        client.dispose()
        center.post(name: notificationName, object: nil)
        XCTAssertTrue(client.breadcrumbs.isEmpty)
    }
}

private func waitForEventCount(on transport: RecordingTransport, minimum: Int) async -> Int {
    for _ in 0 ..< 100 {
        let count = await transport.recordedBatches().flatMap { $0 }.count
        if count >= minimum { return count }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    return await transport.recordedBatches().flatMap { $0 }.count
}

private actor CancellableTestSleeper {
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Void, Never>)] = []
    private var calls = 0
    private var cancellations = 0

    func wait(interval: TimeInterval) async {
        guard interval > 0 else { return }
        calls += 1
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiters.append((id: id, continuation: continuation))
            }
        } onCancel: {
            Task { await self.cancel(id: id) }
        }
    }

    private func cancel(id: UUID) {
        if let index = waiters.firstIndex(where: { $0.id == id }) {
            let entry = waiters.remove(at: index)
            cancellations += 1
            entry.continuation.resume()
        }
    }

    func waitUntilHasWaiter() async {
        for _ in 0 ..< 200 {
            if !waiters.isEmpty { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    func advanceOneTick() {
        guard !waiters.isEmpty else { return }
        waiters.removeFirst().continuation.resume()
    }

    func waitCallCount() -> Int { calls }
    func cancellationCount() -> Int { cancellations }

    func waitForCancellations(minimum: Int) async -> Int {
        for _ in 0 ..< 200 {
            if cancellations >= minimum { return cancellations }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return cancellations
    }
}

private actor RetryOnceTransport: DebugBundleTransporting {
    private var attempts = 0

    func send(events: [DebugBundleEventEnvelope], config: DebugBundleConfig) async throws -> DebugBundleTransportResult {
        attempts += 1
        return DebugBundleTransportResult(statusCode: attempts == 1 ? 503 : 202)
    }

    func waitForAttempts(minimum: Int) async -> Int {
        for _ in 0 ..< 200 {
            if attempts >= minimum { return attempts }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return attempts
    }
}

private final class InMemoryTestQueueStore: DebugBundleQueueStoring {
    private let lock = NSLock()
    private var events: [DebugBundleEventEnvelope] = []
    func load(now: Date, ttl: TimeInterval) -> [DebugBundleEventEnvelope] {
        lock.lock(); defer { lock.unlock() }; return events
    }
    func persist(_ events: [DebugBundleEventEnvelope]) {
        lock.lock(); defer { lock.unlock() }; self.events = events
    }
}

private struct SilentRemoteConfigClient: DebugBundleRemoteConfigClienting {
    func fetch(request: DebugBundleRemoteConfigRequest) async -> DebugBundleRemoteConfigResult { .failed }
}

private final class AlwaysConnectedMonitor: DebugBundleConnectivityMonitoring {
    var currentStatus: DebugBundleConnectivityStatus { .connected }
    func setUpdateHandler(_ handler: (@Sendable (DebugBundleConnectivityStatus) -> Void)?) {}
}
