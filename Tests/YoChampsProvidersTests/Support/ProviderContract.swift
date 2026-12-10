import Testing
import YoChampsCore

/// The provider behaviour both the mock and the real client must satisfy.
enum ProviderContract {
    static func streamsAnswer(
        _ provider: any LLMProvider,
        request: LLMRequest,
        expectedDeltas: [String],
        expectedFinish: FinishReason? = nil
    ) async throws {
        var events: [LLMEvent] = []
        for try await event in provider.stream(request) {
            events.append(event)
        }

        let deltas = events.compactMap { event -> String? in
            guard case let .textDelta(delta) = event else { return nil }
            return delta
        }
        let finishes = events.filter { event in
            if case .done = event {
                true
            } else {
                false
            }
        }
        #expect(deltas == expectedDeltas)
        #expect(finishes.count == 1)
        let lastIsDone = events.last.map { event in
            if case .done = event {
                true
            } else {
                false
            }
        } ?? false
        #expect(lastIsDone, "the last event must be .done")
        if let expectedFinish {
            #expect(events.last == .done(expectedFinish))
        }
    }

    static func failure(
        _ provider: any LLMProvider,
        request: LLMRequest,
        expected: LLMError
    ) async {
        var events: [LLMEvent] = []
        var caught: LLMError?
        do {
            for try await event in provider.stream(request) {
                events.append(event)
            }
        } catch {
            caught = error as? LLMError
        }

        let deltas = events.compactMap { event -> String? in
            guard case let .textDelta(delta) = event else { return nil }
            return delta
        }
        #expect(caught == expected)
        #expect(deltas.isEmpty)
        #expect(!events.contains {
            if case .done = $0 {
                true
            } else {
                false
            }
        })
    }

    static func emptyResponse(_ provider: any LLMProvider, request: LLMRequest) async {
        await failure(provider, request: request, expected: .emptyResponse)
    }
}
