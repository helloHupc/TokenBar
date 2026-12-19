import Foundation

/// Tiny in-memory metadata for the SQLite-backed pricing catalog (~64 bytes instead of ~15-20 MB RAM).
public struct PricingCatalogMetadata: Sendable, Equatable {
    public let updatedAt: Date
    public let sourcesSummary: String
    public let modelCount: Int

    public init(updatedAt: Date, sourcesSummary: String, modelCount: Int) {
        self.updatedAt = updatedAt
        self.sourcesSummary = sourcesSummary
        self.modelCount = modelCount
    }
}

/// Locally cached model pricing catalog fetched on demand from open community sources
/// (LiteLLM + OpenRouter), completely independent of `ccusage` version updates.
public struct PricingCatalog: Sendable, Codable, Equatable {
    public let updatedAt: Date
    public let sources: [String]
    /// Normalized lowercase model keys -> USD per 1M token pricing.
    public let entries: [String: ModelPriceOverride]

    public init(updatedAt: Date, sources: [String], entries: [String: ModelPriceOverride]) {
        self.updatedAt = updatedAt
        self.sources = sources
        self.entries = entries
    }

    public var modelCount: Int {
        entries.count
    }

    /// Smart lookup supporting exact name, bracket prefixes (`[pi] model`), and provider prefixes (`org/model`).
    public func lookup(modelName: String) -> ModelPriceOverride? {
        for candidate in Self.lookupCandidates(for: modelName) {
            if let hit = entries[candidate] {
                return hit
            }
        }
        return nil
    }

    public static func lookupCandidates(for rawName: String) -> [String] {
        var candidates: [String] = []
        func add(_ s: String) {
            let clean = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !clean.isEmpty && !candidates.contains(clean) {
                candidates.append(clean)
            }
        }

        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        add(trimmed)

        // Strip leading "[tag] " prefix (e.g. "[pi] gpt-5.6-sol" -> "gpt-5.6-sol")
        var stripped = trimmed
        if stripped.hasPrefix("["), let closeIdx = stripped.firstIndex(of: "]") {
            let after = stripped.index(after: closeIdx)
            stripped = String(stripped[after...]).trimmingCharacters(in: .whitespacesAndNewlines)
            add(stripped)
        }

        // Strip provider prefix before "/" (e.g. "openai/gpt-6.3-astra" -> "gpt-6.3-astra")
        if let slashIdx = stripped.lastIndex(of: "/") {
            let bare = String(stripped[stripped.index(after: slashIdx)...])
            add(bare)
        }

        // Strip ":free" / ":exacto" / ":extended" suffix if present
        for base in candidates {
            if let colonIdx = base.firstIndex(of: ":") {
                let noSuffix = String(base[..<colonIdx])
                add(noSuffix)
            }
        }

        return candidates
    }
}

public enum PricingCatalogError: Error, LocalizedError, Sendable {
    case allSourcesFailed([String])

    public var errorDescription: String? {
        switch self {
        case .allSourcesFailed(let reasons):
            return "在线价格库更新失败（\(reasons.joined(separator: "；"))）"
        }
    }
}

/// Fetches and merges community model pricing catalogs (LiteLLM + OpenRouter) on user demand.
public enum PricingCatalogUpdater {
    public static let liteLLMURL = URL(
        string: "https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json"
    )!
    public static let openRouterURL = URL(
        string: "https://openrouter.ai/api/v1/models"
    )!

    public static func fetchLatestCatalog() async throws -> PricingCatalog {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 35
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        async let liteResult = fetchAndParse(url: liteLLMURL, session: session, parser: parseLiteLLMData)
        async let openRouterResult = fetchAndParse(url: openRouterURL, session: session, parser: parseOpenRouterData)

        let (lite, openRouter) = await (liteResult, openRouterResult)

        var merged: [String: ModelPriceOverride] = [:]
        var succeededSources: [String] = []
        var errors: [String] = []

        // Load LiteLLM first (broadest 7000+ model base)
        switch lite {
        case .success(let map):
            for (k, v) in map {
                merged[k] = v
            }
            succeededSources.append("LiteLLM")
        case .failure(let err):
            errors.append("LiteLLM: \(err.localizedDescription)")
        }

        // Overlay OpenRouter on top (day-0 newest flagship models such as gpt-6.3-astra)
        switch openRouter {
        case .success(let map):
            for (k, v) in map {
                merged[k] = v
            }
            succeededSources.append("OpenRouter")
        case .failure(let err):
            errors.append("OpenRouter: \(err.localizedDescription)")
        }

        guard !succeededSources.isEmpty, !merged.isEmpty else {
            throw PricingCatalogError.allSourcesFailed(errors)
        }

        return PricingCatalog(
            updatedAt: Date(),
            sources: succeededSources,
            entries: merged
        )
    }

