import Foundation
import Testing
@testable import YoChampsCore

/// Output budget, truncation and usage forwarding: the engine's side of the
/// provider contract added with ADR 0014.
@Suite("CompanionEngine output budget")
struct CompanionEngineOutputTests {
    private let agent = AgentDefinition(
        id: "champ",
        name: "Champ",
        systemPrompt: "You are Champ.",
        model: "mock-model"
    )

    private func makeEngine(
        _ behavior: SpyProvider.Behavior,
        finishReason: FinishReason = .stop,
        usage: LLMUsage? = nil
    ) -> CompanionEngine {
        CompanionEngine(
            provider: SpyProvider(behavior: behavior, finishReason: finishReason, usage: usage),
            agent: agent
        )
    }

    @Test("caps the output tokens at the product default")
    func capsOutputTokens() async {
        let recorder = RequestRecorder()
        let engine = CompanionEngine(
            provider: SpyProvider(recorder: recorder, behavior: .reply(["ok"])),
            agent: agent
        )

        for await _ in await engine.ask("hello") {}

        #expect(recorder.requests.first?.maxTokens == 8192)
    }

    @Test("reports truncation before completing when the output limit was hit")
    func truncationIsReported() async {
        let engine = makeEngine(.reply(["one"]), finishReason: .length)

        var events: [CompanionEvent] = []
        for await event in await engine.ask("hello") {
            events.append(event)
        }

        #expect(events == [
            .state(.thinking),
            .state(.streaming),
            .textDelta("one"),
            .state(.happy),
            .truncated,
            .completed,
        ])
    }

    @Test("a normal stop does not report truncation")
    func normalStopIsNotTruncated() async {
        let engine = makeEngine(.reply(["one"]), finishReason: .stop)

        var events: [CompanionEvent] = []
        for await event in await engine.ask("hello") {
            events.append(event)
        }

        #expect(!events.contains(.truncated))
        #expect(events.last == .completed)
    }

    @Test("forwards provider usage before completing")
    func usageIsForwarded() async {
        let engine = makeEngine(
            .reply(["one"]),
            usage: LLMUsage(promptTokens: 3, completionTokens: 2)
        )

        var events: [CompanionEvent] = []
        for await event in await engine.ask("hello") {
            events.append(event)
        }

        #expect(events == [
            .state(.thinking),
            .state(.streaming),
            .textDelta("one"),
            .usage(.init(promptTokens: 3, completionTokens: 2)),
            .state(.happy),
            .completed,
        ])
    }
}
