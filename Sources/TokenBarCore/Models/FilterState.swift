import Foundation

public enum DateRangePreset: String, CaseIterable, Identifiable, Sendable, Codable {
    case today
    case last7Days
    case last30Days
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: return "今日"
        case .last7Days: return "近7天"
        case .last30Days: return "近30天"
        case .custom: return "自定义"
        }
    }
}

public enum BreakdownMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case byAgent
    case byModel

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .byAgent: return "按 Agent"
        case .byModel: return "按 Model"
        }
    }
}

public enum UsageSortKey: String, CaseIterable, Identifiable, Sendable, Codable {
    case tokens
    case cost

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .tokens: return "Token"
        case .cost: return "费用"
        }
    }
}

public struct UsageQueryFilter: Hashable, Sendable {
    public var preset: DateRangePreset
    public var customStartDate: Date
    public var customEndDate: Date
    public var selectedAgents: Set<String>
    public var selectedModel: String?
    public var modelSearchText: String
    public var sortKey: UsageSortKey

    public init(
        preset: DateRangePreset = .today,
        customStartDate: Date = Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date(),
        customEndDate: Date = Date(),
        selectedAgents: Set<String> = [],
        selectedModel: String? = nil,
        modelSearchText: String = "",
        sortKey: UsageSortKey = .tokens
    ) {
        self.preset = preset
        self.customStartDate = customStartDate
        self.customEndDate = customEndDate
        self.selectedAgents = selectedAgents
        self.selectedModel = selectedModel
        self.modelSearchText = modelSearchText
        self.sortKey = sortKey
    }

    /// Resolves the inclusive (startDateString, endDateString) in local "YYYY-MM-DD" format.
    public func resolvedDateRange(now: Date = Date(), calendar: Calendar = .current) -> (start: String, end: String) {
        let todayStart = calendar.startOfDay(for: now)
        switch preset {
        case .today:
            let s = DateStringCodec.format(todayStart, calendar: calendar)
            return (s, s)
        case .last7Days:
            let start = calendar.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart
            return (
                DateStringCodec.format(start, calendar: calendar),
                DateStringCodec.format(todayStart, calendar: calendar)
            )
        case .last30Days:
            let start = calendar.date(byAdding: .day, value: -29, to: todayStart) ?? todayStart
            return (
                DateStringCodec.format(start, calendar: calendar),
                DateStringCodec.format(todayStart, calendar: calendar)
            )
        case .custom:
            let d1 = calendar.startOfDay(for: customStartDate)
            let d2 = calendar.startOfDay(for: customEndDate)
            let low = min(d1, d2)
            let high = max(d1, d2)
            return (
                DateStringCodec.format(low, calendar: calendar),
                DateStringCodec.format(high, calendar: calendar)
            )
        }
    }
}

public enum StatusBarDisplayMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case iconOnly
    case todayTokens
    case todayCost

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .iconOnly: return "仅图标"
        case .todayTokens: return "图标 + 今日 Token"
        case .todayCost: return "图标 + 今日费用"
        }
    }
}

public enum CollectorSourcePreference: String, CaseIterable, Identifiable, Sendable, Codable {
    case auto
    case bundledOnly
    case systemOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto: return "自动（优先内置/原生二进制）"
        case .bundledOnly: return "仅使用内置引擎"
        case .systemOnly: return "仅使用系统 ccusage"
        }
    }
}

public struct ModelPriceOverride: Identifiable, Hashable, Sendable, Codable {
    public var id: String { modelName }

    public var modelName: String
    /// Price in USD per 1,000,000 input tokens.
    public var inputPerMillionUSD: Double
    /// Price in USD per 1,000,000 output tokens.
    public var outputPerMillionUSD: Double
    /// Price in USD per 1,000,000 cache read tokens.
    public var cacheReadPerMillionUSD: Double
    /// Price in USD per 1,000,000 cache creation tokens.
    public var cacheCreationPerMillionUSD: Double

    public init(
        modelName: String,
        inputPerMillionUSD: Double,
        outputPerMillionUSD: Double,
        cacheReadPerMillionUSD: Double = 0,
        cacheCreationPerMillionUSD: Double = 0
    ) {
        self.modelName = modelName
        self.inputPerMillionUSD = inputPerMillionUSD
        self.outputPerMillionUSD = outputPerMillionUSD
        self.cacheReadPerMillionUSD = cacheReadPerMillionUSD
        self.cacheCreationPerMillionUSD = cacheCreationPerMillionUSD
    }

    public func computeCostUSD(
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadTokens: Int64,
        cacheCreationTokens: Int64
    ) -> Double {
        let million = 1_000_000.0
        return (Double(inputTokens) * inputPerMillionUSD
            + Double(outputTokens) * outputPerMillionUSD
            + Double(cacheReadTokens) * cacheReadPerMillionUSD
            + Double(cacheCreationTokens) * cacheCreationPerMillionUSD) / million
    }
}

public struct AppPreferences: Hashable, Sendable, Codable {
    public var statusBarDisplayMode: StatusBarDisplayMode
    public var autoSyncEnabled: Bool
    public var autoSyncCooldownSeconds: Int
    public var collectorSource: CollectorSourcePreference
    public var customCCUsagePath: String

    public init(
        statusBarDisplayMode: StatusBarDisplayMode = .todayTokens,
        autoSyncEnabled: Bool = true,
        autoSyncCooldownSeconds: Int = 60,
        collectorSource: CollectorSourcePreference = .auto,
        customCCUsagePath: String = ""
    ) {
        self.statusBarDisplayMode = statusBarDisplayMode
        self.autoSyncEnabled = autoSyncEnabled
        self.autoSyncCooldownSeconds = autoSyncCooldownSeconds
        self.collectorSource = collectorSource
        self.customCCUsagePath = customCCUsagePath
    }
}
