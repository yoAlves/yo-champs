import Foundation

/// Product-wide LLM defaults. Core owns the output budget so every provider
/// path shares one cap instead of each profile or call site picking its own.
public enum LLMDefaults {
    /// Output cap for one turn. Sits far above the observed product p99 while
    /// still cutting the vendor's 64K default (ADR 0014).
    public static let maxOutputTokens = 8192
}
