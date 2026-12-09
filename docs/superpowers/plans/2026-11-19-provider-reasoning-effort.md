# Provider Reasoning Effort Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (native execution, chosen at handoff: the tasks are sequential and share interfaces). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** let a provider profile carry an optional reasoning effort, set in Settings as `model#effort`, sent as `reasoning_effort` only when configured; absent means the provider's own default.

**Architecture:** `ProviderProfile` gains an optional `reasoningEffort`; the value flows `ProviderProfile` → `AgentDefinition` → `LLMRequest` → `OpenAICompatibleProvider`, mirroring how `model` already travels. A small Core value type (`ModelSelection`) owns the `#` parse/format so Settings and a future `/effort` share one implementation. The config change is additive inside `schemaVersion` 1.

**Tech Stack:** Swift 6, Swift Testing, SwiftPM, `make` as the only interface.

**Spec:** decisions Q1–Q11 below (grilled and accepted in the planning session; no separate spec file).

## Decisions (accepted)

1. `#` is Settings input syntax only. On Save it becomes `model` (real model id) + `reasoningEffort` in `config.json`; Settings re-displays `model#effort`.
2. Wire shape is fixed: top-level `reasoning_effort` for `compatible` profiles. No configurable parameter name and no OpenCode-style body map in this change.
3. Flow: `ProviderProfile.reasoningEffort` → `AgentDefinition.reasoningEffort` → `LLMRequest.reasoningEffort` → provider.
4. No effort ⇒ the key is absent from the body (never `null`, never `""`).
5. Scope is per profile. `/effort`, per-conversation override and slash commands stay out.
6. Effort is a free string (no allowlist/catalog). `model#` (empty suffix), more than one `#`, and a whitespace-only suffix are rejected on Save; the endpoint validates variant names via Test Connection.
7. `Capability.reasoningEffort` is not touched in this change; the new field is the source of truth.
8. The parser is a Core value type, tested on the Linux CI job.
9. `config.json` gains optional `reasoningEffort`, rejects empty values, omits the key when `nil`, and keeps `schemaVersion` 1 (no migration).
10. Tests are TDD across Core, Providers and Mac; `make provider-check` gains an effort case; docs in `contracts.md` and `v0.md` plus one CHANGELOG bullet; no ADR.

## Out of scope

`/effort` or any slash command, per-request/per-conversation override, capability gating or auto-declaration, model catalog or allowlist, provider-specific shapes (`reasoning: {effort}`, `thinking`), a separate effort picker in the UI, schema bump/migration, `docs/delivery/status.md` changes.

## Global constraints

- Dependency direction stays `YoChampsMac` → `YoChampsCore` → Foundation; Core imports no AppKit/SwiftUI and names no vendor.
- No secrets in config, fixtures, logs or docs; the key stays in Keychain and config holds only `secretRef`.
- `model` is the only id sent to the endpoint; the `#effort` suffix is UI/config shorthand and never reaches the provider.
- `config.json` is additive: existing files without the new key must keep loading; the encoder must not write the key when the value is `nil`.
- TDD: failing test first, then implementation. Swift Testing (`@Test`, `#expect`); `make test` runs the suites.
- `CHANGELOG.md` is append-only and union-merged: one new line under `## [Unreleased]`, no rewrites.
- No commit/push/PR unless the owner asks explicitly. When asked: branch `feature/provider-reasoning-effort` from `main`, Conventional Commits, PR → `main`.

## Review focus

1. `model#`, `#low`, `a#b#c` typed in Settings fail with a clear message and never persist or reach the provider.
2. Without effort, the provider request body has no `reasoning_effort` key at all.
3. A hand-edited `config.json` with `"reasoningEffort": ""` is rejected by the loader with a typed error.
4. A legacy config without the key still loads, and every path that reconstructs `ProviderProfile` preserves the new field (`ProviderRegistry.init`, `ProviderConfigDecoder.resolve`, `ProviderProfileOutput`).
5. Test Connection with a suffix uses the same parser as Save, so a green connection test cannot hide a broken Save.

## File structure

**Create**
- `Sources/YoChampsCore/Provider/ModelSelection.swift` — parse/format of `model#effort`, typed errors.
- `Tests/YoChampsCoreTests/ModelSelectionTests.swift`

