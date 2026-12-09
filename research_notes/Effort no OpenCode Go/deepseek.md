# DeepSeek's public API contract for reasoning effort / thinking mode

Research date: 2026-11-19. No credentials used, no live endpoints called. All findings are from public
documentation fetched during this session. Primary sources are `api-docs.deepseek.com` pages;
secondary sources are explicitly labelled.

## Key Question 1: What parameter names, locations and values does DeepSeek officially document (`reasoning_effort`, `thinking`, `reasoning`, `enable_thinking`, etc.)?

### Takeaway
DeepSeek documents **two distinct fields in the Chat Completions API (OpenAI-compatible format)**: a
**top-level `reasoning_effort` string** for effort/depth and a **top-level `thinking` object** (`type:
"enabled" | "disabled"`) for the on/off toggle. The Responses API uses a top-level **`reasoning`
object with an `effort` string** instead. `low` is an explicitly documented, accepted value for
`reasoning_effort`, so a top-level `reasoning_effort: "low"` is **valid against DeepSeek's own public
OpenAI-compatible contract** — an HTTP 400 for it cannot be explained by DeepSeek's documented schema.

### Cited Findings
- Chat Completions API reference (`POST /chat/completions`, body fields): "`reasoning_effort` string.
  Possible values: `none`, `low`, `high`, `max`. Controls the thinking mode toggle and the thinking
  effort. `none` disables thinking mode; `low` / `high` / `max` enable thinking mode. The default
  effort is `high`. For compatibility with existing software, `minimal` is accepted and mapped to
  `low`, and `medium` / `xhigh` are accepted and mapped to `high`." — [DeepSeek Chat Completions API](https://api-docs.deepseek.com/api/create-chat-completion)
