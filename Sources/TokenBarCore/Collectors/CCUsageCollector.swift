import Foundation

/// Decodes and normalizes `ccusage daily --json --by-agent --offline` output into flat SQLite records.
public enum CCUsagePayloadDecoder {
    struct RootPayload: Decodable {
        let daily: [DayRow]?
    }

    struct DayRow: Decodable {
        let period: String
        let agents: [AgentRow]?
        let modelBreakdowns: [ModelBreakdownRow]?
        let totalTokens: Int64?
    }

    struct AgentRow: Decodable {
        let agent: String
        let inputTokens: Int64?
        let outputTokens: Int64?
        let cacheReadTokens: Int64?
        let cacheCreationTokens: Int64?
        let totalTokens: Int64?
        let totalCost: Double?
        let modelBreakdowns: [ModelBreakdownRow]?
    }

    struct ModelBreakdownRow: Decodable {
        let modelName: String
        let inputTokens: Int64?
        let outputTokens: Int64?
        let cacheReadTokens: Int64?
        let cacheCreationTokens: Int64?
        let cost: Double?
        let missingPricing: Bool?
    }

    public static func decode(
        data: Data,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970)
    ) throws -> [DailyModelUsageRecord] {
        let payload: RootPayload
        do {
            payload = try JSONDecoder().decode(RootPayload.self, from: data)
        } catch {
            throw CollectorError.invalidJSON(error.localizedDescription)
        }

        var results: [DailyModelUsageRecord] = []
        for day in payload.daily ?? [] {
            let dateStr = normalizePeriod(day.period)
            guard !dateStr.isEmpty else { continue }

            if let agents = day.agents, !agents.isEmpty {
                for agentRow in agents {
                    let breakdowns = agentRow.modelBreakdowns ?? []
                    if breakdowns.isEmpty {
                        // Fallback if an agent row has totals without per-model rows.
                        let input = agentRow.inputTokens ?? 0
                        let output = agentRow.outputTokens ?? 0
                        let cacheRead = agentRow.cacheReadTokens ?? 0
                        let cacheCreate = agentRow.cacheCreationTokens ?? 0
                        let baseSum = input + output + cacheRead + cacheCreate
                        let total = max(agentRow.totalTokens ?? baseSum, baseSum)
                        let other = max(0, total - baseSum)
                        results.append(
                            DailyModelUsageRecord(
                                date: dateStr,
                                agent: agentRow.agent,
                                model: "unknown",
                                inputTokens: input,
                                outputTokens: output,
                                cacheReadTokens: cacheRead,
                                cacheCreationTokens: cacheCreate,
                                otherTokens: other,
                                totalTokens: total,
                                costUSD: agentRow.totalCost ?? 0,
                                missingPricing: false,
                                updatedAt: updatedAt
                            )
                        )
                        continue
                    }

                    // Reconcile any extra tokens (e.g., reasoning / thought tokens) included in agent.totalTokens
                    // so that SUM(model.totalTokens) matches ccusage's agent.totalTokens exactly.
                    let baseSums = breakdowns.map { m -> Int64 in
                        (m.inputTokens ?? 0) + (m.outputTokens ?? 0) + (m.cacheReadTokens ?? 0) + (m.cacheCreationTokens ?? 0)
                    }
                    let sumOfBase = baseSums.reduce(0, +)
                    let reportedAgentTotal = agentRow.totalTokens ?? sumOfBase
                    let extraTokens = max(0, reportedAgentTotal - sumOfBase)
                    let allocatedExtra = distributeExtraTokens(extraTokens, across: breakdowns)

                    // Merge duplicate model names within the same day+agent if any appear.
                    var mergedByModel: [String: DailyModelUsageRecord] = [:]
                    for (idx, m) in breakdowns.enumerated() {
                        let input = m.inputTokens ?? 0
                        let output = m.outputTokens ?? 0
                        let cacheRead = m.cacheReadTokens ?? 0
                        let cacheCreate = m.cacheCreationTokens ?? 0
                        let other = allocatedExtra[idx]
                        let total = baseSums[idx] + other
                        let cost = m.cost ?? 0
                        let missing = m.missingPricing ?? false

                        if let existing = mergedByModel[m.modelName] {
                            mergedByModel[m.modelName] = DailyModelUsageRecord(
                                date: dateStr,
                                agent: agentRow.agent,
                                model: m.modelName,
                                inputTokens: existing.inputTokens + input,
                                outputTokens: existing.outputTokens + output,
                                cacheReadTokens: existing.cacheReadTokens + cacheRead,
                                cacheCreationTokens: existing.cacheCreationTokens + cacheCreate,
                                otherTokens: existing.otherTokens + other,
                                totalTokens: existing.totalTokens + total,
                                costUSD: existing.costUSD + cost,
                                missingPricing: existing.missingPricing || missing,
                                updatedAt: updatedAt
                            )
                        } else {
                            mergedByModel[m.modelName] = DailyModelUsageRecord(
                                date: dateStr,
                                agent: agentRow.agent,
                                model: m.modelName,
                                inputTokens: input,
                                outputTokens: output,
                                cacheReadTokens: cacheRead,
                                cacheCreationTokens: cacheCreate,
                                otherTokens: other,
                                totalTokens: total,
                                costUSD: cost,
                                missingPricing: missing,
                                updatedAt: updatedAt
                            )
                        }
                    }
                    results.append(contentsOf: mergedByModel.values)
                }
            } else if let breakdowns = day.modelBreakdowns, !breakdowns.isEmpty {
                for m in breakdowns {
                    let input = m.inputTokens ?? 0
                    let output = m.outputTokens ?? 0
                    let cacheRead = m.cacheReadTokens ?? 0
                    let cacheCreate = m.cacheCreationTokens ?? 0
                    let total = input + output + cacheRead + cacheCreate
                    results.append(
                        DailyModelUsageRecord(
                            date: dateStr,
                            agent: "unknown",
                            model: m.modelName,
                            inputTokens: input,
                            outputTokens: output,
                            cacheReadTokens: cacheRead,
                            cacheCreationTokens: cacheCreate,
                            otherTokens: 0,
                            totalTokens: total,
                            costUSD: m.cost ?? 0,
                            missingPricing: m.missingPricing ?? false,
                            updatedAt: updatedAt
                        )
                    )
                }
            }
        }

        return results
    }

    private static func normalizePeriod(_ period: String) -> String {
        let trimmed = period.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count == 10 && trimmed.contains("-") {
            return trimmed
        }
        if trimmed.count == 8, trimmed.allSatisfy(\.isNumber) {
            let y = trimmed.prefix(4)
            let m = trimmed.dropFirst(4).prefix(2)
            let d = trimmed.suffix(2)
            return "\(y)-\(m)-\(d)"
        }
        return trimmed
    }

    private static func distributeExtraTokens(_ extra: Int64, across models: [ModelBreakdownRow]) -> [Int64] {
        guard extra > 0, !models.isEmpty else {
            return Array(repeating: 0, count: models.count)
        }
        if models.count == 1 {
            return [extra]
        }

        // Distribute proportionally by outputTokens (where reasoning tokens correlate strongest);
        // fallback to largest total token model if all outputTokens are 0.
        let weights = models.map { max(0, $0.outputTokens ?? 0) }
        let totalWeight = weights.reduce(0, +)
        if totalWeight <= 0 {
            var alloc = Array(repeating: Int64(0), count: models.count)
            alloc[0] = extra
            return alloc
        }

        var alloc = Array(repeating: Int64(0), count: models.count)
        var assigned: Int64 = 0
        var maxIdx = 0
        for (i, w) in weights.enumerated() {
            if w > weights[maxIdx] { maxIdx = i }
            let share = Int64((Double(extra) * Double(w) / Double(totalWeight)).rounded(.down))
            alloc[i] = share
            assigned += share
        }
        alloc[maxIdx] += (extra - assigned)
        return alloc
    }
}

