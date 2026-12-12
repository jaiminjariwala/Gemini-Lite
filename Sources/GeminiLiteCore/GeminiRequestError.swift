import Foundation

enum GeminiRequestError: LocalizedError, Equatable {
    case modelQuota, sharedQuota, groundingQuota, groundingAccess(Int), unknownQuota

    var allowsFallback: Bool { self == .modelQuota }

    var errorDescription: String? {
        switch self {
        case .modelQuota: "Gemini reached this model’s request or token limit (HTTP 429). Check the model’s limits in Google AI Studio."
        case .sharedQuota: "This Google project reached a shared quota or billing limit (HTTP 429). Check the project’s usage and billing in Google AI Studio."
        case .groundingQuota: "Gemini reached its Google Search grounding limit (HTTP 429). Check the project’s Search grounding quota in Google AI Studio."
        case .groundingAccess(let status): "Google Search grounding is unavailable for this request (HTTP \(status)). Check the selected model’s Search support and your project’s billing tier."
        case .unknownQuota: "Gemini reported a rate or quota limit (HTTP 429). Check the project’s rate limits in Google AI Studio."
        }
    }

    static func classify(status: Int, data: Data, model: String, usesSearch: Bool) -> Self? {
        guard status == 429 || (usesSearch && [400, 403, 404].contains(status)) else { return nil }
        let envelope = data.count <= 65_536 ? (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] : nil
        let error = envelope?["error"] as? [String: Any]
        let message = (error?["message"] as? String ?? "").lowercased()
        let details = error?["details"] as? [[String: Any]] ?? []
        let violations = details.flatMap { $0["violations"] as? [[String: Any]] ?? [] }
        let metrics = violations.map { violation in
            ["quotaMetric", "quotaId"].compactMap { violation[$0] as? String }.joined(separator: " ").lowercased()
        }
        let reasons = details.compactMap { $0["reason"] as? String }.joined(separator: " ").lowercased()
        let quotaText = (metrics + [reasons, message]).joined(separator: " ")
        let refersToSearch = quotaText.contains("grounding") || quotaText.contains("google_search") || quotaText.contains("google search")
        if status != 429 {
            return refersToSearch ? .groundingAccess(status) : nil
        }
        if refersToSearch { return .groundingQuota }
        if ["billing", "spend", "budget", "project-wide", "project wide"].contains(where: quotaText.contains) {
            return .sharedQuota
        }
        if !violations.isEmpty {
            let modelScoped = zip(violations, metrics).allSatisfy { violation, metric in
                let dimensions = violation["quotaDimensions"] as? [String: String]
                return dimensions?["model"] == model && isGenerationQuota(metric)
            }
            return modelScoped ? .modelQuota : .unknownQuota
        }
        // The OpenAI-compatible endpoint can flatten the quota details into its message.
        let escaped = NSRegularExpression.escapedPattern(for: model.lowercased())
        let modelQuota = message.split(whereSeparator: \.isNewline).filter { $0.contains("quota exceeded for metric:") }
        if !modelQuota.isEmpty, modelQuota.allSatisfy({ line in
            isGenerationQuota(String(line)) &&
            line.range(of: #"\bmodel:\s*"# + escaped + #"(?=[\s,.;]|$)"#, options: .regularExpression) != nil
        }) { return .modelQuota }
        return .unknownQuota
    }

    private static func isGenerationQuota(_ metric: String) -> Bool {
        metric.contains("generate_content") || metric.contains("generatecontent")
    }
}
