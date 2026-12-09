# Reasoning effort & model variants in OpenCode (focus: OpenCode Go / `opencode.ai/inference/go/openai/v1`)

Scope note: There are two different "OpenCode" codebases. The current product (docs at `opencode.ai`, GitHub `anomalyco/opencode`, formerly `sst/opencode`) is the TypeScript/AI-SDK agent that consumes the **OpenCode Go** inference service. The old Go CLI `opencode-ai/opencode` was archived on 2025-09-18 and is a separate, legacy implementation. The endpoint in the task (`https://opencode.ai/inference/go/openai/v1`) belongs to the **OpenCode Go subscription service** consumed by the current product. Sources below are primarily from Nov 2026. No live inference calls were made.

---

## Q1. How are variants represented — `model#variant`, `model:variant`, config field, or body field? Where is it decided?

### Takeaway
OpenCode uses **`model#variant` with a hash** (not `:`), purely as a **client-side selector**; the `#variant` is parsed by OpenCode and never sent as part of the model string. The variant resolves to request options (settings/headers/body) that OpenCode applies locally before sending the HTTP request. The server never sees `#variant`.

### Cited Findings
- "Variants are named options for one model, often used for reasoning effort or token budgets. Add `#variant` when selecting one for a run, session, agent, or command: `opencode run --model openai/gpt-6.1-sol#high ...`" — [Models | OpenCode](https://opencode.ai/docs/models/)
- "Variant names come from the selected model's current catalog metadata. Names such as `low`, `high`, and `max` are not available for every model, and an unknown variant produces a model-resolution error." — [Models | OpenCode](https://opencode.ai/docs/models/)
- "Each variant can contain `settings`, `headers`, and `body`. Its values are applied after provider and model values." / "OpenCode applies provider values first, model values second, and the selected variant last." — [Models | OpenCode](https://opencode.ai/docs/models/)
- Selector grammar: model selectors use `provider/model` with an optional `#variant`; "Provider: ends at the first `/`; cannot contain `/` or `#`. Model: may contain additional `/` characters; cannot contain `#`. Variant: follows `#` when present." Examples: `openai/gpt-6.1-sol#high`, `openrouter/anthropic/claude-sonnet-5.5#high`. — [Models | OpenCode §References](https://opencode.ai/docs/models/)
- Config schema confirms the hash form and a separate object form: model string pattern `^[^/#]+\/[^#]+(?:#[^#]+)?$`, or object `{ "providerID": "...", "model": "...", "variant": "..." }`; agents also have a `variant` property ("Default model variant for this agent (applies only when using the agent's configured model)"). — [opencode.ai/config.json](https://opencode.ai/config.json)
- Concrete Go example: `opencode run --auto -m 'opencode-go/deepseek-v4.1-flash#max' "..."` produced `"reasoning_effort": "max"` in the captured POST body; the same model without `#max` produced no effort field. — [anomalyco/opencode#51326](https://github.com/anomalyco/opencode/issues/51326)
- Registry rejects unknown variants: "the registry accepts `#max` and rejects `#xhigh` with `Variant unavailable`, so variants are declared for this model." — [anomalyco/opencode#51326](https://github.com/anomalyco/opencode/issues/51326)
- TUI surfaces variants via `/variants` (also `/thinking`, `/effort`; Ctrl+T cycles). — [ed-donner/accountable course notes](https://github.com/ed-donner/accountable/blob/main/course/coding_agents/opencode.md)
- Session records store the selection separately as `model.variant` (e.g. every assistant message has `model.variant: "high"`), while the wire body carries the resolved body field. — [anomalyco/opencode#48183](https://github.com/anomalyco/opencode/issues/48183)

### Inferences
- The `#` is a **resolution-time** concern of OpenCode's model registry; the OpenAI-compatible HTTP body contains only the resolved fields (e.g. `reasoning_effort`), never `model#variant`.
- Caveat from docs: "Although the root selection shape accepts a variant, the V2 catalog default does not retain it. Select variants for a session, run, agent, or command instead." — [Models | OpenCode §Caveats](https://opencode.ai/docs/models/)
- Known bug class: config-provided variants were sometimes ignored (agent.variant not reaching requests, fixed in v2.0.16+ by PR #58355; embedded `#variant` in config-only model strings was CLI-only). — [anomalyco/opencode#51326](https://github.com/anomalyco/opencode/issues/51326)

### Gaps
- I did not locate a readable, non-minified source file in `anomalyco/opencode` that literally shows the `model#variant` split function (issue #48183 refers to minified helpers such as `DQ` for catalog-driven variant generation). Behaviour is confirmed by docs + captured wire bodies instead.
- Whether the Go endpoint itself would accept a `#variant` suffix inside the JSON `"model"` value is untested and undocumented; do not rely on it.

---

## Q2. Which symbols/config keys are involved, and what do they map onto in the HTTP body?

### Takeaway
`reasoningEffort` (camelCase, config) → `reasoning_effort` (snake_case, top-level JSON body field). `variant` is the selector key; `reasoning`/`reasoning_content` are mostly **response-side** field names, not the request selector.

### Cited Findings
- Config example from the official docs — variant with `settings.reasoningEffort`, plus model-level `settings.reasoningEffort`:
  ```jsonc
  "models": {
    "gpt-6.1-sol": {
      "settings": { "reasoningEffort": "medium" },
      "variants": [
        { "id": "fast", "settings": { "reasoningEffort": "low" } },
        { "id": "deep", "settings": { "reasoningEffort": "high", "reasoningSummary": "auto" } }
      ]
    }
  }
  ```
  — [Models | OpenCode §Variants](https://opencode.ai/docs/models/)
- Catalog-driven variant generation from reasoning capabilities (models.dev v2 shape): `capabilities.reasoning` with `supported`, `toggle`, `effort`, `budget`; "`effort`: Effort levels to offer. `default` keeps the provider default and adds no variant." `true` without controls adds no variants; `toggle` adds a `none` variant. — [Models | OpenCode §Variants](https://opencode.ai/docs/models/)
- `settings` = "Provider-package options such as `baseURL` or `reasoningEffort`"; `headers` = extra HTTP headers; `body` = "Provider-specific request body fields". — [Models | OpenCode §Options](https://opencode.ai/docs/models/)
- Wire confirmation for OpenCode Go: captured `POST /chat/completions` body with `-m 'opencode-go/deepseek-v4.1-flash#max'` contained a top-level `"reasoning_effort": "max"`; it was "the only top-level field present in the explicit case and absent in the agent-config case". — [anomalyco/opencode#51326](https://github.com/anomalyco/opencode/issues/51326)
- Independent confirmation of shape: a direct curl to the Go endpoint with `-d '{"model":"deepseek-v4.1-flash",...,"reasoning_effort":"max"}'` reached quota enforcement (HTTP 402 `insufficient_user_quota`) rather than a schema error. — [anomalyco/opencode#49936](https://github.com/anomalyco/opencode/issues/49936)
- Hermes Agent's Go profile emits exactly `{"reasoning_effort": "high"}` as the request extra for `deepseek-flash` and `glm-5.3*`. — [NousResearch/hermes-agent#107495](https://github.com/NousResearch/hermes-agent/issues/107495)
- For custom OpenAI-compatible providers before OpenCode v2.0.0, `settings.reasoningEffort` was silently ignored; the required shape was `settings: { providerOptions: { reasoningEffort: "high" } }`; a maintainer stated "Version 2.0.0 fixed the settings shape ... variants can set `settings.reasoningEffort` directly". — [anomalyco/opencode#48183](https://github.com/anomalyco/opencode/issues/48183)
- `compatibility.reasoningField` (values `reasoning`, `reasoning_content`, `reasoning_text`, or a custom string) controls where OpenCode **reads** streamed reasoning from assistant messages and restores it when replaying history — response/history side, not the effort selector. models.dev declares `compatibility = { reasoning_field = "reasoning_content" }` for `opencode-go/deepseek-v4.1-flash`. — [Models | OpenCode §Reasoning](https://opencode.ai/docs/models/); [models.dev deepseek-v4.1-flash.toml](https://raw.githubusercontent.com/anomalyco/models.dev/dev/providers/opencode-go/models/deepseek-v4.1-flash.toml)
- `supportsEffortUpdates` controls whether effort changes are sent as per-message updates (cache-friendly) vs. whole-request; it applies to Anthropic Messages and OpenAI Responses, not OpenAI Chat. — [Models | OpenCode §Compatibility](https://opencode.ai/docs/models/)
- Legacy Go CLI (`opencode-ai/opencode`, archived) used `Agent.ReasoningEffort string \`json:"reasoningEffort"\` // For openai models low,medium,heigh` and validated only `low|medium|high` (defaulting to `medium`) for OpenAI/Local providers. This is a **different, deprecated product**. — [opencode-ai/opencode internal/config/config.go](https://raw.githubusercontent.com/opencode-ai/opencode/main/internal/config/config.go)

### Inferences
- For a direct call to `https://opencode.ai/inference/go/openai/v1/chat/completions`, the OpenCode-equivalent request shape is a plain top-level `"reasoning_effort": "<string>"` field. The `#variant` syntax exists only in OpenCode's own config/CLI.
- Pre-v2.0.0 custom providers needed the extra `providerOptions` wrapper; an app replicating OpenCode behaviour on the current version should not use that wrapper.

### Gaps
- I could not quote the exact TypeScript source line in `@opencode/ai/providers/openai-compatible` that performs the `reasoningEffort` → `reasoning_effort` rename; the raw source is bundled/minified in the published CLI. The mapping is nonetheless confirmed by three independent captured-body/bug-report sources above.

---

## Q3. Model-specific restrictions — which models and which values?

### Takeaway
Effort values are **model-specific and declared in catalog metadata**; an unknown value or an unsupported variant fails. `deepseek-v4.1-flash` declares `low|high|max` (plus `none` to disable); other families differ sharply (e.g. Qwen 3.8 rejects `high`).

### Cited Findings
- models.dev v2 for the Go provider, `deepseek-v4.1-flash`: `reasoning = { supported = true, effort = ["low", "high", "max"] }`, `base_url = "https://opencode.ai/inference/go/openai/v1"`, `compatibility = { reasoning_field = "reasoning_content" }`. Comment in the file: "Effort: reasoning_effort = low|high|max (not verified on Go: no Go subscription key was available)". — [models.dev deepseek-v4.1-flash.toml](https://raw.githubusercontent.com/anomalyco/models.dev/dev/providers/opencode-go/models/deepseek-v4.1-flash.toml)
- DeepSeek's own API documents `reasoning_effort` possible values `none`, `low`, `high`, `max`; default `high`; aliases `minimal`→`low`, `medium`/`xhigh`→`high` accepted for compatibility; it also has a `thinking: {"type": "enabled"|"disabled"}` toggle. — [DeepSeek Chat Completions API](https://api-docs.deepseek.com/api/create-chat-completion)
- Third-party gateway docs for DeepSeek V4.1 Flash: reasoning is **off by default**; "any `reasoning_effort` except `none` turns it on"; effective levels `low`, `high`, `max`; `minimal`/`low`→Low, `medium`/`high`/`xhigh`→High, `max`→Max; **a number such as `60` returns a 400**. — [TensorX reasoning docs](https://docs.tensorx.ai/api-reference/reasoning)
- Hermes live-wire check against the Go endpoint's older alias: "`deepseek-flash` accepts low/medium/high/max (200 each), rejects an integer effort (`80` -> 400 upstream), and accepts the `thinking` toggle". GLM-5.3 / GLM-5.3-Flash also accept all four graded levels. — [NousResearch/hermes-agent#107495](https://github.com/NousResearch/hermes-agent/issues/107495)
- Other Go models have different enums: Hy3 `["none","low","high"]`, Hy4 preview `["none","high"]`. — [models.dev hy3.toml](https://raw.githubusercontent.com/anomalyco/models.dev/dev/providers/opencode-go/models/hy3.toml); [hy4-preview.toml](https://raw.githubusercontent.com/anomalyco/models.dev/dev/providers/opencode-go/models/hy4-preview.toml)
- On some gateways, Qwen 3.8 accepts `xhigh` (default), `medium`, `low` but **`reasoning_effort: "high"` returns 400**; MiniMax M3.1 Flash accepts `low|medium|high|xhigh|max`; GLM 5.2 accepts `high|max` (low/medium map to high). — [TensorX reasoning docs](https://docs.tensorx.ai/api-reference/reasoning)
- Unknown variants are rejected client-side: "unknown variant produces a model-resolution error"; Go registry example: `#xhigh` → `Variant unavailable` for deepseek-v4.1-flash. — [Models | OpenCode](https://opencode.ai/docs/models/); [anomalyco/opencode#51326](https://github.com/anomalyco/opencode/issues/51326)
- Access prerequisite: DeepSeek V4.1 Flash is a restricted Go model requiring **Global** under Regions in workspace privacy settings; free-tier chat models are unavailable to non-OpenCode clients and other clients need a Go subscription. — [Go | OpenCode Console](https://opencode.ai/docs/console/go/); [Inference API](https://opencode.ai/docs/console/api/inference/)
- Go endpoint requires a custom `User-Agent` and a stable `x-opencode-session` header per conversation. — [Go | OpenCode Console §Where can I use it?](https://opencode.ai/docs/console/go/)

### Inferences
- `medium` is *not* in deepseek-v4.1-flash's declared Go variant list (`low|high|max`), even though DeepSeek's own API accepts it as an alias for `high`. Sending `medium` as a literal OpenAI-style value is therefore the most likely single-value mismatch, but it does not explain `low`/`high` also failing (see Q4).
- The declared values are catalog metadata, so a direct API client should use the subset the endpoint actually accepts; use strings, never integers.

### Gaps
- models.dev explicitly flags the Go effort values as "not verified on Go: no Go subscription key was available". Hermes' wire check is from Sept 2026 against the `zen/go` alias; current behaviour on `inference/go` was not re-verified here (no credentials, no live calls).
- Exact current accepted enum on `https://opencode.ai/inference/go/openai/v1` for `deepseek-v4.1-flash` is therefore **uncertain**; `low`, `high`, `max`, `none` are best-supported by evidence.

---

## Q4. Why does a top-level `reasoning_effort: low|medium|high` get HTTP 400 while the same request without it succeeds — and what is the correct shape?

### Takeaway
Top-level `reasoning_effort` **is** the correct field/placement — it is exactly what OpenCode sends for a selected variant. The 400 is almost certainly **not a field-name problem** but a conditional rejection: setting effort turns DeepSeek thinking ON, which changes upstream validation (reasoning echo-back / per-model value rules / relay bugs). Removing the field leaves thinking OFF (the model's default), so the same request succeeds. The "correct shape" is OpenCode's `model#variant` client-side selector → top-level string `reasoning_effort`, plus a history compatible with thinking mode.

### Cited Findings
- OpenCode's own captured body for a Go variant is a **top-level** `"reasoning_effort": "max"`; a direct curl to the Go endpoint with that top-level field reached quota checks (402), not a schema 400. — [anomalyco/opencode#51326](https://github.com/anomalyco/opencode/issues/51326); [anomalyco/opencode#49936](https://github.com/anomalyco/opencode/issues/49936)
- DeepSeek V4.1 Flash reasons **off by default**; any `reasoning_effort` other than `none` enables thinking. — [TensorX reasoning docs](https://docs.tensorx.ai/api-reference/reasoning)
- Primary error example on the Go/Zen relay with `thinkingPayload={"reasoning_effort":"low"}` for `deepseek-v4.1-flash`: HTTP 400 with body `{"error":{"type":"invalid_request_error","code":"invalid_request_error","message":"Upstream request failed: [invalid_request_error] The \`reasoning_content\` in the thinking mode must be passed back to the API."}}`. The maintainer explained that when a long conversation is summarized/trimmed, prior turns' `reasoning_content` disappears and "DeepSeek's thinking mode then rejects every follow-up request until a brand new conversation"; fix was to strip stale reasoning echo and turn `reasoning_effort` off on retry. — [ltmoerdani/opencode-copilot-chat#239](https://github.com/ltmoerdani/opencode-copilot-chat/issues/239)
- Deterministic bisect on the Go relay for DeepSeek: request with **both** `reasoning_content` echo-back on historical assistant messages **and** any `reasoning_effort` (low/medium/high) → HTTP 400 with opaque body `{"object":"error","model":"..."}`; removing **either** side → HTTP 200. Reproduced later on the renamed `deepseek-v4.1-flash` id. — [anomalyco/opencode#48180](https://github.com/anomalyco/opencode/issues/48180)
- Same family of failures: "Go/Zen gateway: intermittent 400 'reasoning_content must be passed back' for clients that don't replay DeepSeek reasoning (store-miss on call_id)", model `deepseek-v4.1-flash`, `reasoning_effort: "max"`. — [anomalyco/opencode#58064](https://github.com/anomalyco/opencode/issues/58064)
- Value/type constraints cause 400 too: integers are rejected upstream (`80`→400, `60`→400); Qwen 3.8 rejects `high` with 400; models.dev's Go enum for deepseek-v4.1-flash is `low|high|max` (no `medium` declared). — [NousResearch/hermes-agent#107495](https://github.com/NousResearch/hermes-agent/issues/107495); [TensorX reasoning docs](https://docs.tensorx.ai/api-reference/reasoning); [models.dev deepseek-v4.1-flash.toml](https://raw.githubusercontent.com/anomalyco/models.dev/dev/providers/opencode-go/models/deepseek-v4.1-flash.toml)
- Correct request shape is documented: POST to the OpenAI Chat Completions path with a JSON body; Go's OpenAI-compatible base URL is `https://opencode.ai/inference/go/openai/v1` (append `/chat/completions`); in OpenCode itself select the model as `opencode-go/<model-id>`, e.g. `opencode-go/kimi-k3`. — [Inference API](https://opencode.ai/docs/console/api/inference/); [Go | OpenCode Console §Endpoints](https://opencode.ai/docs/console/go/); [ECA provider docs (OpenCode Go section)](https://eca.dev/config/models/)

### Inferences
- Most probable explanation chain for the observed behaviour: (1) adding `reasoning_effort` flips DeepSeek V4.1 Flash from non-thinking to thinking; (2) in thinking mode, DeepSeek/the relay validates that prior assistant turns carry `reasoning_content` (and the Go relay has a known 400 when echo-back + effort are combined); (3) if the test request has multi-turn tool/history state — or a value/type the relay dislikes — the result is 400; without the field, thinking stays off and validation is skipped → 200. This is consistent with every cited report; the exact error body was not provided in the task, so this remains a strong inference, not a confirmed diagnosis.
- Reproducing OpenCode faithfully: use `opencode run --model opencode-go/deepseek-v4.1-flash#max` (or `#low`/`#high`, per catalog), or config `"model": { "providerID": "opencode-go", "model": "deepseek-v4.1-flash", "variant": "max" }` / `agent.<id>.variant`. Do **not** put `#`/`:` inside the JSON `"model"` value of a direct HTTP call.
- For a direct HTTP call, send: `POST https://opencode.ai/inference/go/openai/v1/chat/completions`, header `Authorization: Bearer <Go API key>`, custom `User-Agent`, `x-opencode-session`, `Content-Type: application/json`; body `{"model":"deepseek-v4.1-flash","messages":[...],"reasoning_effort":"max"}` (string value; choose from `none|low|high|max`). For single-turn/simple prompts this should stay 200 per the Hermes wire check; if the session has history, strip stale `reasoning_content` echo or drop the effort field.
- If the caller is actually using an OpenAI **Responses**-style body, the analogous field is `reasoning: { "effort": "..." }` (the Go service also exposes `/inference/go/openai/v1/responses`); a Chat-Completions-shaped body belongs on `/chat/completions`. — [Inference API](https://opencode.ai/docs/console/api/inference/); [Go | OpenCode Console §Endpoints](https://opencode.ai/docs/console/go/); [ECA docs (OpenAI-responses example uses `extraPayload: { "reasoning": {"effort":"high"} }`)](https://eca.dev/config/models/)

### Gaps
- The **exact 400 response body from the user's request was not supplied**, so the specific trigger (echo-back vs. value vs. type vs. intermittent replica) cannot be pinned down from the task description alone. Recommendation for the report: capture the full error body; if it says "reasoning_content ... must be passed back", it is the thinking-mode history issue; if it is an opaque `{"object":"error","model":...}`, see #48180; if it names an invalid enum, use `low|high|max` as strings.
- DeepSeek's published Chat Completions schema appears to show `reasoning_effort` under the `thinking` object, while OpenCode and third-party gateways send it at the top level successfully. This documentation ambiguity is unresolved; top-level is the empirically supported shape for this endpoint. — [DeepSeek API docs](https://api-docs.deepseek.com/api/create-chat-completion); [TensorX reasoning docs](https://docs.tensorx.ai/api-reference/reasoning)
- Whether `medium` currently returns 200 or 400 on `inference/go` is conflicting across sources (models.dev catalog omits it; Hermes observed 200; DeepSeek maps it to `high`); mark as uncertain.
