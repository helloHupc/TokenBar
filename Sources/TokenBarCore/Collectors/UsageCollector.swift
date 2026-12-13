import Foundation

public struct CollectorInfo: Sendable, Hashable {
    public let name: String
    public let executablePath: String
    public let isBundled: Bool
    public let isNativeBinary: Bool
    public let version: String?

    public init(
        name: String,
        executablePath: String,
        isBundled: Bool,
        isNativeBinary: Bool,
        version: String? = nil
    ) {
        self.name = name
        self.executablePath = executablePath
        self.isBundled = isBundled
        self.isNativeBinary = isNativeBinary
        self.version = version
    }
}

public struct CollectorBatchResult: Sendable {
    public let records: [DailyModelUsageRecord]
    public let durationSeconds: Double
    public let collectorInfo: CollectorInfo

    public init(records: [DailyModelUsageRecord], durationSeconds: Double, collectorInfo: CollectorInfo) {
        self.records = records
        self.durationSeconds = durationSeconds
        self.collectorInfo = collectorInfo
    }
}

public enum CollectorError: Error, LocalizedError, Sendable {
    case executableNotFound
    case processFailed(exitCode: Int32, stderr: String)
    case invalidJSON(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .executableNotFound:
            return "未找到可用的采集引擎（内置引擎缺失且本机未安装 ccusage）。"
        case .processFailed(let code, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return "采集进程退出异常 (\(code))\(trimmed.isEmpty ? "" : ": \(trimmed)")"
        case .invalidJSON(let detail):
            return "解析用量数据失败: \(detail)"
        case .cancelled:
            return "同步已取消"
        }
    }
}

/// Pluggable collector interface so native byte-offset parsers can be layered in alongside ccusage.
public protocol UsageCollector: Sendable {
    func resolveInfo() -> CollectorInfo?
    func collectDailyUsage(sinceDate: String?, offline: Bool) async throws -> CollectorBatchResult
}