- Same reference: "`thinking` object, nullable. Controls the switch between thinking and non-thinking
  mode. When `thinking` is omitted or `null`, the mode follows `reasoning_effort`; if `reasoning_effort`
  is also omitted, thinking is enabled. When this object is provided, `type` is required and takes
  precedence over `reasoning_effort` for selecting the mode." with `type` possible values
  `enabled`, `disabled`. — [DeepSeek Chat Completions API](https://api-docs.deepseek.com/api/create-chat-completion)
- Both `thinking` and `reasoning_effort` are listed as **top-level members of the JSON request body**
  in the official first-call example: `"model": "deepseek-flash", ... "thinking": {"type": "enabled"},
  "reasoning_effort": "high", "stream": false`. — [Your First API Call](https://api-docs.deepseek.com/)
- Thinking Mode guide: "Thinking Mode Toggle(1) `{"thinking": {"type": "enabled/disabled"}}` ...
  Thinking Effort Control(2) `{"reasoning_effort": "low/high/max"}`"; "(1) Thinking mode is enabled by
  default, with the default effort being `high`". — [Thinking Mode](https://api-docs.deepseek.com/guides/thinking_mode)
- Thinking Mode guide's full requested→actual effort mapping table: `minimal`→`low`, `low`→`low`,
  `medium`→`high`, `high`→`high`, `xhigh`→`high`, `max`→`max`, `ultra`→`max`. — [Thinking Mode](https://api-docs.deepseek.com/guides/thinking_mode)
- SDK caveat from the same guide: "When using Chat Completion with the OpenAI SDK to set the `thinking`
  parameter, you need to pass the `thinking` parameter within `extra_body`" — sample:
  `client.chat.completions.create(model="deepseek-flash", reasoning_effort="high",
  extra_body={"thinking": {"type": "enabled"}})`. (`reasoning_effort` itself is sent as a normal
  top-level SDK argument.) — [Thinking Mode](https://api-docs.deepseek.com/guides/thinking_mode)
- Responses API reference (`POST /responses`): request body has a top-level `reasoning` object whose
  `effort` string has "Possible values: `none`, `low`, `high`, `max`. Controls the thinking mode toggle
  and the thinking effort. `none` disables thinking mode; `low` / `high` / `max` enable thinking mode.
  If not set, the model's default thinking behavior is used (enabled by default). For compatibility
  with existing software, `minimal` is accepted and mapped to `low`, and `medium` / `xhigh` are
  accepted and mapped to `high`." — [Responses API](https://api-docs.deepseek.com/api/create-response)
- `GET /models` machine-readable capability metadata: an `effort` object with
  `supported_levels` — "The effort levels the model supports when thinking mode is enabled, in the
  recommended display order. These are the values accepted by the `reasoning_effort` parameter; `none`,
  which turns thinking mode off, is not included" — and optional `default_level`. — [Lists Models](https://api-docs.deepseek.com/api/list-models)
- `enable_thinking` is **not** a parameter in any DeepSeek public API page fetched here. It appears in
  self-hosted inference tooling: vLLM documents it as a `chat_template_kwargs` key ("Some models (such
  as Gemma 4, DeepSeek-V4-Pro and IBM Granite 3.2) require `enable_thinking: true` in their chat
  template kwargs to activate thinking mode") and notes vLLM auto-injects it when `reasoning_effort` is
  set. — [vLLM Reasoning Outputs](https://docs.vllm.ai/en/latest/features/reasoning_outputs) (secondary)
- Secondary synthesis agrees with the primary docs on the three wire formats: OpenAI-compatible =
  `thinking.type` + `reasoning_effort`; Anthropic-compatible = `reasoning.effort` (with `none`
  disabling); Responses = an `output_config.effort` variant is described. It also warns that `medium`
  "silently collapses to `high`" on DeepSeek. — [Prompt Architects](https://prompt-architects.com/blog/589-prompting-deepseeks-reasoning-models) (secondary)

### Inferences
- The minimal payload that is unambiguously valid on DeepSeek's own endpoint is
  `{"model": "deepseek-flash", "messages": [...], "reasoning_effort": "low"}`; optionally add
  `thinking: {"type": "enabled"}` (raw JSON) or `extra_body={"thinking": {"type": "enabled"}}` (OpenAI SDK).
- `low` is not merely "tolerated": it is the canonical low level (both "possible values" and the
  mapping table include it). A 400 on `reasoning_effort: "low"` therefore points to the gateway,
  not to DeepSeek's documented contract. Plausible gateway-side causes: (a) the gateway implements the
  **Anthropic** or **Responses** wire format, where the top-level field is `reasoning.effort`, not
  `reasoning_effort`; (b) a strict schema validator rejects fields it does not model; (c) the gateway
  gates effort values per model using its own capability table rather than DeepSeek's.
- `minimal`, `medium`, `xhigh`, `ultra` are accepted aliases that are remapped (low/high/high/max), so
  they should not be assumed to produce distinct behaviour; only `low`, `high`, `max` are distinct.
- Do not send `enable_thinking` to the DeepSeek public API — it is a self-hosted/vLLM chat-template
  concept, not a documented DeepSeek API field.

### Gaps
- The Thinking Mode guide's control-parameter table renders with three column headers (OpenAI /
  Anthropic / Responses) but its rows are mangled in the fetched Markdown; secondary sources describe
  an `output_config.effort` shape for the Responses API that does **not** appear in the current
  Responses API reference, which documents `reasoning.effort`. Treat `output_config.effort` as
  unverified and prefer the Responses API reference; verify against
  https://api-docs.deepseek.com/guides/responses_api if that shape matters.
- No official statement was found explaining why a gateway would reject top-level
  `reasoning_effort: "low"`; this report establishes the contract, not the gateway's implementation.

## Key Question 2: Which DeepSeek models support effort/thinking controls, which values are accepted, and does any model explicitly reject them?

### Takeaway
Both current public models — `deepseek-flash` (DeepSeek-V4.1-Flash-1017) and `deepseek-v4-pro`
(DeepSeek-V4-Pro-0813) — support thinking/non-thinking toggling and the three effort levels
`low` / `high` / `max`; `none` disables thinking. No DeepSeek model in the current docs is documented
as rejecting `reasoning_effort`. Per-model `supported_levels` in `GET /models` is the authoritative
capability source.

### Cited Findings
- Models & Pricing table: models are `deepseek-flash` (version `DeepSeek-V4.1-Flash-1017`) and
  `deepseek-v4-pro` (version `DeepSeek-V4-Pro-0813`); "THINKING MODE: Supports both non-thinking and
  thinking (default) modes"; both support Chat Completions, Responses API and Anthropic API; context
  1M, max output 384K. — [Models & Pricing](https://api-docs.deepseek.com/quick_start/pricing)
- Both API references restrict `model` to exactly `deepseek-flash`, `deepseek-v4-pro`. —
  [Chat Completions API](https://api-docs.deepseek.com/api/create-chat-completion);
  [Responses API](https://api-docs.deepseek.com/api/create-response)
- Change log 2026-08-13: "More flexible thinking effort control — The thinking modes of V4-Pro and
  V4-Flash now support three thinking effort levels: low / high / max. ... use low for simple tasks,
  high for daily Agent tasks, and max for more complex scenarios." — [Change Log](https://api-docs.deepseek.com/updates)
- Change log 2026-04-24: V4-Pro and V4-Flash available; legacy names `deepseek-chat` and
  `deepseek-reasoner` "will be discontinued in three months (2026-07-24)" (they had pointed to
  non-thinking / thinking modes of `deepseek-v4-flash`). — [Change Log](https://api-docs.deepseek.com/updates)
- Change log / news 2026-09-10: V4 Flash and V4 Flash Vision Exp are retired; `deepseek-v4-flash` and
  `deepseek-v4-flash-vision-exp` "temporarily route to V4.1 Flash". 2026-10-17: V4.1 Flash upgraded to
  `DeepSeek-V4.1-Flash-1017`, "simply use `deepseek-flash` to access the latest model." —
  [Change Log](https://api-docs.deepseek.com/updates); [News 2026-09-10](https://api-docs.deepseek.com/news/news260910)
- Thinking mode constraints documented as **non-errors** (ignored): `temperature`,
  `presence_penalty`, `frequency_penalty` — "setting these parameters will not trigger an error but
  will also have no effect." — [Thinking Mode](https://api-docs.deepseek.com/guides/thinking_mode)
- Things that **do** return 400, but are unrelated to effort: `stream_options` without `stream: true`;
  `tool_choice: required` or named tool choices in thinking mode; images in `assistant` messages on
  the Responses API; custom tool names other than `apply_patch`. —
  [Chat Completions API](https://api-docs.deepseek.com/api/create-chat-completion);
  [Responses API](https://api-docs.deepseek.com/api/create-response)
- `max_tokens` defaults depend on effort: "8K in non-thinking mode, 64K in thinking mode (128K with
  `reasoning_effort` set to `max`)." — [Chat Completions API](https://api-docs.deepseek.com/api/create-chat-completion)
- Secondary, gateway-specific exception: Together AI's DeepSeek V4 Pro quickstart says it accepts
  "two effort levels through the `reasoning_effort` parameter" (`high`, `max`) and normalizes
  `"low"` and `"medium"` to `"high"`, `"xhigh"` to `"max"`. This is **Together's** behaviour, not
  DeepSeek's public API. — [Together AI](https://docs.together.ai/docs/deepseek-v4-quickstart) (secondary)
- Secondary client-side evidence (not DeepSeek rejecting anything): Kilo Code issue #9512 says Kilo
  v7.2.23 "explicitly excludes all DeepSeek models from the reasoning effort variant and option
  system" despite DeepSeek documenting the field; Letta issue #3411 reports a client bug that sends
  `thinking: {type: "disabled"}` when no effort is set. —
  [Kilo #9512](https://github.com/Kilo-Org/kilocode/issues/9512);
  [Letta #3411](https://github.com/letta-ai/letta/issues/3411) (secondary)

### Inferences
- For the current public API, all three levels `low`/`high`/`max` plus `none` (off) and the aliases
  (`minimal`→low, `medium`/`xhigh`→high, `ultra`→max) are accepted on both models. There is no
  documented "effort is only high/max" restriction on DeepSeek's own endpoint; older third-party
  quotes to that effect (e.g. the Kilo issue quoting `{"reasoning_effort": "high/max"}`) appear to be
  stale or gateway-specific.
- Since `GET /models` exposes `effort.supported_levels` per model, integrators should discover levels
  dynamically rather than hard-code a vendor-wide list.
- Client frameworks are a real source of 400s/misconfiguration here: they either omit DeepSeek from
  effort support entirely, or inject a `thinking` toggle based on their own defaults. This is a more
  likely explanation of a gateway 400 than DeepSeek rejecting `low`.

### Gaps
- The live output of `GET https://api.deepseek.com/models` was not retrieved (no credentials / no live
  calls allowed), so the exact `supported_levels`/`default_level` values returned for each model are
  unconfirmed; only the schema is documented.
- No model in the public docs was found that explicitly rejects effort parameters; absence of a
  statement is not proof no such edge case exists.

## Key Question 3: Does the public DeepSeek API expose `deepseek-v4.1-flash`, and what does that imply for relying on DeepSeek's public docs?

### Takeaway
**No.** DeepSeek's public API exposes `deepseek-flash` (and `deepseek-v4-pro`); `deepseek-v4.1-flash`
is an **OpenCode-hosted / third-party gateway model id** for the open-weight DeepSeek-V4.1-Flash
model. DeepSeek's public docs are authoritative for the *wire contract*, but they do not define that
id or the gateway's validation behaviour — so the 400 must be diagnosed at the OpenCode/gateway layer.

### Cited Findings
- Every current official source restricts valid `model` values to `deepseek-flash` and
  `deepseek-v4-pro`: the Chat Completions and Responses API references, the "Your First API Call"
  parameter table, and the Models & Pricing table. — [Chat Completions API](https://api-docs.deepseek.com/api/create-chat-completion);
  [Responses API](https://api-docs.deepseek.com/api/create-response);
  [Your First API Call](https://api-docs.deepseek.com/);
  [Models & Pricing](https://api-docs.deepseek.com/quick_start/pricing)
- "Use `deepseek-flash` as the model name. It is now served by DeepSeek-V4.1-Flash-1017, and the
  calling method remains unchanged. The legacy names `deepseek-v4-flash` and
  `deepseek-v4-flash-vision-exp` are still accepted, but the corresponding models have been retired."
  — [Your First API Call](https://api-docs.deepseek.com/)
- News 2026-09-10: "V4.1-Flash is now live on the DeepSeek API ... Set your model to `deepseek-flash`."
  Also: "Official partners WorkBuddy (including CodeBuddy) & OpenCode now fully support V4.1-Flash."
  — [News 2026-09-10](https://api-docs.deepseek.com/news/news260910)
- DeepSeek's own OpenCode integration guide instructs users to connect the `deepseek` provider with a
  DeepSeek API key and select the "DeepSeek-V4-Flash" model; it never mentions a
  `deepseek-v4.1-flash` id. — [Integrate with OpenCode](https://api-docs.deepseek.com/quick_start/agent_integrations/opencode)
- OpenCode's own console model list contains "DeepSeek V4.1 Flash | `deepseek-v4.1-flash` |
  `@ai-sdk/openai-compatible`" and "DeepSeek V4.1 Flash Free | `deepseek-v4.1-flash-free` |
  `@ai-sdk/openai-compatible`", at $0.30 in / $1.20 out per 1M for the paid entry. —
  [OpenCode Models](https://opencode.ai/docs/console/models) (secondary, primary for OpenCode's own ids)
- Secondary reports: OpenCode announced "DeepSeek V4.1 Flash is now free in OpenCode" on 2026-10-15
  with id `opencode/deepseek-v4.1-flash-free`; OpenCode Zen's paid route is `deepseek-v4.1-flash`,
  and the free variant returns 403 `FreeTierError` outside OpenCode. —
  [APIDog](https://apidog.com/blog/deepseek-v4-1-flash-free-opencode) (secondary)
- Secondary: "among DeepSeek models, the official Go docs list only `deepseek-v4.1-flash` and
  `deepseek-v4-pro`; `deepseek-v4-flash` is not there." —
  [QCode: OpenCode Go DeepSeek limits](https://qcode.cc/en/opencode-go-deepseek) (secondary)
- The open-weight model is published as `deepseek-ai/DeepSeek-V4.1-Flash` on Hugging Face and hosted
  under ids like `deepseek-ai/deepseek-v4.1-flash` (NVIDIA NIM), `deepseek-v4p1-flash` (Fireworks),
  and via AssemblyAI/Modal/ModelScope gateways. —
  [Hugging Face](https://huggingface.co/deepseek-ai/DeepSeek-V4.1-Flash);
  [NVIDIA NIM](https://build.nvidia.com/deepseek-ai/deepseek-v4.1-flash/apireference);
  [Fireworks](https://fireworks.ai/models/deepseek-ai/deepseek-v4p1-flash);
  [AssemblyAI](https://www.assemblyai.com/blog/deepseek-v4-1-flash-api) (secondary)

### Inferences
- There are two different namespaces that look alike: DeepSeek's public API id (`deepseek-flash`) and
  the OpenCode/gateway id (`deepseek-v4.1-flash`, `deepseek-v4.1-flash-free`,
  `opencode/deepseek-v4.1-flash-free`). They refer to the same underlying model but are not
  interchangeable in requests.
- Consequence for the 400: DeepSeek's public documentation says top-level `reasoning_effort: "low"` is
  valid on `deepseek-flash`, so it cannot justify a gateway rejecting that field/value. Because the
  failing request targets an OpenCode-hosted id, the request is governed by OpenCode's gateway
  contract and transformations, which are a separate source of truth. Report the 400 as a
  gateway-specific behaviour, and verify against OpenCode's docs rather than treating a DeepSeek
  docs discrepancy as the cause.
- Practical mitigations to consider (not verified against the gateway): send `reasoning_effort` as a
  top-level field with `low`/`high`/`max` only; alternatively try the Responses/Anthropic shape
  (`reasoning: {"effort": "..."}`) if the gateway proxies that protocol; or omit the field entirely
  and let the default (`high`, thinking enabled) apply.

### Gaps
- OpenCode's gateway-side schema/transform for `reasoning_effort` was not inspected (would require
  reading OpenCode source/docs beyond the model list, or a live call — neither was done). Whether it
  strips, renames or rejects top-level `reasoning_effort` remains unconfirmed.
- No primary OpenCode documentation was fetched that explicitly lists supported effort values for
  `deepseek-v4.1-flash`; the model-id evidence is from OpenCode's own console list (secondary in this
  note only because it was obtained via search snippet, though it is a first-party OpenCode page).
