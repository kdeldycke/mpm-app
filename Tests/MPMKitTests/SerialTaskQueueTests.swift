import MPMKit
import Testing

private actor Recorder {
    private(set) var events: [String] = []

    func record(_ event: String) {
        events.append(event)
    }
}

struct SerialTaskQueueTests {
    /// The interleaving regression test: a slow first operation must fully
    /// finish before a concurrently enqueued second one starts. This is the
    /// guarantee a reentrant actor cannot give.
    @Test func fifoOrderingUnderConcurrency() async throws {
        let queue = SerialTaskQueue()
        let recorder = Recorder()

        async let first: Void = queue.enqueue {
            await recorder.record("start1")
            try? await Task.sleep(nanoseconds: 200_000_000)
            await recorder.record("end1")
        }
        // Give the first enqueue time to register before the second.
        try await Task.sleep(nanoseconds: 50_000_000)
        async let second: Void = queue.enqueue {
            await recorder.record("start2")
            await recorder.record("end2")
        }

        _ = try await first
        _ = try await second

        let events = await recorder.events
        #expect(events == ["start1", "end1", "start2", "end2"])
    }

    @Test func returnsOperationValue() async throws {
        let queue = SerialTaskQueue()
        let value = try await queue.enqueue { 42 }
        #expect(value == 42)
    }

    @Test func failureDoesNotBlockTheQueue() async throws {
        struct Boom: Error {}
        let queue = SerialTaskQueue()

        await #expect(throws: Boom.self) {
            _ = try await queue.enqueue { () -> Int in
                throw Boom()
            }
        }

        let value = try await queue.enqueue { "still alive" }
        #expect(value == "still alive")
    }
}