**Modify**
- `Sources/YoChampsCore/Provider/ProviderProfile.swift` — optional `reasoningEffort`.
- `Sources/YoChampsCore/Agent/AgentDefinition.swift` — optional `reasoningEffort`.
- `Sources/YoChampsCore/LLM/LLMContracts.swift` — optional `reasoningEffort` on `LLMRequest`.
- `Sources/YoChampsCore/Engine/CompanionEngine.swift` (line 83) — pass `agent.reasoningEffort`.
- `Sources/YoChampsProviders/ProviderConfig.swift` — wire DTO, validation, registry/decoder reconstruction, encoder output.
- `Sources/YoChampsProviders/OpenAICompatibleProvider.swift` (`ChatRequest` ~43, `httpRequest` ~184) — encode `reasoning_effort`.
- `Sources/YoChampsMac/SettingsViewModel.swift` — parse on load/save/test connection; new error case.
- `Tests/YoChampsCoreTests/CompanionEngineTests.swift`
- `Tests/YoChampsProvidersTests/ProviderConfigTests.swift`
- `Tests/YoChampsProvidersTests/ProviderConfigEncoderTests.swift`
- `Tests/YoChampsProvidersTests/OpenAICompatibleProviderTests.swift`
- `Tests/YoChampsMacTests/SettingsViewModelTests.swift`
- `scripts/provider-stub.py`, `Sources/YoChampsProviderCheck/main.swift`
- `docs/architecture/contracts.md`, `docs/product/v0.md`, `CHANGELOG.md`

## Contracts

```swift
// Sources/YoChampsCore/Provider/ModelSelection.swift
public struct ModelSelection: Equatable, Sendable {
    public let model: String
    public let effort: String?
    public init(model: String, effort: String?)
    public init(parsing raw: String) throws
    public var displayString: String   // "model" or "model#effort"
}

public enum ModelSelectionError: Error, Sendable, Equatable, CustomStringConvertible {
    case emptyModel
    case emptyEffort
    case multipleSeparators
}
```

- Patch rule: split on `#`; more than two components → `.multipleSeparators`; trim both parts; empty model → `.emptyModel`; present-but-empty effort → `.emptyEffort`.
- `ProviderProfile`: `public let reasoningEffort: String?`; init parameter `reasoningEffort: String? = nil` (append after `capabilities`).
- `AgentDefinition`: `public let reasoningEffort: String?`; init parameter default `nil` (append after `style`).
- `LLMRequest`: `public let reasoningEffort: String?`; init parameter default `nil` (after `temperature`).
- Config wire key: `reasoningEffort` (camelCase, as `baseURL`/`defaultProfileID`).
- Body wire key: `reasoning_effort` (top-level, chat completions).

---

### Task 1: `ModelSelection` in Core

**Files:**
- Create: `Sources/YoChampsCore/Provider/ModelSelection.swift`
- Test: `Tests/YoChampsCoreTests/ModelSelectionTests.swift`

**Interfaces:**
- Consumes: Foundation only.
- Produces: `ModelSelection`, `ModelSelectionError` exactly as above.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func parsesABareModel() throws {
    let selection = try ModelSelection(parsing: "deepseek-v4.1-flash")
    #expect(selection.model == "deepseek-v4.1-flash")
    #expect(selection.effort == nil)
    #expect(selection.displayString == "deepseek-v4.1-flash")
}

@Test func parsesAnEffortSuffix() throws {
    let selection = try ModelSelection(parsing: "deepseek-v4.1-flash#low")
    #expect(selection.model == "deepseek-v4.1-flash")
    #expect(selection.effort == "low")
    #expect(selection.displayString == "deepseek-v4.1-flash#low")
}

@Test func trimsModelAndEffort() throws {
    let selection = try ModelSelection(parsing: " deepseek-v4.1-flash # low ")
    #expect(selection.model == "deepseek-v4.1-flash")
    #expect(selection.effort == "low")
}

@Test func rejectsAnEmptyModel() {
    #expect(throws: ModelSelectionError.emptyModel) { try ModelSelection(parsing: "   ") }
    #expect(throws: ModelSelectionError.emptyModel) { try ModelSelection(parsing: "#low") }
}

@Test func rejectsAnEmptyEffort() {
    #expect(throws: ModelSelectionError.emptyEffort) { try ModelSelection(parsing: "model#") }
    #expect(throws: ModelSelectionError.emptyEffort) { try ModelSelection(parsing: "model#   ") }
}

@Test func rejectsMultipleSeparators() {
    #expect(throws: ModelSelectionError.multipleSeparators) { try ModelSelection(parsing: "a#b#c") }
}
```

- [ ] **Step 2: Run tests to verify they fail** — `make test`; expected: `ModelSelection` not found / suite fails.
- [ ] **Step 3: Implement** `ModelSelection` and `ModelSelectionError` in the new file; give each error case an actionable description (example message: `Use a model id optionally followed by #effort, e.g. deepseek-v4.1-flash#low`).
- [ ] **Step 4: Run tests to verify they pass** — `make test`; expected: all suites green.

### Task 2: Core fields and engine wiring

**Files:**
- Modify: `Sources/YoChampsCore/Provider/ProviderProfile.swift`, `Sources/YoChampsCore/Agent/AgentDefinition.swift`, `Sources/YoChampsCore/LLM/LLMContracts.swift`, `Sources/YoChampsCore/Engine/CompanionEngine.swift:83`
- Test: `Tests/YoChampsCoreTests/CompanionEngineTests.swift`

