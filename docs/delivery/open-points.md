# Open points

Tracked technical debt and follow-ups for the project. Each point keeps its
severity, the complexity to close it, and where the evidence lives. Re-triage at
every release; move a point out only when it is fixed and covered by a test.

- **Critical:** correctness or security risk that should be closed before the
  next release.
- **Should:** worth one focused refinement round soon (robustness, clarity,
  test coverage of a real behavior).
- **Backlog:** accepted trade-off or improvement with no current risk.

Complexity: **S** (one file, under an hour), **M** (a few files or a new test
suite, a day), **L** (design work or a cross-module change).

| ID | Point | Severity | Size | Evidence / where |
|---|---|---|---|---|
| O2 | A failed post-write `chmod` reports the turn as failed even though the history was saved; the atomic write leaves a sub-ms umask window before `0600` | Should | S | `Sources/YoChampsCore/Conversation/FileConversationStore.swift` |
| O3 | `config.json` is created without explicit modes; the shared Application Support directory only becomes `0700` after the first history save | Should | S | `Sources/YoChampsMac/ProviderConfigFileStore.swift`; documented in the threat model |
| O4 | `ConversationRetention` falls back to `.max` (drop everything) when encoding fails, instead of failing safe | Should | S | `Sources/YoChampsCore/Conversation/ConversationRetention.swift` |
| O5 | `ProviderTransportPolicy.requireSecure` silently accepts non-`http(s)` schemes, and an `http` URL without a host yields `insecureBaseURL(host: "")` | Should | S | `Sources/YoChampsProviders/ProviderConfig.swift` |
| O6 | Release build emits "no calls to throwing functions occur within 'try' expression" at the Settings connection test | Should | S | `Sources/YoChampsMac/SettingsViewModel.swift` |
| O7 | `StubSecretStore.secret` returns `nil` silently, so the "validate before reading the key" test rests on message wording | Should | S | `Tests/YoChampsMacTests/SettingsViewModelTests.swift` |
| O8 | Store-level test for "an oversized newest turn survives the cap" is missing (only the pure policy is covered) | Should | S | `Tests/YoChampsCoreTests/FileConversationStoreTests.swift` |
| O9 | Parser edge cases (`***bold***`, `****`, same-style re-open) are untested; nesting is O(k²) in the pathological case; merged runs concatenate strings | Backlog | M | `Sources/YoChampsCore/Text/MarkdownParser.swift` |
| O10 | `sizeThatFits` returns `nil` when no width is proposed (no last-size cache); a pasteboard write failure is swallowed | Backlog | S | `Sources/YoChampsMac/SelectableMarkdownText.swift` |
| O11 | Component tests skip font weight, combined bold+italic, and an out-of-range selection range | Backlog | S | `Tests/YoChampsMacTests/SelectableMarkdownTextTests.swift` |
| O12 | The `ui` workflow is a non-required signal; its nightly run depends on the hosted runner's GUI session, and the Xcode project resolves `KeyboardShortcuts` from the network each cold run (no `Package.resolved`) | Backlog | S | `.github/workflows/ui.yml`, `YoChamps.xcodeproj` |
| O13 | LAN models over plain `http` are rejected by design; an explicit per-profile override is not implemented | Backlog | M | `docs/security/data-and-privacy.md`; ADR 0013 alternatives |
| O14 | History stays plaintext JSON for same-user processes; app-level encryption and transcript replay are future work | Backlog | L | ADR 0013; `docs/product/roadmap.md` |
| O15 | Watcher: the SIGALRM-to-142 path is not exercised by the fake `gh` (it is exercised by real PRs); remaining review suggestions are cosmetic | Backlog | S | `scripts/pr-checks.sh`, `scripts/pr-checks-test.sh` |
| O16 | Config tests exercise only the decoder path; the encoder/registry rejection is not asserted directly, and the error-description test does not check the profile id and host in the message | Should | S | `Tests/YoChampsProvidersTests/ProviderConfigTests.swift` |
| O17 | No `performSave` regression test proving Settings Save rejects a remote `http` base URL before the Keychain write | Should | S | `Sources/YoChampsMac/SettingsViewModel.swift`, `Tests/YoChampsMacTests/SettingsViewModelTests.swift` |
| O18 | `ConversationRetention`'s doc comment promises no assistant answer without its question, which an odd legacy array can violate | Backlog | S | `Sources/YoChampsCore/Conversation/ConversationRetention.swift` |
| O19 | Answers using `*italic*` or `<u>...</u>` render with literal markers: the parser only knows `**bold**`, `_italic_` and `~~strikethrough~~`, and V0 has no underline. Accept the common syntax / add underline, or steer the system prompt to the supported subset | Should | M | `Sources/YoChampsCore/Text/MarkdownParser.swift`, `Tests/YoChampsCoreTests/MarkdownParserTests.swift`; repro: `**negrito**, *itálico* e <u>sublinhado</u>` |
| O20 | Intermittent HTTP 400 from the OpenCode Go gateway when a top-level `reasoning_effort` is sent for `deepseek-v4.1-flash`: `low`/`medium`/`high` failed first, then `low` connected with the same wire shape after PR #32 surfaced the raw error body. Root cause still unknown; decide whether a gateway-specific shape or gate is needed | Should | M | Settings A/B on 2026-11-19; PR [#32](https://github.com/yoAlves/yo-champs/pull/32); research report `reports/Effort no OpenCode Go.md` |
| O21 | `ChatChunk.choices` is non-optional in the SSE decoder, so a usage-only chunk from a non-conformant server fails the turn instead of being ignored | Should | S | `Sources/YoChampsProviders/OpenAICompatibleProvider.swift` |
| O22 | ADR 0014 does not state the reasoning-only cut path: a turn that spends the whole budget on reasoning ends as `emptyResponse`, without the truncation note | Backlog | S | `docs/decisions/0014-output-token-budget.md` |
| O23 | `max_tokens` vs `max_completion_tokens` for OpenAI reasoning-era profiles is undocumented; the client always sends `max_tokens` | Backlog | S | `Sources/YoChampsProviders/OpenAICompatibleProvider.swift`; ADR 0014 |
| O24 | The truncation view-model test reads `turns[0].isPending` directly instead of awaiting the async turn, so it can race | Backlog | S | `Tests/YoChampsMacTests/CompanionViewModelTests.swift` |

## Closed

- **O1 — cross-host redirects** closed by PR [#28](https://github.com/yoAlves/yo-champs/pull/28)
  (`71442d7`): `RedirectGuard` rejects redirects outside the provider origin
  (host, scheme, port, missing host); `Tests/YoChampsNetworkTests/RedirectPolicyTests.swift`
  covers the matrix and `make provider-check` exercises it end to end.

## Next refinement round (proposed)

1. **O2 + O3** — private write path end to end: apply modes on the temp file,
   keep `clear()`/`save()` semantics, and cover the chmod failure path.
2. **O4 + O5** — fail-safe retention fallback and a documented transport
   contract.
3. **O6 + O7 + O8 + O16 + O17** — warning-free Release build and the test gaps
   that protect documented behavior.

Everything else stays in the backlog until a feature pulls it in.
