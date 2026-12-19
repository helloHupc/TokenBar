import Foundation

/// High-speed analytical query layer on top of local SQLite storage with custom pricing overlay.
public struct UsageRepository: Sendable {
    public let database: SQLiteDatabase

    public init(database: SQLiteDatabase) {
        self.database = database
    }

    public func queryDashboard(
        filter: UsageQueryFilter,
        pricingOverrides: [String: ModelPriceOverride],
        pricingCatalog: PricingCatalog? = nil,
        now: Date = Date()
    ) async throws -> UsageDashboardSnapshot {
        let startTick = CFAbsoluteTimeGetCurrent()
        let range = filter.resolvedDateRange(now: now)
        let rawRows = try await database.fetchUsageRecords(from: range.start, to: range.end)

        // All agents & models active within the selected date window (for filter controls).
        var agentTokenTotals: [String: Int64] = [:]
        var modelTokenTotals: [String: Int64] = [:]
        for row in rawRows {
            agentTokenTotals[row.agent, default: 0] += row.totalTokens
            modelTokenTotals[row.model, default: 0] += row.totalTokens
        }
        let availableAgents = agentTokenTotals
            .sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }
            .map(\.key)
        let availableModels = modelTokenTotals
            .sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }
            .map(\.key)

        // Apply agent & model filters.
        let searchQuery = filter.modelSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filteredRows = rawRows.filter { row in
            if !filter.selectedAgents.isEmpty && !filter.selectedAgents.contains(row.agent) {
                return false
            }
            if let exactModel = filter.selectedModel, !exactModel.isEmpty, row.model != exactModel {
                return false
            }
            if !searchQuery.isEmpty {
                let matchesModel = row.model.lowercased().contains(searchQuery)
                let matchesAgent = row.agent.lowercased().contains(searchQuery)
                if !matchesModel && !matchesAgent {
                    return false
                }
            }
            return true
        }

        // Accumulators
        var totalInput: Int64 = 0
        var totalOutput: Int64 = 0
        var totalCacheRead: Int64 = 0
        var totalCacheCreate: Int64 = 0
        var totalOther: Int64 = 0
        var totalAll: Int64 = 0
        var totalCost: Double = 0
        var unpricedSet: Set<String> = []
        var activeDays: Set<String> = []

        struct MutableAccum {
            var input: Int64 = 0
            var output: Int64 = 0
            var cacheRead: Int64 = 0
            var cacheCreate: Int64 = 0
            var other: Int64 = 0
            var total: Int64 = 0
            var cost: Double = 0
            var missingPricing: Bool = false
            var usedCustomPricing: Bool = false
            var usedCatalogPricing: Bool = false
            var agents: Set<String> = []
        }

        var byAgent: [String: MutableAccum] = [:]
        var byAgentModel: [String: [String: MutableAccum]] = [:]
        var byModel: [String: MutableAccum] = [:]
        var byDateAgent: [String: [String: (tokens: Int64, cost: Double)]] = [:]

        // Resolve catalog prices ONLY for unpriced models present in this slice (zero permanent RAM).
        let unpricedInSlice = Set(filteredRows.filter { $0.missingPricing && pricingOverrides[$0.model] == nil }.map(\.model))
        let dbCatalogHits = (try? await database.lookupPricingCatalog(forModels: unpricedInSlice)) ?? [:]

        for row in filteredRows {
            let (effectiveCost, effectiveMissing, usedCustom, usedCatalog) = resolvePricing(
                for: row,
                overrides: pricingOverrides,
                catalog: pricingCatalog,
                dbCatalogHits: dbCatalogHits
            )

            activeDays.insert(row.date)
            totalInput += row.inputTokens
            totalOutput += row.outputTokens
            totalCacheRead += row.cacheReadTokens
            totalCacheCreate += row.cacheCreationTokens
            totalOther += row.otherTokens
            totalAll += row.totalTokens
            totalCost += effectiveCost
            if effectiveMissing {
                unpricedSet.insert(row.model)
            }

            // Agent level
            var agentAcc = byAgent[row.agent] ?? MutableAccum()
            agentAcc.input += row.inputTokens
            agentAcc.output += row.outputTokens
            agentAcc.cacheRead += row.cacheReadTokens
            agentAcc.cacheCreate += row.cacheCreationTokens
            agentAcc.other += row.otherTokens
            agentAcc.total += row.totalTokens
            agentAcc.cost += effectiveCost
            agentAcc.missingPricing = agentAcc.missingPricing || effectiveMissing
            byAgent[row.agent] = agentAcc

            // Agent -> Model level
            var amMap = byAgentModel[row.agent] ?? [:]
            var amAcc = amMap[row.model] ?? MutableAccum()
            amAcc.input += row.inputTokens
            amAcc.output += row.outputTokens
            amAcc.cacheRead += row.cacheReadTokens
            amAcc.cacheCreate += row.cacheCreationTokens
            amAcc.other += row.otherTokens
            amAcc.total += row.totalTokens
            amAcc.cost += effectiveCost
            amAcc.missingPricing = amAcc.missingPricing || effectiveMissing
            amAcc.usedCustomPricing = amAcc.usedCustomPricing || usedCustom
            amAcc.usedCatalogPricing = amAcc.usedCatalogPricing || usedCatalog
            amAcc.agents.insert(row.agent)
            amMap[row.model] = amAcc
            byAgentModel[row.agent] = amMap

            // Cross-agent Model level
            var mAcc = byModel[row.model] ?? MutableAccum()
            mAcc.input += row.inputTokens
            mAcc.output += row.outputTokens
            mAcc.cacheRead += row.cacheReadTokens
            mAcc.cacheCreate += row.cacheCreationTokens
            mAcc.other += row.otherTokens
            mAcc.total += row.totalTokens
            mAcc.cost += effectiveCost
            mAcc.missingPricing = mAcc.missingPricing || effectiveMissing
            mAcc.usedCustomPricing = mAcc.usedCustomPricing || usedCustom
            mAcc.usedCatalogPricing = mAcc.usedCatalogPricing || usedCatalog
            mAcc.agents.insert(row.agent)
            byModel[row.model] = mAcc

            // Daily stacked chart points
            var dayMap = byDateAgent[row.date] ?? [:]
            let prev = dayMap[row.agent] ?? (0, 0)
            dayMap[row.agent] = (prev.tokens + row.totalTokens, prev.cost + effectiveCost)
            byDateAgent[row.date] = dayMap
        }

        // Build sorted summaries
        let agentSummaries: [AgentUsageSummary] = byAgent.map { agentName, acc in
            let models: [ModelUsageSummary] = (byAgentModel[agentName] ?? [:]).map { modelName, mAcc in
                ModelUsageSummary(
                    agent: agentName,
                    model: modelName,
                    agents: [agentName],
                    inputTokens: mAcc.input,
                    outputTokens: mAcc.output,
                    cacheReadTokens: mAcc.cacheRead,
                    cacheCreationTokens: mAcc.cacheCreate,
                    otherTokens: mAcc.other,
                    totalTokens: mAcc.total,
                    costUSD: mAcc.cost,
                    missingPricing: mAcc.missingPricing,
                    usedCustomPricing: mAcc.usedCustomPricing,
                    usedCatalogPricing: mAcc.usedCatalogPricing
                )
            }.sorted { lhs, rhs in
                compareMetrics(lhsTokens: lhs.totalTokens, lhsCost: lhs.costUSD, rhsTokens: rhs.totalTokens, rhsCost: rhs.costUSD, key: filter.sortKey, lhsName: lhs.model, rhsName: rhs.model)
            }

            return AgentUsageSummary(
                agent: agentName,
                inputTokens: acc.input,
                outputTokens: acc.output,
                cacheReadTokens: acc.cacheRead,
                cacheCreationTokens: acc.cacheCreate,
                otherTokens: acc.other,
                totalTokens: acc.total,
                costUSD: acc.cost,
                hasMissingPricing: acc.missingPricing,
                models: models
            )
        }.sorted { lhs, rhs in
            compareMetrics(lhsTokens: lhs.totalTokens, lhsCost: lhs.costUSD, rhsTokens: rhs.totalTokens, rhsCost: rhs.costUSD, key: filter.sortKey, lhsName: lhs.agent, rhsName: rhs.agent)
        }

        let modelSummaries: [ModelUsageSummary] = byModel.map { modelName, mAcc in
            ModelUsageSummary(
                agent: nil,
                model: modelName,
                agents: mAcc.agents.sorted(),
                inputTokens: mAcc.input,
                outputTokens: mAcc.output,
                cacheReadTokens: mAcc.cacheRead,
                cacheCreationTokens: mAcc.cacheCreate,
                otherTokens: mAcc.other,
                totalTokens: mAcc.total,
                costUSD: mAcc.cost,
                missingPricing: mAcc.missingPricing,
                usedCustomPricing: mAcc.usedCustomPricing,
                usedCatalogPricing: mAcc.usedCatalogPricing
            )
        }.sorted { lhs, rhs in
            compareMetrics(lhsTokens: lhs.totalTokens, lhsCost: lhs.costUSD, rhsTokens: rhs.totalTokens, rhsCost: rhs.costUSD, key: filter.sortKey, lhsName: lhs.model, rhsName: rhs.model)
        }

        var chartPoints: [DailyChartPoint] = []
        for dateKey in byDateAgent.keys.sorted() {
            guard let parsed = DateStringCodec.parse(dateKey) else { continue }
            let dayAgents = byDateAgent[dateKey] ?? [:]
            for agent in dayAgents.keys.sorted() {
                if let entry = dayAgents[agent] {
                    chartPoints.append(
                        DailyChartPoint(
                            date: dateKey,
                            parsedDate: parsed,
                            agent: agent,
                            totalTokens: entry.tokens,
                            costUSD: entry.cost
                        )
                    )
                }
            }
        }

        let totals = UsageTotals(
            inputTokens: totalInput,
            outputTokens: totalOutput,
            cacheReadTokens: totalCacheRead,
            cacheCreationTokens: totalCacheCreate,
            otherTokens: totalOther,
            totalTokens: totalAll,
            costUSD: totalCost,
            unpricedModels: unpricedSet.sorted()
        )

        let elapsedMs = (CFAbsoluteTimeGetCurrent() - startTick) * 1000.0
        return UsageDashboardSnapshot(
            totals: totals,
            agentSummaries: agentSummaries,
            modelSummaries: modelSummaries,
            dailyChartPoints: chartPoints,
            availableAgents: availableAgents,
            availableModels: availableModels,
            activeDaysCount: activeDays.count,
            queryDurationMs: elapsedMs
        )
    }

    public func todayQuickSummary(
        pricingOverrides: [String: ModelPriceOverride],
        pricingCatalog: PricingCatalog? = nil,
        now: Date = Date()
    ) async throws -> UsageTotals {
        let today = DateStringCodec.format(now)
        let rows = try await database.fetchUsageRecords(from: today, to: today)
        var input: Int64 = 0
        var output: Int64 = 0
        var cacheRead: Int64 = 0
        var cacheCreate: Int64 = 0
        var other: Int64 = 0
        var total: Int64 = 0
        var cost: Double = 0
        var unpriced: Set<String> = []

        let unpricedToday = Set(rows.filter { $0.missingPricing && pricingOverrides[$0.model] == nil }.map(\.model))
        let dbCatalogHits = (try? await database.lookupPricingCatalog(forModels: unpricedToday)) ?? [:]

        for row in rows {
            let (c, missing, _, _) = resolvePricing(
                for: row,
                overrides: pricingOverrides,
                catalog: pricingCatalog,
                dbCatalogHits: dbCatalogHits
            )
            input += row.inputTokens
            output += row.outputTokens
            cacheRead += row.cacheReadTokens
            cacheCreate += row.cacheCreationTokens
            other += row.otherTokens
            total += row.totalTokens
            cost += c
            if missing { unpriced.insert(row.model) }
        }

        return UsageTotals(
            inputTokens: input,
            outputTokens: output,
            cacheReadTokens: cacheRead,
            cacheCreationTokens: cacheCreate,
            otherTokens: other,
            totalTokens: total,
            costUSD: cost,
            unpricedModels: unpriced.sorted()
        )
    }

    public func exportCSV(
        filter: UsageQueryFilter,
        pricingOverrides: [String: ModelPriceOverride],
        pricingCatalog: PricingCatalog? = nil,
        now: Date = Date()
    ) async throws -> String {
        let range = filter.resolvedDateRange(now: now)
        let rawRows = try await database.fetchUsageRecords(from: range.start, to: range.end)
        let searchQuery = filter.modelSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filtered = rawRows.filter { row in
            if !filter.selectedAgents.isEmpty && !filter.selectedAgents.contains(row.agent) { return false }
            if let exactModel = filter.selectedModel, !exactModel.isEmpty, row.model != exactModel { return false }
            if !searchQuery.isEmpty && !row.model.lowercased().contains(searchQuery) && !row.agent.lowercased().contains(searchQuery) {
                return false
            }
            return true
        }

        let unpricedExport = Set(filtered.filter { $0.missingPricing && pricingOverrides[$0.model] == nil }.map(\.model))
        let dbCatalogHits = (try? await database.lookupPricingCatalog(forModels: unpricedExport)) ?? [:]

        var lines: [String] = [
            "date,agent,model,input_tokens,output_tokens,cache_read_tokens,cache_creation_tokens,other_tokens,total_tokens,cost_usd,missing_pricing"
        ]
        for r in filtered {
            let (cost, missing, _, _) = resolvePricing(
                for: r,
                overrides: pricingOverrides,
                catalog: pricingCatalog,
                dbCatalogHits: dbCatalogHits
            )
            let escapedModel = r.model.contains(",") || r.model.contains("\"")
                ? "\"\(r.model.replacingOccurrences(of: "\"", with: "\"\""))\""
                : r.model
            lines.append("\(r.date),\(r.agent),\(escapedModel),\(r.inputTokens),\(r.outputTokens),\(r.cacheReadTokens),\(r.cacheCreationTokens),\(r.otherTokens),\(r.totalTokens),\(String(format: "%.6f", cost)),\(missing ? "true" : "false")")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func resolvePricing(
        for row: DailyModelUsageRecord,
        overrides: [String: ModelPriceOverride],
        catalog: PricingCatalog?,
        dbCatalogHits: [String: ModelPriceOverride]
    ) -> (costUSD: Double, missingPricing: Bool, usedCustom: Bool, usedCatalog: Bool) {
        // Tier 1: User's manual custom price override always wins.
        if let override = overrides[row.model] {
            let cost = override.computeCostUSD(
                inputTokens: row.inputTokens,
                outputTokens: row.outputTokens,
                cacheReadTokens: row.cacheReadTokens,
                cacheCreationTokens: row.cacheCreationTokens
            )
            return (cost, false, true, false)
        }
        // Tier 2: Independent online pricing catalog (SQLite-indexed or passed-in) fills in unpriced models.
        if row.missingPricing, let catalogPrice = dbCatalogHits[row.model] ?? catalog?.lookup(modelName: row.model) {
            let cost = catalogPrice.computeCostUSD(
                inputTokens: row.inputTokens,
                outputTokens: row.outputTokens,
                cacheReadTokens: row.cacheReadTokens,
                cacheCreationTokens: row.cacheCreationTokens
            )
            return (cost, false, false, true)
        }
        // Tier 3: Fallback to ccusage's precomputed cost.
        return (row.costUSD, row.missingPricing, false, false)
    }

    private func compareMetrics(
        lhsTokens: Int64,
        lhsCost: Double,
        rhsTokens: Int64,
        rhsCost: Double,
        key: UsageSortKey,
        lhsName: String,
        rhsName: String
    ) -> Bool {
        switch key {
        case .tokens:
            if lhsTokens != rhsTokens { return lhsTokens > rhsTokens }
            if lhsCost != rhsCost { return lhsCost > rhsCost }
            return lhsName < rhsName
        case .cost:
            if abs(lhsCost - rhsCost) > 1e-9 { return lhsCost > rhsCost }
            if lhsTokens != rhsTokens { return lhsTokens > rhsTokens }
            return lhsName < rhsName
        }
    }
}
