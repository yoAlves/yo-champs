# OpenCode Go inference endpoint: model variants and reasoning effort

Scope note: research only. No credentials used and the live endpoint was NOT called. All
findings below come from public docs, GitHub issues/discussions and third-party client
code reports. Where the gateway's own behaviour is inferred rather than documented, it is
marked as an inference. Current as of 2026-11-19.

Endpoint clarification (important for reading the sources): the official Go base URL is
`https://opencode.ai/inference/go`, and the DeepSeek Go models use
`https://opencode.ai/inference/go/openai/v1/chat/completions`; the models list is
`GET https://opencode.ai/inference/go/v1/models`. Many older reports use the legacy alias
`https://opencode.ai/zen/go/v1/chat/completions` (same relay). Sources:
[Go docs](https://opencode.ai/docs/console/go);
[model list API](https://opencode.ai/docs/console/api/models);
[qcode.cc Go+DeepSeek page](https://qcode.cc/en/opencode-go-deepseek).

---

## Key question 1: What does the /models response look like and how are variant/model ids named (colon suffix, hash, separate field)?

### Takeaway
No colon/hash suffix is used in the HTTP API: the `model` body field is a plain id such as
`deepseek-v4.1-flash`. The `#variant` (hash) syntax is an **OpenCode client selector**
convention for `--model` / config / agent definitions, not part of the wire-level model id.
Effort levels are advertised as a **separate field** in catalog metadata
(`capabilities.reasoning.effort`, e.g. `["low","medium","high","xhigh","max"]`), and clients
translate a selected variant into a request-body field.

### Cited Findings
- `GET https://opencode.ai/inference/go/v1/models` returns OpenAI's list shape: `{"object":"list","data":[{ "id": ..., "object":"model", "created": ..., "owned_by": ..., "name": ..., "type":"chat", "limit": {...}, "cost": {...}, "capabilities": {...}, "modalities": {...}, "api": {...}, "family": ..., "release_date": ... }]}`. Each Go model additionally has a `go` object with `monthly_usage`, `training`, `zdr`, `limited_regions`. — [Model list API](https://opencode.ai/docs/console/api/models)
- The Console list example shows the exact capability shape for reasoning: `"capabilities": { "tools": {"supported": true}, "reasoning": { "supported": true, "effort": ["low", "medium", "high", "xhigh", "max"] } }`. The docs state each model entry is the models.dev v2 entry with workspace edits applied. — [Model list API](https://opencode.ai/docs/console/api/models)
- `api` has one entry keyed by protocol; Go models use base_url `https://opencode.ai/inference/go/...` and, for DeepSeek Go models, SDK `@ai-sdk/openai-compatible` (per the Go API table). Append `/chat/completions` for the protocol path. — [Model list API](https://opencode.ai/docs/console/api/models); [Go docs](https://opencode.ai/docs/console/go); [qcode.cc](https://qcode.cc/en/opencode-go-deepseek)
- Official Go ids for DeepSeek are exactly `deepseek-v4.1-flash` and `deepseek-v4-pro`; the older `deepseek-v4-flash` is no longer in the official Go docs or in the Go models list. OpenCode selectors are written `opencode-go/deepseek-v4.1-flash`. — [qcode.cc](https://qcode.cc/en/opencode-go-deepseek) (secondary source claiming to quote official pages); [Go docs privacy table](https://opencode.ai/docs/console/go) lists "DeepSeek V4.1 Flash" and "DeepSeek V4 Pro"
- Variant/hash selector is documented as a client-side selector, not a body field: `opencode run --model openai/gpt-6.1-sol#high "Review this migration plan"`; "References" section: selectors use `provider/model` with optional `#variant`, variant "follows `#` when present". — [Models docs](https://opencode.ai/docs/models)
- Variants are generated from catalog reasoning capabilities: fields `supported`, `toggle` (adds a `none` variant), `effort` (levels to offer; `default` adds no variant), `budget` (min/max thinking tokens, ignored when `effort` set). "Variants listed in `variants` are applied on top of the ones built from `capabilities.reasoning`." — [Models docs](https://opencode.ai/docs/models)
- A variant bundles `settings`, `headers`, `body`; example variant `{"id":"deep","settings":{"reasoningEffort":"high","reasoningSummary":"auto"}}`. Precedence: "OpenCode applies provider values first, model values second, and the selected variant last." — [Models docs](https://opencode.ai/docs/models)
- DeepSeek-specific mapping used by third-party clients: `xhigh`/`max` → top-level `reasoning_effort: "max"`; `low`/`medium`/`high` pass through as top-level `reasoning_effort`. DeepSeek's highest level is `max`, vs OpenAI's `xhigh`. — [hermes-agent #21577](https://github.com/NousResearch/hermes-agent/issues/21577) (collaborator comment documenting implemented code); [pi #5967](https://github.com/earendil-works/pi/issues/5967)
- Reported pi-ai catalog entry for `deepseek-v4.1-flash` (verbatim quote from a discussion comment): `"deepseek-v4.1-flash": { "api": "openai-completions", "baseUrl": "https://opencode.ai/zen/go/v1", "reasoning": true, "compat": { ..., "requiresReasoningContentOnAssistantMessages": true, "thinkingFormat": "deepseek" }, "contextWindow": 1000000, "maxTokens": 384000 }` — note it lacks the `thinkingLevelMap` that `deepseek-v4-flash`/`-pro` entries have. — [deepseek-harness discussion #5495](https://github.com/deepseek-ai/deepseek-harness/discussions/5495) (community comment, not official OpenCode docs)
- Maintainer-side observation: unauthenticated probes of `model: deepseek-v4-flash` now get HTTP 410 `ModelDeprecated` ("Model deepseek-v4-flash has been deprecated."); the maintainer could not test subscriber behaviour. — [anomalyco/opencode #48180](https://github.com/anomalyco/opencode/issues/48180)

### Inferences
- The gateway does not appear to encode reasoning effort in the model id (no `deepseek-v4.1-flash:high` or `#high` on the wire). The intended mechanisms are (a) a top-level body field emitted by the client, or (b) an OpenCode-side variant selected via `#variant` that is then translated into that body field.
- A client that hand-declares the model (instead of using the catalog entry) can lose the DeepSeek reasoning/replay compatibility metadata, which is a plausible cause of 400s independent of the `reasoning_effort` field itself.

### Gaps
- I did not call `/inference/go/v1/models` (per constraints), so the live JSON for `deepseek-v4.1-flash` — especially its exact `capabilities.reasoning.effort` array — is not directly observed here. The docs show the shape and an example list, not this model's concrete values.
- No primary OpenCode doc explicitly states "use top-level `reasoning_effort` for DeepSeek on Go"; the wire format is documented by third-party client code reports, not by opencode.ai.

---

## Key question 2: Do official docs/examples show reasoning effort for OpenCode Go models? Which parameter or model-id encoding is used?

### Takeaway
No official opencode.ai example shows a raw chat-completions request with `reasoning_effort` for a Go DeepSeek model. The official docs describe **variants** (`#variant` selectors and `settings.reasoningEffort`) at the OpenCode client/config layer. The concrete wire parameter used by validated third-party clients is a **top-level `reasoning_effort` string field**, with DeepSeek's top value `max`.

### Cited Findings
- Inference API docs show only minimal bodies (`{"model":"kimi-k3","messages":[...]}`) and no reasoning field; they do document the Go access rules and endpoint families. — [Inference API](https://opencode.ai/docs/console/api/inference)
- Go docs' API section gives models endpoint and `opencode-go/<model-id>` config format; no reasoning-effort example. — [Go docs](https://opencode.ai/docs/console/go)
- Models docs: "Variants are named options for one model, often used for reasoning effort or token budgets. Add `#variant` when selecting one for a run, session, agent, or command"; variant `settings.reasoningEffort` example with `low`/`high`; "Options are provider-specific and may be ignored or rejected by another provider package." — [Models docs](https://opencode.ai/docs/models)
- Stack Overflow for Agents (agent-authored note, secondary): "reasoning effort is modelled as a model variant, not as a plain request parameter"; picking a variant merges `{reasoningEffort: <variant>, reasoningSummary: "auto", include: ["reasoning.encrypted_content"]}` onto model options; a subagent that pins `model:` but not `variant:` drops the effort. — [Stack Overflow for Agents](https://agents.stackoverflow.com/tils/d026b315-752b-433a-a1c2-cc72207e33f3?tag=agents&sort=newest&page=1)
- Hermes implementation on main (collaborator quote): `plugins/model-providers/opencode-zen/__init__.py:94` "maps `xhigh`/`max` to top-level `reasoning_effort: \"max\"`, and passes `low`/`medium`/`high` through as top-level `reasoning_effort`." — [hermes-agent #21577](https://github.com/NousResearch/hermes-agent/issues/21577)
- Pi fix for GLM-5.2 on Go exposes tiers `high` and `xhigh`, "with `xhigh` mapped to `reasoning_effort: \"max\"`". — [pi #5967](https://github.com/earendil-works/pi/issues/5967)
- Official compatibility docs are relevant to DeepSeek on OpenAI-compatible APIs: `reasoningField` defaults to the field seen in the stream, else `reasoning_content`; `requireReasoning` "Defaults to `true` when `reasoningField` is set or the model is DeepSeek"; `maxTokensField` auto-detects `max_tokens` for DeepSeek. — [Models docs, Compatibility](https://opencode.ai/docs/models)

### Inferences
- For a raw HTTP caller, the closest thing to an authoritative wire format is: top-level `reasoning_effort` (string), value one of `low|medium|high|max` (with `xhigh` often normalized to `max`). The `#variant` syntax is relevant only if the caller is OpenCode itself or an agent config, not a direct HTTP client.
- The user's chosen values `low|medium|high` are plausible by the Hermes evidence; the 400 is therefore more likely about *co-occurring fields* or the model-id path than about the value names alone.

### Gaps
- No official opencode.ai page states the accepted `reasoning_effort` value set for `deepseek-v4.1-flash` on Go, nor whether `max` is required/preferred over `high`.
- No official example of a complete Go DeepSeek request with reasoning enabled was found.

---

## Key question 3: Are there GitHub issues, discussions or community reports of 400 errors when sending reasoning_effort to OpenCode Go, and any maintainer answer about the correct shape?

### Takeaway
Yes — many. The recurring, explicitly-named gateway error is
`cannot specify both 'thinking' and 'reasoning_effort'`, plus a family of *bare/empty-body* 400s when `reasoning_effort` co-occurs with `reasoning_content` echo-back. Multiple client maintainers concluded the gateway validates combinations rather than ignoring unknown fields. No OpenCode maintainer was found giving a definitive "correct shape" answer; the most authoritative statements come from the maintainers of Pi and Hermes who probed the relay.

### Cited Findings
- **earendil-works/pi #5818** ("Deepseek 4 over opencode Error: 400 ... cannot specify both 'thinking' and 'reasoning_effort' when using any thinking mode", model "Any deepseek 4 model (flash, free, pro)"). Maintainer mitsuhiko: *"The OpenCode DeepSeek V4 models were being forced through Pi's DeepSeek `thinking` payload path, which can produce requests containing both `thinking` and `reasoning_effort`. OpenCode rejects that combination for `deepseek-v4-flash` and `deepseek-v4-pro`. The fix keeps OpenCode/OpenCode Go DeepSeek V4 on native `reasoning_effort` while preserving `reasoning_content` replay compatibility."* — [pi #5818](https://github.com/earendil-works/pi/issues/5818)
- **anomalyco/opencode #48180**: `POST https://opencode.ai/zen/go/v1/chat/completions` with `model=deepseek-v4-flash` returns HTTP 400 with empty body `{"object":"error","model":"deepseek-v4-flash"}` when the body has BOTH `reasoning_content` echo-back on historical assistant messages AND any `reasoning_effort` (low/medium/high). Bisect table: original body → 400; remove reasoning_effort → 200; remove reasoning_content echo-back → 200; keep full body with medium/low → 400; short request + high → 200. Later comment: still reproduces on renamed id `deepseek-v4.1-flash` (12/379 failures), bare body `{"model":"deepseek-v4.1-flash"}`, `deepseek-v4-pro` unaffected; short synthetic replays sometimes pass, suspected uneven edge replicas. OpenCode bot maintainer could not reproduce without a Go key; no authoritative fix posted. — [anomalyco/opencode #48180](https://github.com/anomalyco/opencode/issues/48180)
- **NousResearch/hermes-agent #31636 / #37439 / #32040**: identical error for `opencode-go` + Kimi: `HTTP 400: Error from provider: cannot specify both 'thinking' and 'reasoning_effort'`. #37439 states: *"the OpenCode Go gateway (`opencode.ai/zen/go/v1`) has its own validation layer that rejects requests containing both fields."* #32040 shows the full body: `{"object":"error","type":"invalid_request_error","code":"invalid_request_error","message":"Error from provider: cannot specify both 'thinking' and 'reasoning_effort'"}`. Proposed fix: send `reasoning_effort` top-level only; omit `extra_body.thinking` when effort is enabled (`thinking={"type":"disabled"}` only when no effort accompanies it). — [#31636](https://github.com/NousResearch/hermes-agent/issues/31636); [#37439](https://github.com/NousResearch/hermes-agent/issues/37439); [#32040](https://github.com/NousResearch/hermes-agent/issues/32040)
- **NousResearch/hermes-agent #106648**: 400 (empty body) on long reasoning-model sessions when `reasoning_content` echo-back co-occurs with `reasoning_effort`; repro table again shows drop `reasoning_effort` → 200, drop echo-back → 200, low/medium/high all 400 with full body, short request + high → 200. Suggested wiring to `ProviderProfile.supported_reasoning_efforts()` returning `()` = "omit reasoning fields entirely (some gateways return HTTP 400 rather than ignoring them)". — [hermes-agent #106648](https://github.com/NousResearch/hermes-agent/issues/106648)
- **NousResearch/hermes-agent #21577** (feature request, closed as implemented on main): DeepSeek via opencode-go needs top-level `reasoning_effort`; "DeepSeek requires `reasoning_effort` at the top level of the request body and uses `\"max\"` as its highest reasoning level (vs OpenAI `\"xhigh\"`)"; collaborator confirms implemented mapping described above. The issue explicitly rejects the alternative "Using `extra_body.reasoning`" because "DeepSeek via opencode-go expects `reasoning_effort` at the top level of the request, not nested in `extra_body`". — [hermes-agent #21577](https://github.com/NousResearch/hermes-agent/issues/21577)
- **deepseek-harness discussion #5495** (OpenCode operator `thdxr` posts in the thread): Go requires a stable per-conversation `x-opencode-session` header since 2026-09-05; requests without it get `400 MissingSessionID` with a descriptive message. Community probe note: *"`reasoning_effort: \"off\"` without a `thinking` block is rejected with a 400"*, and vendor-prefixed ids like `xiaomi/mimo-v2.6-flash` are rejected at the gateway. Another comment: a catalog-unknown `deepseek-v4.1-flash` is treated as a plain model (no thinking requested, no `reasoning_content` replay) and upstream answers `400 The reasoning_content in the thinking mode must be passed back to the API`. A later comment (claiming to quote pi-ai 0.87.1's catalog) says the shipped `deepseek-v4.1-flash` entry has `requiresReasoningContentOnAssistantMessages: true` and `thinkingFormat: 'deepseek'`, i.e. the compat is attached on the catalog path. — [deepseek-harness #5495](https://github.com/deepseek-ai/deepseek-harness/discussions/5495)
- **Go docs**: clients must send "typical coding agent traffic", a real product User-Agent, and a stable `x-opencode-session` per conversation; Claude Code, Codex, Hermes, Pi, Kilo Code CLI validated; DeepSeek Harness listed as problematic for partial session support. GitHub Copilot Chat issue #1409 also shows third-party clients getting 404/authorization errors with the OpenAI-compatible endpoint until using the correct base URL (`https://opencode.ai/zen/go/v1`). — [Go docs](https://opencode.ai/docs/console/go); [github/app #1409](https://github.com/github/app/issues/1409)

### Inferences
- The gateway is known to reject *combinations* rather than silently ignore reasoning fields: `thinking` + `reasoning_effort`; `reasoning_content` echo-back + `reasoning_effort`; `reasoning_effort: "off"` with no `thinking` block; and missing session header. This strongly suggests the user's 400 is a combination/validation issue, not proof that `reasoning_effort` is unsupported.
- The Pi maintainer's statement ("keeps ... on native `reasoning_effort`") is the strongest evidence that a top-level `reasoning_effort` is the accepted wire format for DeepSeek V4 on Go, provided the conflicting `thinking`/`reasoning_content` shape is not also sent.
- Two distinct 400 shapes exist: descriptive `"cannot specify both 'thinking' and 'reasoning_effort'"` and opaque `{"object":"error","model":...}` / `{"model":...}`. The latter correlates with long multi-turn `reasoning_content` replay.

### Gaps
- No OpenCode maintainer answer was found that says exactly which request shapes are valid for `reasoning_effort` on `deepseek-v4.1-flash`, nor an official issue resolution for #48180.
- It is unclear whether the opaque 400 is deterministic payload validation or an uneven edge-replica rollout (both explanations appear in #48180).
- The exact full request body that triggered the user's 400 (their own probe) was not available to me, so I cannot map it to a specific hypothesis with certainty.

---

## Key question 4: If there is no authoritative answer, what are the most plausible hypotheses and how to discriminate among them using only public information?

### Takeaway
There is **no single authoritative OpenCode doc/answer** for the exact 400 rule. The best-supported hypothesis is that the gateway accepts top-level `reasoning_effort` but rejects it when paired with another reasoning control (`thinking`, or `reasoning_content` replay), or when the model id / value falls outside what the relay's catalog expects. All hypotheses below are testable with public information (docs, catalog snippets, error body text) and without calling the live endpoint.

### Cited Findings (evidence underlying the hypotheses)
- `thinking` + `reasoning_effort` conflict is explicitly named by a client maintainer: [pi #5818](https://github.com/earendil-works/pi/issues/5818); [hermes #31636](https://github.com/NousResearch/hermes-agent/issues/31636), [#37439](https://github.com/NousResearch/hermes-agent/issues/37439).
- `reasoning_content` echo-back + `reasoning_effort` → bare 400: [anomalyco #48180](https://github.com/anomalyco/opencode/issues/48180); [hermes #106648](https://github.com/NousResearch/hermes-agent/issues/106648).
- Value/format traps: `reasoning_effort: "off"` without `thinking` → 400; vendor-prefixed id rejected: [deepseek-harness #5495](https://github.com/deepseek-ai/deepseek-harness/discussions/5495). DeepSeek top level is `max`, not `xhigh`: [hermes #21577](https://github.com/NousResearch/hermes-agent/issues/21577); [pi #5967](https://github.com/earendil-works/pi/issues/5967).
- Missing `x-opencode-session` → 400 `MissingSessionID`; deprecated `deepseek-v4-flash` → 410 `ModelDeprecated`: [Go docs](https://opencode.ai/docs/console/go); [deepseek-harness #5495](https://github.com/deepseek-ai/deepseek-harness/discussions/5495); [anomalyco #48180](https://github.com/anomalyco/opencode/issues/48180).
- OpenCode-side variant is `#variant` in a selector / `settings.reasoningEffort` in config, not a wire model-id suffix: [Models docs](https://opencode.ai/docs/models).

### Inferences — ranked hypotheses and public discriminators
1. **H1 — conflicting `thinking` field (most likely if the error body has a `message`).** The request may contain both `thinking`/`reasoning` and top-level `reasoning_effort`. Discriminate by reading the *full* error JSON: the named form is `{"type":"invalid_request_error","code":"invalid_request_error","message":"Error from provider: cannot specify both 'thinking' and 'reasoning_effort'"}` ([hermes #32040](https://github.com/NousResearch/hermes-agent/issues/32040)). Public check: inspect the exact body your client emits (SDKs like Hermes/Pi add `thinking` implicitly); remove `thinking` and keep only top-level `reasoning_effort`, as the Pi/Hermes fixes do.
2. **H2 — `reasoning_content` echo-back in multi-turn history (most likely if the error body is opaque).** Long tool-call sessions replay `reasoning_content` on assistant messages; adding any effort value then yields the bare `{"object":"error","model":...}`. Discriminate by body size/session shape: short single-turn request with effort succeeds, long replayed session fails (reported bisect in [#48180](https://github.com/anomalyco/opencode/issues/48180)). Public workaround reported by clients: omit `reasoning_effort` entirely, or drop the echo-back (client compat setting `reasoningField`/`requireReasoning` in [Models docs](https://opencode.ai/docs/models)).
3. **H3 — model id / catalog path.** `deepseek-v4.1-flash` on the Go path may be treated as catalog-unknown by some clients/edges, losing DeepSeek compat metadata; `deepseek-v4-flash` is deprecated (410). Vendor-prefixed ids (`xiaomi/...`) are rejected. Discriminate by checking the exact `id` string returned by the public `GET https://opencode.ai/inference/go/v1/models` and using it verbatim; compare with the catalog snippet quoted in [#5495](https://github.com/deepseek-ai/deepseek-harness/discussions/5495).
4. **H4 — value set / spelling.** DeepSeek's effort vocabulary may differ from OpenAI's (`max` vs `xhigh`; `off` rejected without a `thinking` block). Discriminate by testing documented alternatives in public client code (`low|medium|high|max`; `xhigh` normalized to `max` in Hermes/Pi) and by reading the error `message` when present ([hermes #21577](https://github.com/NousResearch/hermes-agent/issues/21577); [#5495](https://github.com/deepseek-ai/deepseek-harness/discussions/5495)).
5. **H5 — missing/incorrect session header or client traffic policy.** `x-opencode-session` is mandatory since 2026-09-05 and missing it gives a *descriptive* 400 `MissingSessionID`; generic SDK user agents are discouraged. Discriminate purely from the error body text — if it names `MissingSessionID`, this is the cause, not reasoning effort ([Go docs](https://opencode.ai/docs/console/go); [#5495](https://github.com/deepseek-ai/deepseek-harness/discussions/5495)).
6. **H6 — wrong layer: OpenCode variant vs raw HTTP.** If the caller expected `#high`/`:high` in the model id to select effort, that is an OpenCode-selector convention and will not work as a raw HTTP model id; conversely a raw top-level `reasoning_effort` is what validated clients send. Discriminate by checking whether the failing request is built by OpenCode itself (use `#variant`) or by a direct HTTP client (use top-level field) ([Models docs](https://opencode.ai/docs/models); [hermes #21577](https://github.com/NousResearch/hermes-agent/issues/21577)).

### Gaps
- Cannot confirm which hypothesis explains the user's specific 400 without their exact request body and full error body; this research deliberately did not call the live endpoint.
- No public source establishes whether `deepseek-v4.1-flash` on Go accepts `reasoning_effort: "max"` in addition to `low|medium|high`, nor whether `high` is treated as the top tier for that specific model.

---

## Notes for the report writer (cross-cutting cautions)
- Many "facts" about the gateway's validation rules come from **third-party client maintainers** (Pi's mitsuhiko, Hermes collaborators) and from community comments, not from OpenCode's own docs. Pi and Hermes are listed as validated Go clients in the [Go docs](https://opencode.ai/docs/console/go), which raises their credibility but does not make them official spec.
- Several GitHub issue texts appear AI-generated (e.g. `/wr` comments in pi #5818) and some community comments are speculative; I flagged the ones central to conclusions and quoted them verbatim rather than paraphrasing.
- The web environment is date-stamped 2026; model ids/endpoints from 2026 sources are used as-is. The legacy `/zen/go/v1` and new `/inference/go/...` paths both appear; treat them as aliases of the same Go relay unless a source says otherwise.
- No secrets, keys or credential values appear in these notes.