/// Invokes the native `ccusage` binary (bundled MIT helper or system-installed native binary) with zero Node.js startup when possible.
public struct CCUsageCollector: UsageCollector, Sendable {
    public let sourcePreference: CollectorSourcePreference
    public let customPath: String
    public let bundleHelperURL: URL?

    public init(
        sourcePreference: CollectorSourcePreference = .auto,
        customPath: String = "",
        bundleHelperURL: URL? = CCUsageCollector.defaultBundledHelperURL()
    ) {
        self.sourcePreference = sourcePreference
        self.customPath = customPath
        self.bundleHelperURL = bundleHelperURL
    }

    public static func defaultBundledHelperURL() -> URL? {
        let bundleURL = Bundle.main.bundleURL
        let helper = bundleURL.appendingPathComponent("Contents/Helpers/ccusage")
        if FileManager.default.isExecutableFile(atPath: helper.path) {
            return helper
        }
        return nil
    }

    public func resolveInfo() -> CollectorInfo? {
        let trimmedCustom = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustom.isEmpty, FileManager.default.isExecutableFile(atPath: trimmedCustom) {
            let native = Self.unwrapToNativeBinaryIfPossible(trimmedCustom)
            return CollectorInfo(
                name: "ccusage (custom)",
                executablePath: native.path,
                isBundled: false,
                isNativeBinary: native.isNative
            )
        }

        switch sourcePreference {
        case .bundledOnly:
            return resolveBundled()
        case .systemOnly:
            return resolveSystem()
        case .auto:
            // Prefer bundled MIT helper first for zero external dependencies,
            // or fall back seamlessly to user's installed ccusage native binary.
            if let bundled = resolveBundled() {
                return bundled
            }
            return resolveSystem()
        }
    }

