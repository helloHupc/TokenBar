import Foundation

/// A single aggregated row stored in SQLite for a given (date, agent, model).
public struct DailyModelUsageRecord: Identifiable, Hashable, Sendable, Codable {
    public var id: String { "\(date)|\(agent)|\(model)" }

    /// Local date formatted as "YYYY-MM-DD".
    public let date: String
    public let agent: String
    public let model: String
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheCreationTokens: Int64
    /// Extra tokens accounted in totalTokens (e.g., reasoning / thought tokens).
    public let otherTokens: Int64
    public let totalTokens: Int64
    public let costUSD: Double
    public let missingPricing: Bool
    public let updatedAt: Int64

    public init(
        date: String,
        agent: String,
        model: String,
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadTokens: Int64,
        cacheCreationTokens: Int64,
        otherTokens: Int64 = 0,
        totalTokens: Int64,
        costUSD: Double,
        missingPricing: Bool,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        self.date = date
        self.agent = agent
        self.model = model
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheCreationTokens = cacheCreationTokens
        self.otherTokens = otherTokens
        self.totalTokens = totalTokens
        self.costUSD = costUSD
        self.missingPricing = missingPricing
        self.updatedAt = updatedAt
    }
}

/// Summary totals across any selected slice (date range + agent/model filters).
public struct UsageTotals: Hashable, Sendable {
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheCreationTokens: Int64
    public let otherTokens: Int64
    public let totalTokens: Int64
    public let costUSD: Double
    public let unpricedModels: [String]

    public init(
        inputTokens: Int64 = 0,
        outputTokens: Int64 = 0,
        cacheReadTokens: Int64 = 0,
        cacheCreationTokens: Int64 = 0,
        otherTokens: Int64 = 0,
        totalTokens: Int64 = 0,
        costUSD: Double = 0,
        unpricedModels: [String] = []
    ) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheCreationTokens = cacheCreationTokens
        self.otherTokens = otherTokens
        self.totalTokens = totalTokens
        self.costUSD = costUSD
        self.unpricedModels = unpricedModels
    }

    public static let empty = UsageTotals()

    public var cacheHitRate: Double {
        let denom = inputTokens + cacheReadTokens
        guard denom > 0 else { return 0 }
        return Double(cacheReadTokens) / Double(denom)
    }
}

/// Aggregated breakdown for one model (optionally scoped under an agent).
public struct ModelUsageSummary: Identifiable, Hashable, Sendable {
    public var id: String { "\(agent ?? "*")|\(model)" }

    public let agent: String?
    public let model: String
    public let agents: [String]
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheCreationTokens: Int64
    public let otherTokens: Int64
    public let totalTokens: Int64
    public let costUSD: Double
    public let missingPricing: Bool
    public let usedCustomPricing: Bool
    public let usedCatalogPricing: Bool

    public init(
        agent: String?,
        model: String,
        agents: [String],
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadTokens: Int64,
        cacheCreationTokens: Int64,
        otherTokens: Int64,
        totalTokens: Int64,
        costUSD: Double,
        missingPricing: Bool,
        usedCustomPricing: Bool,
        usedCatalogPricing: Bool = false
    ) {
        self.agent = agent
        self.model = model
        self.agents = agents
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheCreationTokens = cacheCreationTokens
        self.otherTokens = otherTokens
        self.totalTokens = totalTokens
        self.costUSD = costUSD
        self.missingPricing = missingPricing
        self.usedCustomPricing = usedCustomPricing
        self.usedCatalogPricing = usedCatalogPricing
    }
}

/// Aggregated breakdown for one agent and its models.
public struct AgentUsageSummary: Identifiable, Hashable, Sendable {
    public var id: String { agent }

    public let agent: String
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheCreationTokens: Int64
    public let otherTokens: Int64
    public let totalTokens: Int64
    public let costUSD: Double
    public let hasMissingPricing: Bool
    public let models: [ModelUsageSummary]

    public init(
        agent: String,
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadTokens: Int64,
        cacheCreationTokens: Int64,
        otherTokens: Int64,
        totalTokens: Int64,
        costUSD: Double,
        hasMissingPricing: Bool,
        models: [ModelUsageSummary]
    ) {
        self.agent = agent
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheCreationTokens = cacheCreationTokens
        self.otherTokens = otherTokens
        self.totalTokens = totalTokens
        self.costUSD = costUSD
        self.hasMissingPricing = hasMissingPricing
        self.models = models
    }
}

/// Daily bucket per agent for stacked trend charts.
public struct DailyChartPoint: Identifiable, Hashable, Sendable {
    public var id: String { "\(date)|\(agent)" }

    public let date: String
    public let parsedDate: Date
    public let agent: String
    public let totalTokens: Int64
    public let costUSD: Double

    public init(date: String, parsedDate: Date, agent: String, totalTokens: Int64, costUSD: Double) {
        self.date = date
        self.parsedDate = parsedDate
        self.agent = agent
        self.totalTokens = totalTokens
        self.costUSD = costUSD
    }
}

/// Complete snapshot returned by UsageRepository for the active filter state.
public struct UsageDashboardSnapshot: Sendable {
    public let totals: UsageTotals
    public let agentSummaries: [AgentUsageSummary]
    public let modelSummaries: [ModelUsageSummary]
    public let dailyChartPoints: [DailyChartPoint]
    public let availableAgents: [String]
    public let availableModels: [String]
    public let activeDaysCount: Int
    public let queryDurationMs: Double

    public init(
        totals: UsageTotals = .empty,
        agentSummaries: [AgentUsageSummary] = [],
        modelSummaries: [ModelUsageSummary] = [],
        dailyChartPoints: [DailyChartPoint] = [],
        availableAgents: [String] = [],
        availableModels: [String] = [],
        activeDaysCount: Int = 0,
        queryDurationMs: Double = 0
    ) {
        self.totals = totals
        self.agentSummaries = agentSummaries
        self.modelSummaries = modelSummaries
        self.dailyChartPoints = dailyChartPoints
        self.availableAgents = availableAgents
        self.availableModels = availableModels
        self.activeDaysCount = activeDaysCount
        self.queryDurationMs = queryDurationMs
    }

    public static let empty = UsageDashboardSnapshot()
}
