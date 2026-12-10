# ADR 0014 — Output token budget and visible truncation

**Status:** accepted (2026-12-10).
**Covers:** D31 — one output cap in Core, the finish reason in the contract, and
a truncated answer that is visible instead of silent.

## Context

The Ask path built its request without `max_tokens`, so the provider default
applied: 8K non-thinking and 64K with thinking on the DeepSeek API. The largest
observed turn in this project's own sessions was 65,527 output tokens — that is
the 64K default, not a product choice. The `finish_reason` field also arrived in
the response and was dropped by `ChatChoice`, so a turn cut at the limit was
invisible to the UI.

The product promises one or two sentences in the system prompt. The only real
app turn on record (`history.json`) is 106 tokens. Across 7,611 assistant
messages with token data (2026-11-15 → 2026-12-10):

| metric (`tokens.output`) | value |
|---|---|
| min / median / mean | 0 / 137 / 252.6 |
| p90 / p95 / p99 / max | 513 / 785.5 / 1,787 / 65,527 |
| >1000 / >2000 / >4000 / >8000 | 275 (3.6%) / 59 (0.8%) / 12 (0.16%) / 1 |
| `tokens.reasoning` p50 / p95 / p99 | 28 / 1,542 / 4,080 |
| `tokens.input` p50 / p90 / p95 | 721 / 4,673 / 13,001 |

## Decision

- **One cap of 8192 output tokens**, held in Core as
  `LLMDefaults.maxOutputTokens` and applied by `CompanionEngine` to every turn.
  There is no per-profile field and no UI, so no profile can drift.
  - It equals the vendor's non-thinking default, so the Go path that works today
    is unchanged.
  - It is ~10x the observed p95 and ~4.6x the p99, and it cuts the 64K default
    that produced the outlier.
- **`FinishReason` enters the LLM contract** (`stop`, `length`, `contentFilter`,
  `toolCalls`, `other(raw)`), and `LLMEvent.done` carries it. The provider maps
  wire values at the boundary; a missing reason becomes `.other(nil)`. An
  Anthropic-style `stop_reason` maps to the same enum when that boundary exists.
- **Truncation is visible and is not an error**: the engine emits
  `CompanionEvent.truncated` before `.completed` when the reason is `.length`;
  the view model marks the turn and the Ask transcript shows a quiet note. The
  semantic state stays `happy`/`confused`, and the partial answer is stored in
  `history.json` normally.
- **The connection probe uses the same cap.** `max_tokens` is a ceiling, not a
  charge, so the probe exercises the production shape.
- **`stream_options: {include_usage: true}`** is sent on every request. The
  provider emits `LLMEvent.usage`; the Mac layer logs prompt/completion counts
  with `privacy: .private`. Nothing is persisted and the payload gains no
  identity, path or content field.

## Consequences

- A turn can no longer stream to the vendor's 64K default. Above 8192 the answer
  is cut, and the user sees the note instead of a silently incomplete answer.
- Reasoning tokens count inside `completion_tokens`, so a thinking profile spends
  the same budget on reasoning plus answer. 8192 covers the observed reasoning
  p99 (4,080) plus the answer; above that the cut is visible and the user can
  configure an effort.
- The outbound payload gains exactly two keys (`max_tokens`, `stream_options`),
  pinned by `PrivacyPayloadTests`.
- Token counts are available for local diagnostics only; Core stays
  Foundation-only and Linux CI unaffected (the logger lives in the Mac layer).
- If the profile uses `api.deepseek.com` without an effort, thinking is on by
  default and the 8192 cap may bind earlier than on the Go gateway. That risk is
  accepted: the failure mode is a visible cut, not an empty or runaway answer.

## Alternatives

- **2048 for non-thinking and 8192 for thinking.** Rejected: the app does not
  know the mode before sending, and 2048 is below the observed reasoning p99, so
  a thinking profile could return a cut or empty-looking answer.
- **4096 flat.** Rejected: only ~2.3x the p99 and no headroom for reasoning,
  while buying little over 8192 for a chat companion.
- **Force `thinking: {type: "disabled"}` to allow a tighter cap.** Rejected for
  now: unverified on the Go gateway, and a 400 would hit the default profile that
  works today. Revisit after an A/B with `thinking` alone.
- **Per-profile `max_tokens`.** Rejected: needs UI and config migration before
  any profile needs a different ceiling.
- **Silent truncation.** Rejected: the dropped `finish_reason` was the original
  defect.