    public func collectDailyUsage(sinceDate: String?, offline: Bool = true) async throws -> CollectorBatchResult {
        guard let info = resolveInfo() else {
            throw CollectorError.executableNotFound
        }

        var args = ["daily", "--json", "--by-agent"]
        if offline {
            args.append("--offline")
        }
        if let sinceDate, !sinceDate.isEmpty {
            args.append(contentsOf: ["--since", sinceDate.replacingOccurrences(of: "-", with: "")])
        }

        let start = CFAbsoluteTimeGetCurrent()
        let (stdout, stderr, exitCode) = try await Self.runProcess(
            executablePath: info.executablePath,
            arguments: args
        )
        let duration = CFAbsoluteTimeGetCurrent() - start

        guard exitCode == 0 else {
            throw CollectorError.processFailed(exitCode: exitCode, stderr: stderr)
        }

        let records = try CCUsagePayloadDecoder.decode(data: stdout)
        return CollectorBatchResult(records: records, durationSeconds: duration, collectorInfo: info)
    }

    private func resolveBundled() -> CollectorInfo? {
        guard let url = bundleHelperURL, FileManager.default.isExecutableFile(atPath: url.path) else {
            return nil
        }
        return CollectorInfo(
            name: "ccusage (内置引擎)",
            executablePath: url.path,
            isBundled: true,
            isNativeBinary: true
        )
    }

    private func resolveSystem() -> CollectorInfo? {
        let home = NSHomeDirectory()
        let archSuffix: String
        #if arch(arm64)
        archSuffix = "darwin-arm64"
        #else
        archSuffix = "darwin-x64"
        #endif

        // Direct native binary candidates first
        let directNativeCandidates = [
            "\(home)/.local/lib/node_modules/ccusage/node_modules/@ccusage/ccusage-\(archSuffix)/bin/ccusage",
            "\(home)/.local/lib/node_modules/@ccusage/ccusage-\(archSuffix)/bin/ccusage",
            "/opt/homebrew/lib/node_modules/ccusage/node_modules/@ccusage/ccusage-\(archSuffix)/bin/ccusage",
            "/usr/local/lib/node_modules/ccusage/node_modules/@ccusage/ccusage-\(archSuffix)/bin/ccusage"
        ]
        for path in directNativeCandidates where FileManager.default.isExecutableFile(atPath: path) {
            return CollectorInfo(
                name: "ccusage (本机原生引擎)",
                executablePath: path,
                isBundled: false,
                isNativeBinary: true
            )
        }

        // Standard CLI locations + PATH search
        var cliCandidates = [
            "\(home)/.local/bin/ccusage",
            "/opt/homebrew/bin/ccusage",
            "/usr/local/bin/ccusage",
            "\(home)/.bun/bin/ccusage",
            "\(home)/.npm-global/bin/ccusage",
            "\(home)/.volta/bin/ccusage"
        ]
        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for dir in envPath.split(separator: ":") {
                cliCandidates.append("\(dir)/ccusage")
            }
        }

