import Foundation
import Testing
import YoChampsCore
@testable import YoChampsProviders

/// Finish reason and usage decoding: the provider's side of ADR 0014.
@Suite("OpenAI-compatible output contract")
struct OpenAICompatibleProviderOutputTests {
    private let request = LLMRequest(
        model: "test-model",
        messages: [LLMMessage(role: .user, content: "hello")],
        headers: ["X-Test": "yes"]
    )

    private let done = "data: [DONE]\n\n"

    private func delta(_ text: String) -> String {
        "data: {\"choices\":[{\"delta\":{\"content\":\"\(text)\"},\"finish_reason\":null}]}\n\n"
    }

    private func finish(_ reason: String) -> String {
        "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"\(reason)\"}]}\n\n"
    }

    private func makeProvider(_ transport: FakeTransport) -> OpenAICompatibleProvider {
        OpenAICompatibleProvider(
            configuration: .init(baseURL: URL(string: "https://example.test/v1")!),
            transport: transport
        )
    }

    private func collectedEvents(_ sse: String) async throws -> [LLMEvent] {
        let transport = FakeTransport()
        await transport.enqueue(status: 200, sse: sse)
        var collected: [LLMEvent] = []
        for try await event in makeProvider(transport).stream(request) {
            collected.append(event)
        }
        return collected
    }

    @Test("maps the wire finish_reason to the domain enum")
    func finishReasonMapping() async throws {
        let cases: [(String, FinishReason)] = [
            ("stop", .stop),
            ("length", .length),
            ("content_filter", .contentFilter),
            ("tool_calls", .toolCalls),
            ("insufficient_system_resource", .other("insufficient_system_resource")),
        ]
        for (wire, expected) in cases {
            let events = try await collectedEvents(delta("ok") + finish(wire) + done)
            #expect(events.last == .done(expected), "wire value \(wire)")
        }
    }

    @Test("an absent finish_reason maps to other(nil)")
    func absentFinishReason() async throws {
        let events = try await collectedEvents(delta("ok") + done)
        #expect(events.last == .done(.other(nil)))
    }

    @Test("emits usage from the final chunk before done")
    func usageFromFinalChunk() async throws {
        let usage = "data: {\"choices\":[],\"usage\":{\"prompt_tokens\":11,\"completion_tokens\":7}}\n\n"
        let events = try await collectedEvents(delta("ok") + finish("stop") + usage + done)

        #expect(events == [
            .textDelta("ok"),
            .usage(.init(promptTokens: 11, completionTokens: 7)),
            .done(.stop),
        ])
    }

    @Test("a stream without usage emits no usage event")
    func noUsageChunk() async throws {
        let events = try await collectedEvents(delta("ok") + finish("stop") + done)

        #expect(!events.contains { event in
            if case .usage = event {
                true
            } else {
                false
            }
        })
    }
}