**Interfaces:**
- Consumes: `ModelSelection` is unrelated here; only the optional fields.
- Produces: the three `reasoningEffort` properties; `CompanionEngine.run` builds `LLMRequest(model: agent.model, messages: messages, reasoningEffort: agent.reasoningEffort)`.

- [ ] **Step 1: Write the failing engine tests** using `RecordingProvider` from `Tests/YoChampsCoreTests/Support/EngineTestDoubles.swift`:

```swift
@Test func passesAgentReasoningEffortToTheRequest() async {
    let recorder = RecordingProvider(events: [.textDelta("ok"), .done])
    let agent = AgentDefinition(id: "a", name: "A", systemPrompt: "s", model: "m", reasoningEffort: "low")
    let engine = CompanionEngine(provider: recorder, agent: agent)
    for await _ in await engine.ask("hi") {}
    #expect(recorder.requests[0].reasoningEffort == "low")
}

@Test func omitsReasoningEffortWhenTheAgentHasNone() async {
    // same setup without reasoningEffort
    #expect(recorder.requests[0].reasoningEffort == nil)
}
```

- [ ] **Step 2: Run and verify failure** — `make test`.
- [ ] **Step 3: Implement** the three optional properties (defaults preserve existing call sites) and pass the value in the engine.
- [ ] **Step 4: Run and verify pass** — `make test`.

### Task 3: Config decode/encode/validation

**Files:**
- Modify: `Sources/YoChampsProviders/ProviderConfig.swift`
- Tests: `Tests/YoChampsProvidersTests/ProviderConfigTests.swift`, `Tests/YoChampsProvidersTests/ProviderConfigEncoderTests.swift`

**Interfaces:**
- Consumes: `ProviderProfile.reasoningEffort` from Task 2.
- Produces: wire key `reasoningEffort`; error `.emptyField(profileID:field:"reasoningEffort")` for present-but-blank values.