        var visited: Set<String> = []
        for candidate in cliCandidates {
            guard !visited.contains(candidate) else { continue }
            visited.insert(candidate)
            if FileManager.default.isExecutableFile(atPath: candidate) {
                let resolved = Self.unwrapToNativeBinaryIfPossible(candidate)
                return CollectorInfo(
                    name: resolved.isNative ? "ccusage (本机原生引擎)" : "ccusage (本机 CLI)",
                    executablePath: resolved.path,
                    isBundled: false,
                    isNativeBinary: resolved.isNative
                )
            }
        }
        return nil
    }

    /// If `path` is ccusage's Node wrapper (`.../ccusage/src/cli.js`), unwrap directly to its sibling Mach-O binary.
    private static func unwrapToNativeBinaryIfPossible(_ path: String) -> (path: String, isNative: Bool) {
        let resolvedURL = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        let resolvedPath = resolvedURL.path

        if isMachOBinary(atPath: resolvedPath) {
            return (resolvedPath, true)
        }

        #if arch(arm64)
        let pkgName = "ccusage-darwin-arm64"
        #else
        let pkgName = "ccusage-darwin-x64"
        #endif

        // Typical layout: .../ccusage/src/cli.js -> package root is ../..
        let packageRoot = resolvedURL.deletingLastPathComponent().deletingLastPathComponent()
        let nestedNative = packageRoot
            .appendingPathComponent("node_modules/@ccusage/\(pkgName)/bin/ccusage")
            .path
        if FileManager.default.isExecutableFile(atPath: nestedNative) {
            return (nestedNative, true)
        }

        // Hoisted layout: .../node_modules/ccusage -> .../node_modules/@ccusage/<pkgName>/bin/ccusage
        let hoistedNative = packageRoot
            .deletingLastPathComponent()
            .appendingPathComponent("@ccusage/\(pkgName)/bin/ccusage")
            .path
        if FileManager.default.isExecutableFile(atPath: hoistedNative) {
            return (hoistedNative, true)
        }

        return (path, false)
    }

    private static func isMachOBinary(atPath path: String) -> Bool {
        guard let fh = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? fh.close() }
        guard let header = try? fh.read(upToCount: 4), header.count == 4 else { return false }
        let bytes = [UInt8](header)
        // Mach-O 64-bit / universal magic bytes
        return (bytes == [0xCF, 0xFA, 0xED, 0xFE])
            || (bytes == [0xFE, 0xED, 0xFA, 0xCF])
            || (bytes == [0xCA, 0xFE, 0xBA, 0xBE])
    }

    private static func runProcess(
        executablePath: String,
        arguments: [String]
    ) async throws -> (stdout: Data, stderr: String, exitCode: Int32) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executablePath)
                process.arguments = arguments

                // Ensure standard tool paths exist even when launched from Finder / LaunchServices.
                var env = ProcessInfo.processInfo.environment
                let home = NSHomeDirectory()
                let extraPaths = [
                    "\(home)/.local/bin",
                    "/opt/homebrew/bin",
                    "/usr/local/bin",
                    "\(home)/.bun/bin",
                    "/usr/bin",
                    "/bin"
                ]
                let currentPath = env["PATH"] ?? ""
                env["PATH"] = (extraPaths + [currentPath]).filter { !$0.isEmpty }.joined(separator: ":")
                env["NO_COLOR"] = "1"
                process.environment = env

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }

                // Read both pipes concurrently to avoid deadlocks on large JSON outputs.
                final class DataBox: @unchecked Sendable {
                    var value = Data()
                }
                let outBox = DataBox()
                let errBox = DataBox()
                let group = DispatchGroup()

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    outBox.value = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    errBox.value = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }

                process.waitUntilExit()
                group.wait()

                let errStr = String(data: errBox.value, encoding: .utf8) ?? ""
                continuation.resume(returning: (outBox.value, errStr, process.terminationStatus))
            }
        }
    }
}