    private static func fetchAndParse(
        url: URL,
        session: URLSession,
        parser: @Sendable (Data) throws -> [String: ModelPriceOverride]
    ) async -> Result<[String: ModelPriceOverride], Error> {
        do {
            var request = URLRequest(url: url)
            request.setValue("TokenBar/0.1", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return .failure(URLError(.badServerResponse))
            }
            let parsed = try parser(data)
            return .success(parsed)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Parsers

    public static func parseOpenRouterData(_ data: Data) throws -> [String: ModelPriceOverride] {
        struct Root: Decodable {
            let data: [Item]
        }
        struct Item: Decodable {
            let id: String
            let pricing: Pricing?
        }
        struct Pricing: Decodable {
            let prompt: String?
            let completion: String?
            let input_cache_read: String?
            let input_cache_write: String?
        }

        let decoded = try JSONDecoder().decode(Root.self, from: data)
        var result: [String: ModelPriceOverride] = [:]
        let million = 1_000_000.0

        for item in decoded.data {
            guard let p = item.pricing,
                  let inRate = p.prompt.flatMap(Double.init),
                  let outRate = p.completion.flatMap(Double.init),
                  inRate >= 0, outRate >= 0 else {
                continue
            }
            let crRate = p.input_cache_read.flatMap(Double.init) ?? 0
            let cwRate = p.input_cache_write.flatMap(Double.init) ?? 0

            let key = item.id.lowercased()
            let entry = ModelPriceOverride(
                modelName: item.id,
                inputPerMillionUSD: inRate * million,
                outputPerMillionUSD: outRate * million,
                cacheReadPerMillionUSD: max(0, crRate) * million,
                cacheCreationPerMillionUSD: max(0, cwRate) * million
            )
            result[key] = entry

            // Register bare alias (e.g. "openai/gpt-6.3-astra" -> "gpt-6.3-astra"),
            // skipping special variants like ":batch" or ":free" so standard pricing wins.
            if !key.contains(":"), let slashIdx = key.lastIndex(of: "/") {
                let bare = String(key[key.index(after: slashIdx)...])
                if !bare.isEmpty && result[bare] == nil {
                    result[bare] = entry
                }
            }
        }
        return result
    }

    public static func parseLiteLLMData(_ data: Data) throws -> [String: ModelPriceOverride] {
        struct Entry: Decodable {
            let input_cost_per_token: Double?
            let output_cost_per_token: Double?
            let cache_read_input_token_cost: Double?
            let cache_creation_input_token_cost: Double?
        }

        guard let rawObject = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }

        var result: [String: ModelPriceOverride] = [:]
        var bareAliases: [String: ModelPriceOverride] = [:]
        let million = 1_000_000.0

        for (rawKey, value) in rawObject {
            guard rawKey != "sample_spec",
                  let dict = value as? [String: Any],
                  let inRate = (dict["input_cost_per_token"] as? NSNumber)?.doubleValue,
                  let outRate = (dict["output_cost_per_token"] as? NSNumber)?.doubleValue,
                  inRate >= 0, outRate >= 0 else {
                continue
            }

            let crRate = (dict["cache_read_input_token_cost"] as? NSNumber)?.doubleValue ?? 0
            let cwRate = (dict["cache_creation_input_token_cost"] as? NSNumber)?.doubleValue ?? 0
            let key = rawKey.lowercased()
            let entry = ModelPriceOverride(
                modelName: rawKey,
                inputPerMillionUSD: inRate * million,
                outputPerMillionUSD: outRate * million,
                cacheReadPerMillionUSD: max(0, crRate) * million,
                cacheCreationPerMillionUSD: max(0, cwRate) * million
            )
            result[key] = entry

            // Keep clean bare alias if not a regional/azure/batch variant
            if !key.contains("batch"),
               !key.hasPrefix("azure/"),
               !key.hasPrefix("bedrock/"),
               let slashIdx = key.lastIndex(of: "/") {
                let bare = String(key[key.index(after: slashIdx)...])
                if !bare.isEmpty && bareAliases[bare] == nil {
                    bareAliases[bare] = entry
                }
            }
        }

        for (bare, entry) in bareAliases where result[bare] == nil {
            result[bare] = entry
        }
        return result
    }
}