**Watch the reconstruction sites:** the field must be copied in `ProviderProfileValidation.validate` (blank check), `ProviderRegistry.init(profiles:defaultProfileID:)`, `ProviderConfigDecoder.resolve(...)` and `ProviderProfileOutput.init(profile:defaultID:)`.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func decodesAnOptionalReasoningEffort() throws { /* JSON with "reasoningEffort":"low" → profile.reasoningEffort == "low" */ }
@Test func defaultsAMissingReasoningEffortToNil() throws { /* legacy JSON without the key → nil */ }
@Test func rejectsAnEmptyReasoningEffort() {
    #expect(throws: ProviderConfigError.emptyField(profileID: "personal", field: "reasoningEffort")) { try decode(profileJSON(effort: "   ")) }
}
@Test func roundTripsReasoningEffort() throws { /* encode → decode → "low" */ }
@Test func encoderOmitsNilReasoningEffort() throws { /* raw JSON does not contain "reasoningEffort" */ }
```

- [ ] **Step 2: Run and verify failure** — `make test`.
- [ ] **Step 3: Implement** DTO, validation, all reconstruction copies, encoder output.
- [ ] **Step 4: Run and verify pass** — `make test`.

### Task 4: `reasoning_effort` in the provider

**Files:**
- Modify: `Sources/YoChampsProviders/OpenAICompatibleProvider.swift` (`ChatRequest`, `httpRequest`)
- Test: `Tests/YoChampsProvidersTests/OpenAICompatibleProviderTests.swift`

**Interfaces:**
- Consumes: `LLMRequest.reasoningEffort`.
- Produces: JSON body field `reasoning_effort` when non-nil; key absent otherwise (synthesized `encodeIfPresent`).

- [ ] **Step 1: Write the failing tests** (reuse the existing `JSONSerialization` pattern around lines 54–56):

```swift
#expect(object?["reasoning_effort"] as? String == "low")   // request with reasoningEffort: "low"
#expect(object?["reasoning_effort"] == nil)                // request without it
```

- [ ] **Step 2: Run and verify failure** — `make test`.
- [ ] **Step 3: Implement** `ChatRequest.reasoningEffort` with `CodingKeys` mapping to `reasoning_effort`; pass `request.reasoningEffort` in `httpRequest`.
- [ ] **Step 4: Run and verify pass** — `make test`.

### Task 5: Settings integration

**Files:**
- Modify: `Sources/YoChampsMac/SettingsViewModel.swift`
- Test: `Tests/YoChampsMacTests/SettingsViewModelTests.swift`

**Interfaces:**
- Consumes: `ModelSelection`, `ProviderProfile.reasoningEffort`, `LLMRequest.reasoningEffort`.
- Produces: `SettingsError.invalidModelSelection(ModelSelectionError)`; `validatedSelection() throws -> ModelSelection`; `load` shows `ModelSelection(model: profile.model, effort: profile.reasoningEffort).displayString`; Save and Test Connection share `validatedSelection()`. `Capability` handling is unchanged.

- [ ] **Step 1: Write the failing tests**
  - Extend the test doubles: an in-memory `SecretStore` that accepts writes and a `RecordingTransport` returning `data: {"choices":[{"delta":{"content":"OK"}}]}\n\ndata: [DONE]\n\n` while recording `LLMHTTPRequest` bodies.
  - `loads a saved effort into the model field`: config with `model: "m"`, `reasoningEffort: "low"` → `model.model == "m#low"`.
  - `saves model and effort separately`: `model.model = "m#low"`, key set → saved registry has `model == "m"`, `reasoningEffort == "low"`.
  - `rejects an empty effort before saving`: `model.model = "m#"` → error message; config unchanged; secret store not called.
  - `test connection sends the selected effort`: `model.model = "m#low"` → recorded body has `reasoning_effort == "low"`.
- [ ] **Step 2: Run and verify failure** — `make test`.
- [ ] **Step 3: Implement** the error case, `validatedSelection()`, and its use in `load`, `performSave` and `performTest`; map `ModelSelectionError` into `SettingsError.invalidModelSelection` so `display(_:)` shows the actionable text.
- [ ] **Step 4: Run and verify pass** — `make test`.

### Task 6: `make provider-check`

**Files:**
- Modify: `scripts/provider-stub.py`, `Sources/YoChampsProviderCheck/main.swift`

**Interfaces:**
- Stub records the last **streaming** chat payload (ignore the readiness probe with `"stream": false`) and serves `GET /last-effort` returning the raw `reasoning_effort` value or an empty string.
- Provider check: first request without effort → `/last-effort` is `""`; then a request with `reasoningEffort: "low"` → `/last-effort` is `low`. Run these checks before the redirect checks.

- [ ] **Step 1: Implement the stub endpoint and the checker requests/assertions.**
- [ ] **Step 2: Run and verify failure/pass** — `make provider-check`; expected final line `provider-check: OK`, with no credential involved.
- [ ] **Step 3: Run the full gate** — `make verify`.

### Task 7: Docs, changelog and final gate

**Files:**
- Modify: `docs/architecture/contracts.md`, `docs/product/v0.md`, `CHANGELOG.md`

- [ ] **Step 1: `contracts.md`** — add `reasoningEffort` to the `ProviderProfile` struct and to the `LLMRequest` contract; document: optional, sent verbatim as `reasoning_effort`, omitted when `nil`, Settings accepts `model#effort` as input syntax, config key `reasoningEffort`.
- [ ] **Step 2: `v0.md`** — add an optional `reasoningEffort` row to the profile field table, marked additive post-V0.1.
- [ ] **Step 3: `CHANGELOG.md`** — one new bullet under `## [Unreleased]`: provider profiles accept an optional reasoning effort, set as `model#effort` and sent as `reasoning_effort` only when configured. Do not rewrite or reorder existing lines.
- [ ] **Step 4: Final gate** — `make format`, `make verify`, `make provider-check`. Expected: exit 0, lint 0 violations, all suites green, `no leaks found`, `provider-check: OK`.

## Validation

| Check | Command | Expected |
|---|---|---|
| Suites, build, pack, secrets | `make verify` | exit 0; new tests green; `no leaks found` |
| SSE integration against the stub | `make provider-check` | `provider-check: OK` plus the effort check |
| CI mirror | `make ci` on the PR | `verify` + `provider-check` + `pr-checks-test` green |
| Real endpoint | Settings → `model#low` → Test Connection | streaming answer; a 400 shows a clear `invalidRequest` |

`make test-ui` is not required: no layout or flow change. Run it only for extra confidence (needs full Xcode and `make stop` first).

## Risks

- **Real endpoint shape:** top-level `reasoning_effort` is what OpenCode's OpenAI-compatible SDK emits, but a specific model/variant can still be rejected. Test Connection is the check; failures map to `invalidRequest`. A provider needing another shape is an additive profile change, out of scope.
- **`#` is reserved** in the Model field: a literal model id containing `#` would parse as effort. Current conventions do not use `#`; the error/example copy documents it.
- **No catalog validation:** an unknown variant fails server-side by design.

## Handoff

- Execution: `superpowers:executing-plans` (native) — sequential tasks sharing interfaces; fresh whole-branch review at the end.
- Start from `main` on branch `feature/provider-reasoning-effort`.
- Git: no commit/push/PR unless the owner asks; when asked, use Conventional Commits and a PR into `main`.
- Suggested skills for the next session: `handoff-session` (resume context), `executing-plans` (run this plan), `verification-before-completion` (before claiming done), `git-workflow` (only when committing/PR), `pre-pr-review` (before the PR).
