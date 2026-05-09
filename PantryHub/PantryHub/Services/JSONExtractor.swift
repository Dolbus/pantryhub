//
//  JSONExtractor.swift
//  PantryHub
//
//  Shared helper to extract JSON from LLM response text (handles markdown wrappers, bounds safety).
//

import Foundation

enum JSONExtractor {
    /// Extracts JSON object from text that may be wrapped in markdown or extra content.
    /// Uses brace-counting to find the matching closing brace, ignoring trailing text.
    static func extract(from text: String) -> String {
        guard !text.isEmpty else { return "{}" }

        if let start = text.range(of: "```json"),
           let searchRange = text.range(of: "```", range: start.upperBound..<text.endIndex),
           searchRange.lowerBound >= start.upperBound {
            let inner = String(text[start.upperBound..<searchRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty { return inner }
        }

        guard let openIndex = text.firstIndex(of: "{") else { return "{}" }

        var depth = 0
        var inString = false
        var escaped = false
        var endIndex = openIndex

        for i in text[openIndex...].indices {
            let ch = text[i]
            if escaped { escaped = false; continue }
            if ch == "\\" && inString { escaped = true; continue }
            if ch == "\"" { inString.toggle(); continue }
            if inString { continue }
            if ch == "{" { depth += 1 }
            else if ch == "}" {
                depth -= 1
                if depth == 0 {
                    endIndex = i
                    break
                }
            }
        }

        if depth == 0 {
            return String(text[openIndex...endIndex])
        }

        if let end = text.range(of: "}", options: .backwards),
           end.upperBound > openIndex {
            return String(text[openIndex..<end.upperBound])
        }

        return text
    }
}
